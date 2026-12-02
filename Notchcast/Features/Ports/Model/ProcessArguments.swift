import Foundation

/// Reads a process's command line out of the `KERN_PROCARGS2` buffer the kernel hands back.
enum ProcessArguments {
    /// argc, the executable path, NUL padding, then argc NUL-terminated arguments, then the env.
    static func commandLine(fromProcArgs bytes: [UInt8]) -> String? {
        let countSize = MemoryLayout<Int32>.size
        guard bytes.count > countSize else { return nil }
        let argc = bytes[..<countSize].withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        guard argc > 0 else { return nil }
        var index = countSize
        while index < bytes.count, bytes[index] != 0 { index += 1 }
        while index < bytes.count, bytes[index] == 0 { index += 1 }
        var arguments: [String] = []
        while arguments.count < argc, index < bytes.count {
            let start = index
            while index < bytes.count, bytes[index] != 0 { index += 1 }
            arguments.append(String(decoding: bytes[start..<index], as: UTF8.self))
            index += 1
        }
        guard !arguments.isEmpty else { return nil }
        return arguments.map(quoted).joined(separator: " ")
    }

    /// Single quotes around an argument with whitespace, so the line pastes back into a shell.
    private static func quoted(_ argument: String) -> String {
        guard argument.isEmpty || argument.contains(where: \.isWhitespace) else { return argument }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
