import Foundation

@main
struct PinnedFoldersTests {
    static func main() {
        var failures = 0

        func check(_ description: String, _ condition: @autoclosure () -> Bool) {
            if condition() {
                print("PASS  \(description)")
            } else {
                print("FAIL  \(description)")
                failures += 1
            }
        }

        let home = URL(filePath: "/Users/ada", directoryHint: .isDirectory)
        func paths(_ folders: PinnedFolders) -> [String] { folders.folders.map(\.path) }

        // Paths are kept `~`-relative so a backup means the same folder on another Mac.
        check("home itself is ~", PinnedFolders.storedPath(for: "/Users/ada", homeDirectory: home) == "~")
        check("a trailing slash is dropped", PinnedFolders.storedPath(for: "/Users/ada/", homeDirectory: home) == "~")
        check(
            "a folder in home is ~-relative",
            PinnedFolders.storedPath(for: "/Users/ada/Code/app/", homeDirectory: home) == "~/Code/app")
        check(
            "a sibling of home stays absolute",
            PinnedFolders.storedPath(for: "/Users/adam/Code", homeDirectory: home) == "/Users/adam/Code")
        check(
            "a folder outside home stays absolute",
            PinnedFolders.storedPath(for: "/Volumes/Server Raid", homeDirectory: home) == "/Volumes/Server Raid")
        check("~ expands to home", PinnedFolders.expand("~", homeDirectory: home) == "/Users/ada")
        check("~/x expands into home", PinnedFolders.expand("~/Code", homeDirectory: home) == "/Users/ada/Code")
        check("~x is not home", PinnedFolders.expand("~bob/x", homeDirectory: home) == "~bob/x")
        check("an absolute path is left alone", PinnedFolders.expand("/tmp", homeDirectory: home) == "/tmp")

        check(
            "the starter list is Downloads, Desktop, Documents and home",
            paths(.starter) == ["~/Downloads", "~/Desktop", "~/Documents", "~"])

        var list = PinnedFolders.starter
        let added = list.add(absolutePaths: ["/Users/ada/Code", "/Users/ada/Downloads/", "/Users/ada/Code"], homeDirectory: home)
        check("adding skips what is already pinned", added == 1 && paths(list).last == "~/Code")

        list.move("~/Code", up: true)
        check("move up swaps with the folder above", paths(list) == ["~/Downloads", "~/Desktop", "~/Documents", "~/Code", "~"])
        check("the first folder can't move up", !list.canMove("~/Downloads", up: true))
        check("the last folder can't move down", !list.canMove("~", up: false))
        list.move("~/Downloads", up: true)
        check("a move that can't happen changes nothing", paths(list).first == "~/Downloads")

        list.move(fromOffsets: IndexSet([0]), toOffset: 3)
        check("dragging a row down lands it before the target", paths(list) == ["~/Desktop", "~/Documents", "~/Downloads", "~/Code", "~"])
        list.move(fromOffsets: IndexSet([4]), toOffset: 0)
        check("dragging a row up lands it at the target", paths(list).first == "~")

        list.rename("~/Code", to: "  Projects ", systemName: "Code")
        check("a name is trimmed", list.folders.first { $0.path == "~/Code" }?.name == "Projects")
        list.rename("~/Code", to: "Code", systemName: "Code")
        check("Finder's own name is no custom name", list.folders.first { $0.path == "~/Code" }?.name == nil)
        list.rename("~/Code", to: "Projects", systemName: "Code")
        list.remove("~/Desktop")
        check("remove takes the folder out", !paths(list).contains("~/Desktop"))

        let stored = list.stored
        check("only custom names are stored", stored.first { $0["path"] == "~/Code" }?["name"] == "Projects")
        check("a folder without a name stores only its path", stored.first { $0["path"] == "~" }?.count == 1)
        check("the stored list round-trips", PinnedFolders(stored: stored) == list)
        check(
            "an entry without a path is dropped, not the list",
            paths(PinnedFolders(stored: [["name": "x"], ["path": "~/a"], ["path": "~/a"]])) == ["~/a"])

        let named = PinnedFolders([PinnedFolder(path: "~/Development", name: "Code"), PinnedFolder(path: "~/Music")])
        let display: (PinnedFolder) -> String = { $0.customName ?? ($0.path as NSString).lastPathComponent }
        check("an empty query matches every folder", named.matching("  ", displayName: display).count == 2)
        check("the shown name matches", named.matching("code", displayName: display).map(\.path) == ["~/Development"])
        check("the path matches too", named.matching("devel", displayName: display).map(\.path) == ["~/Development"])
        check("nothing matches nothing", named.matching("zzz", displayName: display).isEmpty)

        print(failures == 0 ? "\nAll PinnedFoldersTests passed." : "\n\(failures) failure(s).")
        exit(failures == 0 ? 0 : 1)
    }
}
