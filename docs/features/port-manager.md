# Port Manager

Three launcher commands and an optional menu bar item for the TCP ports this Mac listens on:

- **Open Ports** (`.openPorts`): every listening port, lowest first, one row per process and port.
  The selected row's process is described beside the list: PID, user, bind addresses, other ports,
  executable, parent and command line.
- **Kill Process Listening on Port**: takes the port as an inline field in root search. Its
  shortcut opens root search on the row with the field focused.
- **Named Ports** (`.namedPorts`): labels for ports, shown in Open Ports and the menu, and searchable.
  The search field is the editor: type `3000 Next.js` (or `Next.js 3000`) and ↵ saves it.

Settings › Port Manager holds the commands, the Kill Signal (Ask Each Time, SIGTERM or SIGKILL), the
Primary Action for ↵ in Open Ports, and Show Open Ports in Menu Bar (off by default).

## Invariants

- **Nothing scans while idle.** `PortSession` scans only on request: when Open Ports opens (through
  `PaletteCoordinator.onScreenOpening`), on ⌘R, once after a kill, and when the menu bar item's menu
  opens. There is no timer, no polling and no observer. The menu is rebuilt in `menuNeedsUpdate`
  from the last scan, and rebuilt again when the scan it started lands while it is still open.
- **No `lsof`, no subprocess.** `PortScanner` reads libproc directly: `proc_listallpids`,
  `PROC_PIDLISTFDS`, `PROC_PIDFDSOCKETINFO` (TCP in `TSI_S_LISTEN`), `PROC_PIDTBSDINFO`,
  `proc_pidpath` and `KERN_PROCARGS2`. A scan takes a few milliseconds and runs off the main actor.
  A process libproc won't open (another user's, or root's) is skipped silently, the way `lsof`
  without `sudo` skips it. Raw structs stay in `PortScanner`; `Model/` only sees plain values.
- **A kill is aimed at a process, not a PID.** Each scanned process carries its start time
  (`ProcessIdentity`). `ProcessSignalRunner` re-reads it right before `kill(2)`, and a PID that
  now belongs to a different process is refused with nothing sent. The runner then waits for the
  kernel's exit event (`DispatchSource` process source), up to one second, rather than polling. A
  zombie counts as exited.
- **A survivor is offered SIGKILL, never killed with it unasked.** SIGTERM that doesn't end a process
  reports "Still Running" through `DialogController` with Force Kill as the recovery.
- **Ask Each Time asks through Notchcast's own surfaces.** ↵ and Kill Process Listening on Port ask
  with `DialogController.choose`; ⌘K and the menu bar list one row per signal instead, so the menu
  is the question. Never `NSAlert`. Killing a parent always confirms, since it can take apps or macOS
  down with it; launchd and a parent libproc can't describe are never offered.
- **Port names are a preference.** `AppSettings.portNames` is a `[String: String]` in defaults (port
  as its decimal string), so Settings' mirror merges two processes' edits entry by entry, a backup
  carries it, and settings.json spells it `"ports.names": { "3000": "Next.js" }`.
- **The menu bar item exists only while its setting is on.** `PortCoordinator.applyMenuBarItem`
  creates the `NSStatusItem` when the setting turns on and removes it when it turns off.

## Actions

| Key   | Open Ports                                                                 |
| ----- | -------------------------------------------------------------------------- |
| ↵     | The Primary Action setting: Kill, Open in Browser, Copy URL, Copy Port or Show in Finder |
| ⌘↵    | Open in Browser (`http://localhost:<port>`); Kill when ↵ already opens it  |
| ⌃⇧Q   | Kill with the Kill Signal setting; SIGTERM under Ask Each Time            |
| ⌃⌥⇧Q  | Force Kill (SIGKILL)                                                       |
| ⌃⌘C   | Copy URL                                                                   |
| ⌥⌘C   | Copy Port                                                                  |
| ⌘F    | Show the executable in Finder                                              |
| ⌘E    | Name Port: Named Ports opens over the list with the port typed            |
| ⌘R    | Reload                                                                     |

⌘K also offers Kill Parent, Copy PID, Copy Command Line and Show Parent in Finder.

| Key | Named Ports                                                  |
| --- | ------------------------------------------------------------ |
| ↵   | Save the typed name, or edit the selected one in the field   |
| ⌘E  | Edit the selected name                                       |
| ⌃X  | Delete the selected name, after a confirmation               |
| ⌘N  | Clear the field for a new name                               |

## Left out on purpose

- **Kill All** (`killall` by process name) and **Copy Commands** (`sudo kill -9 …` text): Kill
  and Kill Parent cover what a listener needs, and signalling every process that shares a name
  reaches far past the port in front of you.
- **The exposure filter dropdown**: each port's dot already shows its exposure (green: this Mac only;
  blue: one interface; orange: the network), and typing an address such as `127.0.0.1` filters by it.
- **AI tools** and Windows paths, which have no meaning here.
