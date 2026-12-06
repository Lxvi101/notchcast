# Downloader

The downloader saves videos, playlists and audio with [yt-dlp](https://github.com/yt-dlp/yt-dlp), built into
Notchcast: no other app and no URL scheme, just the tools on this Mac. Three commands, owned by
Settings › Downloader. Code names keep the `MacTube` prefix and stored keys stay `macTube`, so
settings, the library and the managed yt-dlp from earlier releases carry over:

| Command               | Opens                                                                         |
| --------------------- | ----------------------------------------------------------------------------- |
| **Download Video**    | `.macTube`, seeded with the copied link; Video's qualities lead               |
| **Download Audio**    | the same screen; Audio's formats lead                                         |
| **Downloads**         | `.macTubeDownloads`: the queue with progress, then the history                |

The Download screen's search field is the link. A valid `http(s)` link is read with
`--dump-single-json --flat-playlist` 250 ms after the last keystroke; the card shows the title,
uploader and length, and below it one row per video quality (Best, 4K, 1440p, 1080p, 720p, 480p) and
audio format (MP3, M4A, Opus, FLAC, Original). The pane's defaults are marked and selected, so ↵
saves the usual way and an arrow key picks another. A playlist adds **Choose Videos…** on top, which
pushes `.macTubePlaylist`: every item picked, the field filters by title, and a typed range such as
`1-12, 18` offers to pick exactly those. ↵ downloads the pick, ⌘↵ toggles a row, ⌘K offers each
quality and format for the pick. A failed read shows why, with **Try Again** and, for a sign-in
failure, **Try with Chrome Sign-In**.

On the Downloads screen ↵ pauses, resumes or retries a job and opens a saved file; ⌘↵ cancels a
running job, removes a finished one, or reveals a saved file. ⌃X removes, ⌃⇧X clears the history,
⌘F reveals, ⌃⌘C copies the link, ⌘O opens it in the browser.

## Invariants

- **Nothing runs while the downloader is idle.** The store is read on first use, not at launch; tools are
  scanned when a download screen or the pane first needs them; there is no timer, poll or status item.
  A download's progress reaches the store at most four times a second.
- **The main app owns every yt-dlp process.** `MacTubeCoordinator` starts each one with
  `MacTubeProcess`, which spawns it with `posix_spawn` in a process group of its own and no inherited
  descriptors, so Pause (`SIGSTOP`), Resume (`SIGCONT`) and Cancel (`SIGTERM`, then `SIGKILL` after
  three seconds) reach the ffmpeg it starts too. A reaped process is never signalled again. Downloads
  keep running with the palette closed; quitting stops every group and saves the queue, which comes
  back with each unfinished job **Interrupted** and retryable (`--continue` resumes its part file).
- **Settings never touches a tool.** The pane reads `MainAppStatus.macTube` and asks through
  `SettingsAction.macTube`; folder and tool pickers write preferences only. The coordinator is never
  built in Settings' process, since it builds the palette.
- **The queue's decisions are pure.** `MacTubeQueuePolicy` fills free slots in order (a paused job
  frees its slot, 1–4 at once), leaves out only an item already queued or running in the same kind
  and playlist position (both would write one file), and retries a sign-in failure through Chrome and
  a format failure at Best/Original. A DRM failure has no Retry.
- **Nothing asked for is skipped.** A video saved before downloads again, and a new job passes
  `--force-overwrites` so yt-dlp replaces a file of the same name rather than reporting it done. Only
  a retry passes `--continue`, to pick up its part file.
- **Quality is a ceiling.** `bv*[height<=N]+ba/b[height<=N]`, never a fallback above it. Video
  merges and remuxes into mp4; audio extracts with `-x --audio-format … --audio-quality 0`. Output is
  `<folder>/[<playlist>/][NNN - ]<title> [<id>].<ext>`, the playlist name made one safe folder. The
  folder is `~/Downloads` itself until one is chosen.
- **Without ffmpeg, single files.** Video picks the best single-file stream under the ceiling and
  nothing is merged, embedded or cut; audio saves the original stream; converting to MP3/M4A/Opus/FLAC
  fails at once, saying ffmpeg is needed. The pane offers `brew install ffmpeg` to copy when Homebrew
  exists.
- **Tools are found, not assumed.** yt-dlp: a chosen path, `/opt/homebrew/bin`, `/usr/local/bin`,
  `/opt/local/bin`, PATH, then Notchcast's own copy in Application Support/`MacTube/bin`. ffmpeg the
  same without the managed copy. The first of deno, node or bun found is passed as `--js-runtimes`,
  which YouTube's player challenges need. A yt-dlp that won't print `--version` counts as missing.
- **Notchcast's own yt-dlp is the official release, verified.** Install reads the latest tag from
  GitHub's API, downloads `yt-dlp_macos` and `SHA2-256SUMS` from that tag on a private ephemeral
  `URLSession`, refuses a checksum mismatch, installs atomically with mode 755 and checks it runs.
  Only that copy is updated, by `yt-dlp --update`: from the pane, or once a day on the first MacTube
  download screen opened while nothing downloads. Every run waits out an update in progress.
- **Chrome sign-in and tool paths never travel.** `--cookies-from-browser chrome` reads another
  app's cookies and a tool path names a program to run, so neither has a settings.json key nor rides a
  backup; the other preferences have file keys under `macTube.` and stay out of backups.
- **Finish and failure report through the message HUD**, as every other Notchcast feature does; there
  are no system notifications.

## Files

| File                                  | Role                                                                  |
| ------------------------------------- | --------------------------------------------------------------------- |
| `Model/MacTubeArguments.swift`        | Every yt-dlp command line, the format selector and output template    |
| `Model/MacTubeOutputParser.swift`     | Progress across a download's streams, processing, the saved path      |
| `Model/MacTubeLink.swift`             | The flat-playlist JSON, read into videos                              |
| `Model/MacTubeFailure.swift`          | Sign-in, DRM, missing format, ffmpeg and interruption, with messages  |
| `Model/MacTubeQueuePolicy.swift`      | Slots, duplicates, retries, history and relaunch recovery             |
| `Model/MacTubeToolPolicy.swift`       | Tool search order, PATH, runtime argument, checksums, update interval |
| `Service/MacTubeProcess.swift`        | One process group, its lines and its exit                             |
| `Service/MacTubeStore.swift`          | `MacTube/library.json`: the queue, the history, the last update check |
| `Service/MacTubeToolScanner.swift`    | Finds the tools and their versions                                    |
| `Service/MacTubeToolInstaller.swift`  | Installs and updates the managed yt-dlp                               |
| `UI/MacTubeCoordinator.swift`         | Commands, lookups, the queue engine, tools                            |

## Not ported

- The original app's own window, Dock presence, tray menu and launch-at-login: the palette, the
  Downloads screen and the HUD do their jobs here.
- Reading the frontmost browser tab's address: it would need a new Automation prompt per browser.
  The copied link seeds the screen instead.
- Thumbnails in rows: each would be a network fetch per row for little gain over the title.
