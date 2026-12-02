# Keep Awake

Keeps the Mac from sleeping: open-ended, for a length of time, until a time, while an app runs, or
on a weekly schedule. Eight launcher commands, a palette screen for each one that needs a choice, a
menu bar cup, and a Settings pane. Everything lives in `Features/KeepAwake/`.

## Invariants

- **IOKit power assertions, never a `caffeinate` process.** A session holds one `PowerAssertion`
  per kind of sleep the While Caffeinated boxes choose (`KeepAwakeOptions.assertions`), named
  "Notchcast Keep Awake" in `pmset -g assertions`. Dropping the last reference releases one, and so
  does the process ending, so a quit or a crash can never leave the Mac held awake. With every box
  cleared a session still holds `PreventUserIdleSystemSleep`, the way `caffeinate` with no flags does.
- **Nothing runs while nothing is asked.** With no session and no unpaused schedule there is no
  assertion, no timer, no observer and, under the default **While Caffeinated** menu bar setting, no
  status item. `KeepAwakeCoordinator.start()` at launch reads the schedules from `UserDefaults` and
  resolves once; that is all launch costs.
- **One sleep, never a poll.** `KeepAwakePolicy.resolve` returns the session that holds the Mac
  awake and the single next moment anything can change by the clock alone (a timed session's end, a
  schedule window's start or end). The coordinator arms one `Task.sleep` to it and re-resolves when it
  fires. Waking from sleep, a clock change and a time zone change re-resolve too, and re-take the
  assertions, because each timed assertion also carries a kernel `TimeoutSeconds` that counts elapsed
  time rather than the wall clock. Caffeinate While watches
  `NSWorkspace.didTerminateApplicationNotification` for the one process it is tied to.
- **The user's session wins, a schedule fills in.** There is at most one manual session. While one is
  live it holds the assertions, whatever the schedules say; when it ends or is stopped, a schedule
  window in force takes over again. A window's session starts at the window's own start, so
  re-resolving inside it yields an equal session and keeps the assertions already held.
- **Decaffeinate never fights a schedule.** Inside an unpaused window, Decaffeinate refuses with a
  HUD naming the end of the window (pause it on the schedules screen), unless **Decaffeinate pauses a running schedule** is on, which
  pauses that weekday and stops. A pause stays until Resume, on later weeks too, as the schedule
  screen shows it.
- **A session ends with Notchcast.** Sessions are not persisted: a relaunch resumes only what the
  schedules say, plus an open-ended session when **Caffeinate when Notchcast opens** is on and no
  window is in force.
- **The Model is pure.** `Model/` parses what is typed and decides who holds the Mac awake; it takes
  the clock and the `Calendar` as parameters, and `KeepAwakeTests` compiles it as shipped.

## Commands

| Command               | Does                                                                |
| --------------------- | ------------------------------------------------------------------- |
| Caffeinate            | an open-ended session                                               |
| Decaffeinate          | stops the session, subject to the schedule rule above               |
| Toggle Caffeinate     | Caffeinate when idle, Decaffeinate when not                         |
| Caffeinate for…       | a typed duration in its inline field; empty, the duration screen    |
| Caffeinate Until      | a typed time in its inline field; empty, the time screen            |
| Caffeinate While      | the running-apps screen; the session ends when the chosen app quits |
| Schedule Caffeination | the schedules screen                                                |
| Caffeinate Status     | a HUD saying what holds the Mac awake and until when                |

Each is a `CommandID`, so it takes an alias, a global shortcut and a deeplink like any built-in, and
the Keep Awake pane lists all eight (`SettingsTab.keepAwake.ownedCommands`). There is no feature
switch: nothing runs until a command does. Every route (row, shortcut, link, menu bar) goes through
`KeepAwakeCoordinator.run(_:argument:)`, and every result is reported by the message HUD.

**Typed input.** Caffeinate for… and Caffeinate Until carry one optional inline field in root
search (`KeepAwakeArgumentsAccessory`), the way a quicklink's arguments do; a deeplink's text fills it
too. `KeepAwakeDuration` reads `90` (minutes), `1h30m`, `1h 30m`, `45s`, `2 hours`, `1.5h` and `1:30`;
a bare number after a unit takes the next smaller one (`1h 30`). `KeepAwakeTimeOfDay` reads `5pm`,
`5:30 pm`, `17:30`, `17.30`, `0930`, `noon` and `midnight`. A time with no am/pm, at most 12 and not
zero-padded (`5`, `5:30`) is ambiguous and takes whichever of morning or evening comes first; anything
else names one time, tomorrow once today's has passed.

**Schedules.** One window per weekday, typed on the schedules screen and saved with ↵:
`Weekdays from 9:00 to 17:00`, `Mon-Fri 9am-5pm`, `every day except Saturday and Sunday 9:00 to
17:30`, `Fri-Mon 10-14`. Days are English names and abbreviations, the Mac's own weekday names,
`weekdays`, `weekends`, `daily` and `every day`, with ranges and `except`; no day means every day. An
unmarked end that would come before the start moves on twelve hours (`9 to 5`). A window may not cross
midnight. A day already scheduled is replaced, and the row says so before ↵. The rows pause or resume
with ↵ and delete with ⌃X. Schedules are user content in `UserDefaults` (`keepAwakeSchedules`), kept
by `KeepAwakeScheduleStore` in the main app; they are not preferences, so neither a backup nor
settings.json carries them.

## The menu bar

`KeepAwakeMenuBarController` owns one `NSStatusItem`, created by `applyMenuBar()` only while
**Show in Menu Bar** says so (Always, While Caffeinated, Never) and removed otherwise. Its glyph is
the chosen cup, filled while caffeinated. The menu is rebuilt in `menuNeedsUpdate`, so the status line
and time left are current each time it opens without a timer in between: Decaffeinate, Indefinitely,
the seven duration presets (a checked row is the running session, and choosing it again stops it),
Until…, While an App Is Running…, Schedule Caffeination… and Keep Awake Settings….

## Settings

| Setting                                | Key                                     | Default           |
| -------------------------------------- | --------------------------------------- | ----------------- |
| Prevent display sleep                  | `keepAwake.preventsDisplaySleep`        | on                |
| Allow screen saver                     | `keepAwake.allowsScreenSaver`           | off               |
| Prevent system sleep                   | `keepAwake.preventsSystemSleep`         | on                |
| Prevent disk sleep                     | `keepAwake.preventsDiskSleep`           | on                |
| Prevent sleep on power adapter         | `keepAwake.preventsSleepOnPowerAdapter` | off               |
| Show in Menu Bar                       | `keepAwake.menuBar`                     | While Caffeinated |
| Menu Bar Icon                          | `keepAwake.menuBarIcon`                 | Cup               |
| Caffeinate when Notchcast opens        | `keepAwake.startsOnLaunch`              | off               |
| Decaffeinate pauses a running schedule | `keepAwake.stopPausesSchedules`         | off               |

A changed box applies to the session already running (`applyOptions()`), not only the next one.
**Prevent sleep on power adapter** is `PreventSystemSleep`, which IOKit honours only on AC power, so
it also covers a closed lid. **Allow screen saver**: holding the display on stops loginwindow's own
idle screen saver, so while a session holds the display, `ScreenSaverLauncher` reads Lock Screen's
delay (`com.apple.screensaver` `idleTime`, 1200 s when unset, 0 for Never) and the session idle time,
and `KeepAwakeScreenSaverPolicy` decides between starting the screen saver and one sleep until the
delay could next be reached. Never, or no session, stops the watch. All nine ride settings backups.
