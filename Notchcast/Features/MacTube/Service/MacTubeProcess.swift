import Darwin
import Foundation
import Synchronization

/// One tool run in a process group of its own, so Pause and Cancel reach the ffmpeg it starts too.
final class MacTubeProcess: Sendable {
    enum Event: Sendable {
        case output(String)
        case error(String)
        /// A signal death reports `128 + signal`, as a shell does.
        case exited(Int32)
    }

    /// Everything a finished run printed, for the runs that are read whole rather than followed.
    struct Result: Sendable {
        let status: Int32
        let output: String
        let errors: String

        var succeeded: Bool { status == 0 }
    }

    let processID: pid_t
    let events: AsyncStream<Event>
    /// Set once reaped: a reused process ID must never receive a signal meant for this run.
    private let hasExited = Mutex(false)

    /// How long a cancelled run may take to leave on its own before it is killed.
    private static let stopGrace: DispatchTimeInterval = .seconds(3)
    /// A grandchild can hold a pipe open past the exit; the exit is reported after this anyway.
    private static let drainGrace: DispatchTimeInterval = .seconds(2)
    private static let readSize = 16 * 1024
    /// A run read whole keeps no more than this, which is far beyond any real playlist's JSON.
    private static let outputLimit = 64 * 1024 * 1024
    private static let queue = DispatchQueue(
        label: "com.notchcast.mactube.process", qos: .utility, attributes: .concurrent)

    private init(processID: pid_t, events: AsyncStream<Event>) {
        self.processID = processID
        self.events = events
    }

    /// Nil when the executable could not be started; stdin reads as empty.
    static func launch(
        executable: String, arguments: [String], environment: [String: String]
    ) -> MacTubeProcess? {
        var output: [Int32] = [-1, -1]
        var errors: [Int32] = [-1, -1]
        guard pipe(&output) == 0 else { return nil }
        guard pipe(&errors) == 0 else {
            output.forEach { close($0) }
            return nil
        }
        guard let processID = spawn(executable, arguments, environment, output[1], errors[1]) else {
            (output + errors).forEach { close($0) }
            return nil
        }
        close(output[1])
        close(errors[1])

        let (events, continuation) = AsyncStream<Event>.makeStream()
        let process = MacTubeProcess(processID: processID, events: events)
        let readers = DispatchGroup()
        for (descriptor, isError) in [(output[0], false), (errors[0], true)] {
            readers.enter()
            queue.async {
                readLines(from: descriptor) { line in
                    continuation.yield(isError ? .error(line) : .output(line))
                }
                close(descriptor)
                readers.leave()
            }
        }
        queue.async {
            let status = waitForExit(processID)
            process.hasExited.withLock { $0 = true }
            _ = readers.wait(timeout: .now() + drainGrace)
            continuation.yield(.exited(status))
            continuation.finish()
        }
        return process
    }

    /// Reads the whole run; cancelling the calling task stops the process.
    @concurrent static func run(
        executable: String, arguments: [String], environment: [String: String]
    ) async -> Result? {
        guard let process = launch(executable: executable, arguments: arguments, environment: environment)
        else { return nil }
        return await withTaskCancellationHandler {
            var output: [String] = []
            var outputSize = 0
            var errors: [String] = []
            var status: Int32 = -1
            for await event in process.events {
                switch event {
                case .output(let line):
                    outputSize += line.utf8.count + 1
                    if outputSize <= outputLimit { output.append(line) }
                case .error(let line):
                    errors.append(line)
                    if errors.count > 40 { errors.removeFirst() }
                case .exited(let code):
                    status = code
                }
            }
            return Result(
                status: status, output: output.joined(separator: "\n"),
                errors: errors.joined(separator: "\n"))
        } onCancel: {
            process.stop()
        }
    }

    func pause() { signal(SIGSTOP) }

    func resume() { signal(SIGCONT) }

    /// A stopped process holds SIGTERM until it runs again, so it is continued straight after.
    func stop() {
        signal(SIGTERM)
        signal(SIGCONT)
        Self.queue.asyncAfter(deadline: .now() + Self.stopGrace) { [self] in signal(SIGKILL) }
    }

    private func signal(_ signal: Int32) {
        hasExited.withLock { exited in
            guard !exited else { return }
            _ = killpg(processID, signal)
        }
    }

    private static func spawn(
        _ executable: String, _ arguments: [String], _ environment: [String: String],
        _ output: Int32, _ errors: Int32
    ) -> pid_t? {
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer {
            posix_spawnattr_destroy(&attributes)
            posix_spawn_file_actions_destroy(&actions)
        }
        // Its own group, so `killpg` reaches every child; nothing of Notchcast's leaks past exec.
        let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF
            | POSIX_SPAWN_SETSIGMASK
        posix_spawnattr_setflags(&attributes, Int16(flags))
        posix_spawnattr_setpgroup(&attributes, 0)
        var everySignal = sigset_t()
        sigfillset(&everySignal)
        posix_spawnattr_setsigdefault(&attributes, &everySignal)
        var noSignal = sigset_t()
        sigemptyset(&noSignal)
        posix_spawnattr_setsigmask(&attributes, &noSignal)

        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, output, 1)
        posix_spawn_file_actions_adddup2(&actions, errors, 2)

        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var processID: pid_t = 0
        let status = posix_spawn(&processID, executable, &actions, &attributes, argv, envp)
        return status == 0 && processID > 0 ? processID : nil
    }

    /// Splits on `\r` too, which a progress bar ends its lines with.
    private static func readLines(from descriptor: Int32, emit: (String) -> Void) {
        var buffer = [UInt8](repeating: 0, count: readSize)
        var pending: [UInt8] = []
        while true {
            let count = read(descriptor, &buffer, readSize)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            for byte in buffer[0..<count] {
                if byte == 0x0A || byte == 0x0D {
                    if !pending.isEmpty { emit(String(bytes: pending, encoding: .utf8) ?? "") }
                    pending.removeAll(keepingCapacity: true)
                } else {
                    pending.append(byte)
                }
            }
        }
        if !pending.isEmpty { emit(String(bytes: pending, encoding: .utf8) ?? "") }
    }

    private static func waitForExit(_ processID: pid_t) -> Int32 {
        var status: Int32 = 0
        while waitpid(processID, &status, 0) == -1 {
            guard errno == EINTR else { return -1 }
        }
        let signal = status & 0x7f
        return signal == 0 ? (status >> 8) & 0xff : 128 + signal
    }
}
