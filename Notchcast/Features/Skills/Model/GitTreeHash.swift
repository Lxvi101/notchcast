import CryptoKit
import Foundation

/// Git's object ids, so a skill folder can be compared with the tree hash its lock recorded.
enum GitTreeHash {
    struct Entry: Sendable {
        enum Kind: Sendable {
            case directory
            case file(executable: Bool)
            case symlink
        }

        let name: String
        let kind: Kind
        /// The raw 20-byte id of the blob or subtree.
        let id: Data
    }

    static func blobID(_ content: Data) -> Data {
        objectID(kind: "blob", content)
    }

    /// Git sorts by bytes, with a directory compared as if its name ended in `/`.
    static func treeID(_ entries: [Entry]) -> Data {
        let sorted = entries.sorted { sortKey($0).lexicographicallyPrecedes(sortKey($1)) }
        var body = Data()
        for entry in sorted {
            body.append(Data("\(mode(entry.kind)) \(entry.name)\0".utf8))
            body.append(entry.id)
        }
        return objectID(kind: "tree", body)
    }

    static func hex(_ id: Data) -> String {
        id.map { String(format: "%02x", $0) }.joined()
    }

    private static func sortKey(_ entry: Entry) -> [UInt8] {
        if case .directory = entry.kind { return Array((entry.name + "/").utf8) }
        return Array(entry.name.utf8)
    }

    private static func mode(_ kind: Entry.Kind) -> String {
        switch kind {
        case .directory: "40000"
        case .file(let executable): executable ? "100755" : "100644"
        case .symlink: "120000"
        }
    }

    private static func objectID(kind: String, _ content: Data) -> Data {
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("\(kind) \(content.count)\0".utf8))
        hasher.update(data: content)
        return Data(hasher.finalize())
    }
}
