import Darwin
import Foundation

/// Lists every process with a listening TCP socket through libproc, the way `lsof -iTCP
/// -sTCP:LISTEN` does without `sudo`: another user's process, which libproc won't open, is skipped.
enum PortScanner {
    nonisolated static func scan() -> [ListeningProcess] {
        Signposts.interval("PortScanner.scan") {
            var users: [UInt32: String?] = [:]
            var descriptors: [proc_fdinfo] = []
            return allPIDs().compactMap { pid -> ListeningProcess? in
                let bindings = listeningBindings(of: pid, buffer: &descriptors)
                guard !bindings.isEmpty, let info = bsdInfo(of: pid) else { return nil }
                let uid = info.pbi_uid
                if users[uid] == nil { users[uid] = userName(of: uid) }
                let parentPID = Int32(bitPattern: info.pbi_ppid)
                return ListeningProcess(
                    identity: identity(pid: pid, info: info),
                    name: name(of: pid, info: info), path: path(of: pid),
                    commandLine: commandLine(of: pid), uid: uid, user: users[uid] ?? nil,
                    parent: parentPID > 0 ? parent(pid: parentPID) : nil,
                    bindings: bindings)
            }
        }
    }

    /// Nil once the PID is gone; the start time is what tells a reused PID apart.
    nonisolated static func identity(of pid: Int32) -> ProcessIdentity? {
        bsdInfo(of: pid).map { identity(pid: pid, info: $0) }
    }

    private nonisolated static func parent(pid: Int32) -> ParentProcess {
        ParentProcess(
            pid: pid, identity: identity(of: pid), name: shortName(of: pid), path: path(of: pid))
    }

    private nonisolated static func allPIDs() -> [Int32] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        // Headroom for processes started between the two calls.
        var pids = [Int32](repeating: 0, count: Int(estimate) + 64)
        let count = pids.withUnsafeMutableBytes {
            proc_listallpids($0.baseAddress, Int32($0.count))
        }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 > 0 }
    }

    private nonisolated static func listeningBindings(
        of pid: Int32, buffer: inout [proc_fdinfo]
    ) -> [PortBinding] {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] }
        let capacity = Int(needed) / stride + 16
        if buffer.count < capacity {
            buffer = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        }
        let filled = buffer.withUnsafeMutableBytes {
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
        }
        guard filled > 0 else { return [] }
        var bindings: [PortBinding] = []
        for descriptor in buffer.prefix(Int(filled) / stride)
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            guard let binding = listeningBinding(pid: pid, fd: descriptor.proc_fd),
                !bindings.contains(binding)
            else { continue }
            bindings.append(binding)
        }
        return bindings
    }

    private nonisolated static func listeningBinding(pid: Int32, fd: Int32) -> PortBinding? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
            info.psi.soi_kind == Int32(SOCKINFO_TCP)
        else { return nil }
        let tcp = info.psi.soi_proto.pri_tcp
        guard tcp.tcpsi_state == TSI_S_LISTEN else { return nil }
        let endpoint = tcp.tcpsi_ini
        let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: endpoint.insi_lport)))
        let isIPv6 = endpoint.insi_vflag & UInt8(INI_IPV6) != 0
        let address =
            isIPv6
            ? numericAddress(family: AF_INET6, endpoint.insi_laddr.ina_6, length: INET6_ADDRSTRLEN)
            : numericAddress(
                family: AF_INET, endpoint.insi_laddr.ina_46.i46a_addr4, length: INET_ADDRSTRLEN)
        guard let address else { return nil }
        return PortBinding(address: address, port: port)
    }

    private nonisolated static func numericAddress<Address>(
        family: Int32, _ address: Address, length: Int32
    ) -> String? {
        var text = [CChar](repeating: 0, count: Int(length))
        let written = withUnsafeBytes(of: address) { raw in
            inet_ntop(family, raw.baseAddress, &text, socklen_t(length))
        }
        return written == nil ? nil : string(from: text)
    }

    private nonisolated static func bsdInfo(of pid: Int32) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info
    }

    private nonisolated static func identity(pid: Int32, info: proc_bsdinfo) -> ProcessIdentity {
        ProcessIdentity(
            pid: pid, startedAt: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
    }

    /// `pbi_name` is the full name `lsof +c0` shows; `pbi_comm` is cut at sixteen characters.
    private nonisolated static func name(of pid: Int32, info: proc_bsdinfo) -> String {
        var info = info
        let full = withUnsafeBytes(of: &info.pbi_name) { cString(in: $0) }
        if !full.isEmpty { return full }
        let short = withUnsafeBytes(of: &info.pbi_comm) { cString(in: $0) }
        return short.isEmpty ? String(pid) : short
    }

    private nonisolated static func shortName(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 2 + 1)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return string(from: buffer)
    }

    /// `PROC_PIDPATHINFO_MAXSIZE`, a macro Swift can't import.
    private nonisolated static let pathCapacity = 4 * Int(MAXPATHLEN)

    private nonisolated static func string(from buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private nonisolated static func cString(in bytes: UnsafeRawBufferPointer) -> String {
        let characters = bytes.prefix { $0 != 0 }
        return String(decoding: characters, as: UTF8.self)
    }

    private nonisolated static func path(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: pathCapacity)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return string(from: buffer)
    }

    private nonisolated static func commandLine(of pid: Int32) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0 else { return nil }
        return ProcessArguments.commandLine(fromProcArgs: Array(bytes.prefix(size)))
    }

    private nonisolated static func userName(of uid: UInt32) -> String? {
        var record = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 1024)
        guard getpwuid_r(uid, &record, &buffer, buffer.count, &result) == 0, result != nil,
            let name = record.pw_name
        else { return nil }
        return String(cString: name)
    }
}
