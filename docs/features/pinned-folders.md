# Pinned Folders

The folders you open most, one command away: **Pinned Folders** lists them in the order you pinned
them, ↵ opens one in Finder, and ⌘1…⌘0 open the first ten without moving the selection. It replaces
XNotch's Folders extension, whose notch page did the same with 1–9. Everything lives in
`Features/PinnedFolders/`.

## Invariants

- **The list is a preference, not a store.** `AppSettings.pinnedFolders` is a plist array of
  `["path": …, "name": …]` in defaults, so the Settings process edits it through the shared mirror,
  a backup carries it, and settings.json spells it `"folders.pinned"`. There is no file of its own.
- **A path is a folder's identity, and it is kept `~`-relative.** `PinnedFolders.storedPath` writes
  anything under home as `~/…`, so a backup restored on another Mac means the same folder there. Two
  entries can never share a path; adding one that is already pinned is a no-op. iCloud does not sync
  the list, as it does not sync File Search's scopes: another Mac's disk is not this one's.
- **No key means the starter folders.** Until the list is first saved, it reads as Downloads,
  Desktop, Documents and home. An emptied list is saved as an empty array, so it stays empty.
- **Reading the list touches no disk.** Finder names are cached per path (`PinnedFolderNames`) and
  row icons come through `IconCache`'s fitted, async path. A missing folder is not checked up front:
  opening it reports the system's own error through `DialogController`, and the Settings pane marks it.
- **`Model/` stays Foundation-only** for `PinnedFoldersTests`; the home directory is injected.

## Actions

| Key     | Pinned Folders                                                          |
| ------- | ----------------------------------------------------------------------- |
| ↵       | Open in Finder; with nothing pinned, Pin Folder…                        |
| ⌘↵ · ⌘F | Show in Finder (selects the folder in its parent)                       |
| ⌘1…⌘0   | Open the folder in that position among the rows shown                   |
| ⌃⌘C     | Copy the full path                                                      |
| ⌘N      | Pin Folder…: an open panel, several at once; the palette steps aside    |
| ⌃X      | Unpin, without asking: nothing on disk changes, and ⌘N brings it back   |

⌘K also offers Move Up and Move Down while the search field is empty, since moving through a
filtered list would jump over rows you can't see.

Settings › Pinned Folders lists the folders with a name field (blank follows Finder), ↑/↓ and
remove buttons, Pin Folder… and Restore Defaults, then the command's alias and shortcut.

## Coming from XNotch

`XNotchFoldersMigration` reads `~/Library/Application Support/XNotch/ExtensionData/folders/folders.json`
on launch while Pinned Folders has never been saved, and saves what it finds, names included. See
[migrations.md](../migrations.md).

## Standalone harness

```sh
./Scripts/run-tests.sh PinnedFoldersTests XNotchFoldersMigrationTests
```
