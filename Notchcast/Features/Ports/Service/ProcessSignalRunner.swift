import Darwin
import Dispatch
import Synchronization

/// What became of a signalled process.
enum SignalOutcome: Equatable, Sendable {
    case exited
    /// The signal landed but the process is still running when the wait ran out.
    case survived
    /// Already gone before the signal could be sent: nothing to kill, nothing killed.
    case alreadyGone
    /// The PID now belongs to a different process, so nothing was sent.
    case replaced
    case notPermitted
    case failed(Int32)
}

/// Sends one signal with `kill(2)` and waits on the kernel's exit event, never on a timer loop.
enum ProcessSignalRunner {
    /// Long enough for a server to close its sockets on SIGTERM; a stubborn one is offered SIGKILL.
    static let exitWait: DispatchTimeInterval = .seconds(1)

    @concurrent
    static func send(_ signal: Int32, to target: ProcessIdentity) async -> SignalOutcome {
        guard let current = PortScanner.identity(of: target.pid) else { return .alreadyGone }
        guard current == target else { return .replaced }
        return await withCheckedContinuation { continuation in
            ExitWait(continuation: continuation).start(pid: target.pid, signal: signal)
        }
    }
}

/// One wait: the exit event, a refused signal and the timeout race, and the first to land wins.
private final class ExitWait: Sendable {
    private let continuation: Mutex<CheckedContinuation<SignalOutcome, Never>?>
    private let queue = DispatchQueue(label: "notchcast.ports.exit-wait")

    init(continuation: CheckedContinuation<SignalOutcome, Never>) {
        self.continuation = Mutex(continuation)
    }

    func start(pid: Int32, signal: Int32) {
        // Armed before the signal goes, so an instant exit can't slip past unobserved.
        let source = DispatchSource.makeProcessSource(
            identifier: pid, eventMask: .exit, queue: queue)
        source.setEventHandler { [self] in finish(.exited, cancelling: source) }
        source.activate()
        guard Darwin.kill(pid, signal) == 0 else {
            let code = errno
            switch code {
            case ESRCH: finish(.alreadyGone, cancelling: source)
            case EPERM: finish(.notPermitted, cancelling: source)
            default: finish(.failed(code), cancelling: source)
            }
            return
        }
        queue.asyncAfter(deadline: .now() + ProcessSignalRunner.exitWait) { [self] in
            finish(Self.isRunning(pid) ? .survived : .exited, cancelling: source)
        }
    }

    private func finish(_ outcome: SignalOutcome, cancelling source: any DispatchSourceProcess) {
        source.cancel()
        let waiting = continuation.withLock { pending in
            defer { pending = nil }
            return pending
        }
        waiting?.resume(returning: outcome)
    }

    /// A zombie still answers `kill(pid, 0)`, so the kernel's own run state decides.
    private static func isRunning(_ pid: Int32) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return false }
        return info.pbi_status != UInt32(SZOMB)
    }
}
