import Foundation

@main
struct XNotchFoldersMigrationTests {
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
        let json = Data(
            #"""
            [{"path":"\/Users\/ada\/Downloads","id":"160067B2-B9B5-4D38-A551-54956C49E95A"},
             {"path":"\/Volumes\/Work","id":"34D13D24-44B6-4C2C-B9C8-6930D8EED4F2","name":"Work"},
             {"path":"\/Users\/ada","id":"76C6F14F-E92B-4ABD-B984-79BD51525F12"}]
            """#.utf8)

        let imported = XNotchFoldersMigration.folders(hasStoredList: false, data: json, homeDirectory: home)
        check(
            "XNotch's folders come over in order, ~-relative",
            imported?.folders.map(\.path) == ["~/Downloads", "/Volumes/Work", "~"])
        check("a custom name comes over", imported?.folders[1].name == "Work")
        check(
            "a list already saved here wins",
            XNotchFoldersMigration.folders(hasStoredList: true, data: json, homeDirectory: home) == nil)
        check(
            "no XNotch file is nothing to do",
            XNotchFoldersMigration.folders(hasStoredList: false, data: nil, homeDirectory: home) == nil)
        check(
            "a list emptied in XNotch stays empty",
            XNotchFoldersMigration.folders(hasStoredList: false, data: Data("[]".utf8), homeDirectory: home)?.isEmpty
                == true)
        check(
            "an unreadable file is nothing to do",
            XNotchFoldersMigration.folders(hasStoredList: false, data: Data("{".utf8), homeDirectory: home) == nil)
        check(
            "the file is where XNotch kept extension data",
            XNotchFoldersMigration.file(homeDirectory: home).path
                == "/Users/ada/Library/Application Support/XNotch/ExtensionData/folders/folders.json")

        print(failures == 0 ? "\nAll XNotchFoldersMigrationTests passed." : "\n\(failures) failure(s).")
        exit(failures == 0 ? 0 : 1)
    }
}
