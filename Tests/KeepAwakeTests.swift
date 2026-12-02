import Foundation

@main
struct KeepAwakeTests {
    nonisolated(unsafe) static var failures = 0

    static func check(_ description: String, _ condition: @autoclosure () -> Bool) {
        if condition() {
            print("PASS  \(description)")
        } else {
            print("FAIL  \(description)")
            failures += 1
        }
    }

    static func main() {
        testDurations()
        testTimesOfDay()
        testNextOccurrence()
        testScheduleRequests()
        testScheduleStorage()
        testResolution()
        testBoundaries()
        testStopDecision()
        testOptions()
        testScreenSaver()
        testMenuBar()
        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: - Fixtures

    /// A fixed zone, so the DST cases below land the same on every Mac.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        return calendar
    }()

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func time(_ hour: Int, _ minute: Int = 0) -> KeepAwakeTimeOfDay {
        KeepAwakeTimeOfDay(hour: hour, minute: minute)!
    }

    static func seconds(_ text: String) -> Int? { KeepAwakeDuration(parsing: text)?.seconds }

    // 2026-12-02 is a Wednesday (weekday 4).
    static let wednesdayNoon = date(2026, 12, 2, 12)

    // MARK: - Durations

    static func testDurations() {
        check("a bare number is minutes", seconds("90") == 5400)
        check("hours and minutes run together", seconds("1h30m") == 5400)
        check("hours and minutes with a space", seconds("1h 30m") == 5400)
        check("seconds alone", seconds("45s") == 45)
        check("spelled-out units", seconds("2 hours") == 7200)
        check("mixed spelled units with and", seconds("1 hour and 15 minutes") == 4500)
        check("abbreviated words", seconds("2 hrs 5 mins") == 7500)
        check("a decimal hour", seconds("1.5h") == 5400)
        check("days count", seconds("1d") == 86_400)
        check("a stopwatch reading is hours and minutes", seconds("1:30") == 5400)
        check("a trailing bare number takes the next smaller unit", seconds("1h 30") == 5400)
        check("minutes then a bare number is seconds", seconds("2m 10") == 130)
        check("upper case reads the same", seconds("1H 30M") == 5400)
        check("surrounding space is ignored", seconds("  20m ") == 1200)
        check("zero is no duration", seconds("0") == nil)
        check("zero minutes is no duration", seconds("0m") == nil)
        check("empty is no duration", seconds("") == nil)
        check("an unknown unit is refused", seconds("5 weeks") == nil)
        check("a repeated unit is refused", seconds("1h 2h") == nil)
        check("a bare number after seconds has nowhere to go", seconds("10s 5") == nil)
        check("words are refused", seconds("soon") == nil)
        check("a negative number is refused", seconds("-5") == nil)
        check("more than a year is refused", seconds("400d") == nil)
        check("a stopwatch reading needs two-digit minutes", seconds("1:3") == nil)
        check("a stopwatch reading caps minutes", seconds("1:75") == nil)
        let duration = KeepAwakeDuration(seconds: 93_784)!
        check(
            "components split a long duration",
            duration.days == 1 && duration.hours == 2 && duration.minutes == 3
                && duration.remainingSeconds == 4)
        check("presets are the menu's seven", KeepAwakeDuration.presets.map(\.seconds).first == 600)
    }

    // MARK: - Times of day

    static func reading(_ text: String) -> (Int, Int, Bool)? {
        KeepAwakeTimeOfDay.read(text).map { ($0.time.hour, $0.time.minute, $0.isExplicit) }
    }

    static func testTimesOfDay() {
        check("5pm", reading("5pm").map { $0 == (17, 0, true) } ?? false)
        check("5 pm with a space", reading("5 pm").map { $0 == (17, 0, true) } ?? false)
        check("5:30 pm", reading("5:30 pm").map { $0 == (17, 30, true) } ?? false)
        check("5:30pm", reading("5:30pm").map { $0 == (17, 30, true) } ?? false)
        check("p.m. with dots", reading("5 p.m.").map { $0 == (17, 0, true) } ?? false)
        check("a lone a after digits", reading("9a").map { $0 == (9, 0, true) } ?? false)
        check("17:30 is a 24-hour time", reading("17:30").map { $0 == (17, 30, true) } ?? false)
        check("17.30 with a dot", reading("17.30").map { $0 == (17, 30, true) } ?? false)
        check("0930 as four digits", reading("0930").map { $0 == (9, 30, true) } ?? false)
        check("09:00 zero-padded is explicit", reading("09:00").map { $0 == (9, 0, true) } ?? false)
        check("5 alone is ambiguous", reading("5").map { $0 == (5, 0, false) } ?? false)
        check("5:30 alone is ambiguous", reading("5:30").map { $0 == (5, 30, false) } ?? false)
        check("12am is midnight", reading("12am").map { $0 == (0, 0, true) } ?? false)
        check("12pm is noon", reading("12pm").map { $0 == (12, 0, true) } ?? false)
        check("24 is midnight", reading("24").map { $0 == (0, 0, true) } ?? false)
        check("noon", reading("noon").map { $0 == (12, 0, true) } ?? false)
        check("midnight", reading("midnight").map { $0 == (0, 0, true) } ?? false)
        check("13pm is refused", reading("13pm") == nil)
        check("25 is refused", reading("25") == nil)
        check("24:30 is refused", reading("24:30") == nil)
        check("5:60 is refused", reading("5:60") == nil)
        check("letters are refused", reading("five") == nil)
        check("empty is refused", reading("") == nil)
        check("a trailing p alone is refused", reading("p") == nil)
        check("ordered by minutes", time(9) < time(17, 30))
        let encoded = try? JSONEncoder().encode(time(9, 30))
        check("encodes as minutes", encoded.flatMap { String(data: $0, encoding: .utf8) } == "570")
        check(
            "an out-of-range minute does not decode",
            (try? JSONDecoder().decode(KeepAwakeTimeOfDay.self, from: Data("1440".utf8))) == nil)
    }

    static func testNextOccurrence() {
        func next(_ text: String, after now: Date) -> Date? {
            KeepAwakeTimeOfDay.nextOccurrence(of: text, after: now, calendar: calendar)
        }
        check("5pm later today", next("5pm", after: wednesdayNoon) == date(2026, 12, 2, 17))
        check("9am rolls to tomorrow", next("9am", after: wednesdayNoon) == date(2026, 12, 3, 9))
        check("an ambiguous 5 takes this evening", next("5", after: wednesdayNoon) == date(2026, 12, 2, 17))
        check(
            "an ambiguous 11 takes tonight rather than tomorrow morning",
            next("11", after: wednesdayNoon) == date(2026, 12, 2, 23))
        check(
            "an ambiguous 5 in the small hours takes this morning",
            next("5", after: date(2026, 12, 2, 1)) == date(2026, 12, 2, 5))
        check(
            "a zero-padded 05:00 is the morning, so tomorrow",
            next("05:00", after: wednesdayNoon) == date(2026, 12, 3, 5))
        check(
            "the same minute is not after now",
            next("17:00", after: date(2026, 12, 2, 17)) == date(2026, 12, 3, 17))
        check(
            "an ambiguous 12 at noon means midnight", next("12", after: wednesdayNoon) == date(2026, 12, 3, 0)
        )
        check("nonsense has no occurrence", next("later", after: wednesdayNoon) == nil)
        // Berlin skips 02:00–03:00 on 2026-03-29.
        let beforeSpring = date(2026, 3, 29, 1)
        check(
            "a skipped hour moves to the next valid time",
            next("02:30", after: beforeSpring).map { $0 > beforeSpring } ?? false)
    }

    // MARK: - Schedule requests

    static func request(_ text: String) -> KeepAwakeScheduleRequest? {
        try? KeepAwakeScheduleRequest.parse(text).get()
    }

    static func problem(_ text: String) -> KeepAwakeScheduleRequest.Problem? {
        if case .failure(let problem) = KeepAwakeScheduleRequest.parse(text) { return problem }
        return nil
    }

    static func testScheduleRequests() {
        let weekdays = request("Weekdays from 09:00 to 17:00")
        check("weekdays are Monday to Friday", weekdays?.weekdays == [2, 3, 4, 5, 6])
        check("the start is read", weekdays?.start == time(9))
        check("the end is read", weekdays?.end == time(17))
        check(
            "named days with and",
            request("Monday and Tuesday from 12:00 to 14:00")?.weekdays == [2, 3])
        check(
            "every day except the weekend",
            request("every day except Saturday and Sunday from 09:00 to 17:00")?.weekdays == [2, 3, 4, 5, 6])
        check(
            "except alone starts from every day",
            request("except Sunday 9:00-17:00")?.weekdays == [2, 3, 4, 5, 6, 7])
        check("no days means every day", request("09:00 to 17:00")?.weekdays == Array(1...7))
        check("a dashed day range", request("Mon-Fri 9am-5pm")?.weekdays == [2, 3, 4, 5, 6])
        check("a dashed range reads its times", request("Mon-Fri 9am-5pm")?.end == time(17))
        check("a spelled range", request("Monday to Thursday 8:30 to 12:00")?.weekdays == [2, 3, 4, 5])
        check("a wrapping range", request("Fri-Mon 10:00-14:00")?.weekdays == [1, 2, 6, 7])
        check("an en dash range", request("Tue–Thu 10:00–11:00")?.weekdays == [3, 4, 5])
        check("bare hours count as times", request("Mon-Fri 9-17")?.end == time(17))
        check("9 to 5 ends in the afternoon", request("weekdays 9 to 5")?.end == time(17))
        check("split meridiems", request("weekends 10 am to 2 pm")?.end == time(14))
        check("weekends", request("weekends 10:00-16:00")?.weekdays == [1, 7])
        check("abbreviations with dots", request("Mon. and Wed. 9:00-10:00")?.weekdays == [2, 4])
        check("plurals", request("Mondays 9:00-10:00")?.weekdays == [2])
        check("commas separate days", request("Mon, Wed, Fri 9:00-10:00")?.weekdays == [2, 4, 6])
        check("daily", request("daily 7:00-8:00")?.weekdays == Array(1...7))
        check(
            "localized day names are offered by the caller",
            (try? KeepAwakeScheduleRequest.parse(
                "montag 9:00-10:00", dayNames: [["sonntag"], ["montag"], [], [], [], [], []]
            ).get())?.weekdays == [2])
        check("one time is not enough", problem("Monday 09:00") == .missingTimes)
        check("three times are too many", problem("9:00 10:00 11:00") == .missingTimes)
        check("an end before the start is refused", problem("Monday 17:00 to 09:00") == .endNotAfterStart)
        check("an equal start and end is refused", problem("Monday 09:00 to 09:00") == .endNotAfterStart)
        check("a misspelled day is named", problem("Mondya 9:00-10:00") == .unknownWord("mondya"))
        check(
            "excepting every day leaves nothing",
            problem("every day except weekdays and weekends 9:00-10:00") == .nothingLeftAfterExcept)
        check(
            "a request becomes one schedule per day",
            request("Mon-Wed 9:00-10:00")?.schedules.map(\.weekday) == [2, 3, 4])
    }

    static func testScheduleStorage() {
        let schedules = [
            KeepAwakeSchedule(weekday: 1, start: time(9), end: time(10))!,
            KeepAwakeSchedule(weekday: 2, start: time(8), end: time(17), isPaused: true)!
        ]
        let data = try? JSONEncoder().encode(schedules)
        check("schedules round-trip", KeepAwakeSchedule.decodeList(data) == schedules)
        check("nothing stored is no schedule", KeepAwakeSchedule.decodeList(nil).isEmpty)
        check(
            "an inverted window does not decode",
            KeepAwakeSchedule.decodeList(Data(#"[{"weekday":2,"start":600,"end":540}]"#.utf8)).isEmpty)
        check(
            "a missing pause flag reads as running",
            KeepAwakeSchedule.decodeList(Data(#"[{"weekday":2,"start":540,"end":600}]"#.utf8)).first?.isPaused
                == false)
        check(
            "an end before the start makes no schedule",
            KeepAwakeSchedule(weekday: 2, start: time(10), end: time(9)) == nil)
        check(
            "weekday 8 makes no schedule", KeepAwakeSchedule(weekday: 8, start: time(9), end: time(10)) == nil
        )
        let ordered = KeepAwakeSchedule.normalized(
            [
                KeepAwakeSchedule(weekday: 1, start: time(9), end: time(10))!,
                KeepAwakeSchedule(weekday: 3, start: time(9), end: time(10))!,
                KeepAwakeSchedule(weekday: 2, start: time(9), end: time(10))!,
                KeepAwakeSchedule(weekday: 3, start: time(11), end: time(12))!
            ], firstWeekday: 2)
        check("a Monday-first week puts Sunday last", ordered.map(\.weekday) == [2, 3, 1])
        check("the later entry for a day wins", ordered[1].start == time(11))
    }

    // MARK: - Resolution

    static let wednesdayWork = KeepAwakeSchedule(weekday: 4, start: time(9), end: time(17))!

    static func testResolution() {
        let none = KeepAwakePolicy.resolve(manual: nil, schedules: [], now: wednesdayNoon, calendar: calendar)
        check("nothing asked holds nothing", none.active == nil && none.wake == nil)

        let manual = KeepAwakeSession.lasting(KeepAwakeDuration(seconds: 600)!, now: wednesdayNoon)
        let timed = KeepAwakePolicy.resolve(
            manual: manual, schedules: [], now: wednesdayNoon, calendar: calendar)
        check("a timed session is active", timed.active == manual)
        check("a timed session wakes at its end", timed.wake == wednesdayNoon.addingTimeInterval(600))

        let later = wednesdayNoon.addingTimeInterval(600)
        let expired = KeepAwakePolicy.resolve(manual: manual, schedules: [], now: later, calendar: calendar)
        check("a session ends at its end", expired.manual == nil && expired.active == nil)

        let scheduled = KeepAwakePolicy.resolve(
            manual: nil, schedules: [wednesdayWork], now: wednesdayNoon, calendar: calendar)
        check("a window in force is active", scheduled.active?.reason == .schedule(weekday: 4))
        check("a window's session ends with it", scheduled.active?.ends == date(2026, 12, 2, 17))
        check(
            "a window's session starts with it, so it stays equal",
            scheduled.active?.started == date(2026, 12, 2, 9))
        check("a window wakes at its end", scheduled.wake == date(2026, 12, 2, 17))

        let overridden = KeepAwakePolicy.resolve(
            manual: manual, schedules: [wednesdayWork], now: wednesdayNoon, calendar: calendar)
        check("the user's session wins over a window", overridden.active == manual)
        check("and wakes at the sooner end", overridden.wake == wednesdayNoon.addingTimeInterval(600))
        let resumed = KeepAwakePolicy.resolve(
            manual: manual, schedules: [wednesdayWork], now: later, calendar: calendar)
        check("the window takes back over once the user's session ends", resumed.active?.isScheduled == true)

        var paused = wednesdayWork
        paused.isPaused = true
        let pausedResolution = KeepAwakePolicy.resolve(
            manual: nil, schedules: [paused], now: wednesdayNoon, calendar: calendar)
        check(
            "a paused window holds nothing and arms nothing",
            pausedResolution.active == nil && pausedResolution.wake == nil)

        let indefinite = KeepAwakeSession.indefinite(now: wednesdayNoon)
        let forever = KeepAwakePolicy.resolve(
            manual: indefinite, schedules: [wednesdayWork], now: date(2026, 12, 2, 18), calendar: calendar)
        check("an indefinite session outlives a window's end", forever.active == indefinite)

        let app = KeepAwakeSession.whileRunning(name: "Xcode", processID: 42, now: wednesdayNoon)
        check("an app session never times out", app.isLive(at: date(2030, 1, 1, 0)))
        check(
            "an until in the past is refused",
            KeepAwakeSession.until(wednesdayNoon, now: wednesdayNoon) == nil)
        check(
            "remaining seconds round up",
            manual.remainingSeconds(at: wednesdayNoon.addingTimeInterval(0.5)) == 600)
        check(
            "an indefinite session has no remaining time",
            indefinite.remainingSeconds(at: wednesdayNoon) == nil)
    }

    static func testBoundaries() {
        func next(_ schedules: [KeepAwakeSchedule], after now: Date) -> Date? {
            KeepAwakePolicy.nextBoundary(schedules: schedules, after: now, calendar: calendar)
        }
        check(
            "before a window, its start is next",
            next([wednesdayWork], after: date(2026, 12, 2, 8)) == date(2026, 12, 2, 9))
        check(
            "inside a window, its end is next",
            next([wednesdayWork], after: wednesdayNoon) == date(2026, 12, 2, 17))
        check(
            "after a window, next week's start is next",
            next([wednesdayWork], after: date(2026, 12, 2, 18)) == date(2026, 12, 9, 9))
        let friday = KeepAwakeSchedule(weekday: 6, start: time(10), end: time(11))!
        check(
            "the nearest day wins",
            next([friday, wednesdayWork], after: date(2026, 12, 2, 18)) == date(2026, 12, 4, 10))
        check(
            "a window's exact start counts as inside",
            KeepAwakePolicy.window(schedules: [wednesdayWork], at: date(2026, 12, 2, 9), calendar: calendar)
                != nil)
        check(
            "a window's exact end counts as outside",
            KeepAwakePolicy.window(schedules: [wednesdayWork], at: date(2026, 12, 2, 17), calendar: calendar)
                == nil)
        check(
            "another day's window is not today's",
            KeepAwakePolicy.window(schedules: [friday], at: wednesdayNoon, calendar: calendar) == nil)
        // Berlin falls back on 2026-10-25, a Sunday; a window that day still lands on its wall times.
        let sunday = KeepAwakeSchedule(weekday: 1, start: time(9), end: time(17))!
        check(
            "a DST change keeps the wall-clock start",
            next([sunday], after: date(2026, 10, 25, 1)) == date(2026, 10, 25, 9))
    }

    static func testStopDecision() {
        func decide(
            _ schedules: [KeepAwakeSchedule], at now: Date, pauses: Bool
        ) -> KeepAwakePolicy.StopDecision {
            KeepAwakePolicy.stopDecision(
                schedules: schedules, now: now, calendar: calendar, pausesSchedules: pauses)
        }
        check("no window just stops", decide([], at: wednesdayNoon, pauses: false) == .stop)
        check(
            "a window outside its hours just stops",
            decide([wednesdayWork], at: date(2026, 12, 2, 18), pauses: false) == .stop)
        check(
            "a running window refuses",
            decide([wednesdayWork], at: wednesdayNoon, pauses: false) == .refuse(until: date(2026, 12, 2, 17))
        )
        check(
            "with the setting on, it pauses that day",
            decide([wednesdayWork], at: wednesdayNoon, pauses: true) == .pauseAndStop(weekday: 4))
    }

    static func testOptions() {
        check(
            "the defaults hold display, idle and disk",
            KeepAwakeOptions().assertions == [.displayIdle, .systemIdle, .diskIdle])
        var all = KeepAwakeOptions()
        all.preventsSleepOnAC = true
        check("AC adds the system assertion", all.assertions.last == .system)
        var none = KeepAwakeOptions()
        none.preventsDisplaySleep = false
        none.preventsSystemSleep = false
        none.preventsDiskSleep = false
        check("nothing chosen still keeps the system awake", none.assertions == [.systemIdle])
        check(
            "assertion names are IOKit's",
            KeepAwakeOptions.Assertion.displayIdle.rawValue == "PreventUserIdleDisplaySleep")
        var saver = KeepAwakeOptions()
        saver.allowsScreenSaver = true
        check("the screen saver is watched while the display is held", saver.watchesScreenSaver)
        saver.preventsDisplaySleep = false
        check("and not when it isn't", !saver.watchesScreenSaver)
    }

    static func testScreenSaver() {
        typealias Policy = KeepAwakeScreenSaverPolicy
        check("Never means off", Policy.step(idle: 9999, delay: 0, isLocked: false, isRunning: false) == .off)
        check(
            "no delay means off",
            Policy.step(idle: 9999, delay: nil, isLocked: false, isRunning: false) == .off)
        check(
            "idle past the delay launches",
            Policy.step(idle: 600, delay: 300, isLocked: false, isRunning: false) == .launch)
        check(
            "idle short of it waits the rest",
            Policy.step(idle: 100, delay: 300, isLocked: false, isRunning: false) == .wait(200))
        check(
            "a near miss waits the minimum",
            Policy.step(idle: 299, delay: 300, isLocked: false, isRunning: false) == .wait(5))
        check(
            "a locked screen waits a full delay",
            Policy.step(idle: 600, delay: 300, isLocked: true, isRunning: false) == .wait(300))
        check(
            "a running screen saver waits a full delay",
            Policy.step(idle: 600, delay: 300, isLocked: false, isRunning: true) == .wait(300))
    }

    static func testMenuBar() {
        check("always shows idle", KeepAwakeMenuBarVisibility.always.shows(isActive: false))
        check("while caffeinated hides idle", !KeepAwakeMenuBarVisibility.whileActive.shows(isActive: false))
        check("while caffeinated shows active", KeepAwakeMenuBarVisibility.whileActive.shows(isActive: true))
        check("never hides active", !KeepAwakeMenuBarVisibility.never.shows(isActive: true))
        check(
            "an active cup is filled",
            KeepAwakeMenuBarIcon.cup.symbol(isActive: true) == "cup.and.saucer.fill")
        check("an idle mug is outlined", KeepAwakeMenuBarIcon.mug.symbol(isActive: false) == "mug")
    }
}
