import Foundation

/// How one CLI run ended, with what it printed for a failure report.
struct SkillsCommandResult: Sendable, Equatable {
    enum Termination: Sendable, Equatable {
        case exited(Int32)
        case timedOut
        case launchFailed(String)
    }

    let termination: Termination
    let standardOutput: String
    let standardError: String

    var succeeded: Bool { termination == .exited(0) }

    var excerpt: String {
        SkillsCommandLine.failureExcerpt(standardOutput: standardOutput, standardError: standardError)
    }
}

/// Runs a host CLI (npx, claude, codex) with no shell, stdin closed and both streams captured.
enum SkillsCommandRunner {
    /// The exit wait blocks, so it stays off the cooperative pool.
    private static let queue = DispatchQueue(
        label: "com.notchcast.skills-command", qos: .userInitiated, attributes: .concurrent)
    private static let captureLimit = 256 * 1024

    static func run(
        executable: String, arguments: [String], environment: [String: String],
        workingDirectory: String, timeout: Duration
    ) async -> SkillsCommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
        let box = ProcessBox(process)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: execute(box, timeout: timeout))
                }
            }
        } onCancel: {
            box.terminate()
        }
    }

    private static func execute(_ box: ProcessBox, timeout: Duration) -> SkillsCommandResult {
        let process = box.process
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        let exit: ProcessExit
        do {
            exit = try process.runObservingExit()
        } catch {
            return SkillsCommandResult(
                termination: .launchFailed(error.localizedDescription), standardOutput: "", standardError: "")
        }
        // Drained on their own threads, so a chatty command can never fill a pipe and stall.
        let group = DispatchGroup()
        let captured = CapturedStreams()
        for (pipe, isError) in [(output, false), (errors, true)] {
            group.enter()
            queue.async {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                captured.set(data.suffix(captureLimit), isError: isError)
                group.leave()
            }
        }
        let seconds = Double(timeout.components.seconds)
        queue.asyncAfter(deadline: .now() + seconds) { box.expire() }
        exit.wait()
        group.wait()
        let termination: SkillsCommandResult.Termination =
            box.didExpire ? .timedOut : .exited(process.terminationStatus)
        return SkillsCommandResult(
            termination: termination, standardOutput: captured.text(isError: false),
            standardError: captured.text(isError: true))
    }

    /// Guarded by a lock: cancellation and the timeout may reach it from any thread.
    private final class ProcessBox: @unchecked Sendable {
        let process: Process
        private let lock = NSLock()
        private var expired = false

        init(_ process: Process) {
            self.process = process
        }

        var didExpire: Bool { lock.withLock { expired } }

        func expire() {
            lock.withLock { expired = process.isRunning }
            terminate()
        }

        func terminate() {
            if process.isRunning { process.terminate() }
        }
    }

    /// Written once per stream from its reader thread, read after both readers finish.
    private final class CapturedStreams: @unchecked Sendable {
        private let lock = NSLock()
        private var output = Data()
        private var errors = Data()

        func set(_ data: Data, isError: Bool) {
            lock.withLock {
                if isError { errors = data } else { output = data }
            }
        }

        func text(isError: Bool) -> String {
            let data = lock.withLock { isError ? errors : output }
            return String(bytes: data, encoding: .utf8) ?? ""
        }
    }
}
