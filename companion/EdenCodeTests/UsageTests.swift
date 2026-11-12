import XCTest
@testable import EdenCode

/// The Usage page, its button and the Mac's line (iPhone redesign 8 A, 2026-11-11): the Mac's
/// answer as _code_phone_usage sends it, every word the mockups show (08-usage-connection-a-1,
/// a-2, a-3), and the connection's states.
final class UsageTests: XCTestCase {
    /// A Wednesday morning, 11 Nov 2026, 9:41 AM in the mockups' own zone.
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 9, minute: 41))!
    }

    /// The words as a person reads them (iOS puts a narrow no-break space before AM).
    private func said(_ text: String?) -> String? {
        text?.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    private func window(_ percent: Double? = 38, kind: String = "five_hour", resetsIn: TimeInterval? = 99 * 60,
                        status: String = "allowed", reset: Bool = false) -> PhoneUsage.Window {
        PhoneUsage.Window(kind: kind, percent: percent, status: status, resetsAt: resetsIn.map { now.addingTimeInterval($0) },
                          heard: now.addingTimeInterval(-60), reset: reset)
    }

    private func decode(_ json: String) throws -> PhoneUsage {
        try LiveBackend.decode(PhoneUsage.self, Data(json.utf8))
    }

    // MARK: - The Mac's answer

    func testTheMacsAnswerIsReadWithByModelSessionsAndResets() throws {
        let resets = now.timeIntervalSince1970 + 5940
        let usage = try decode("""
        {"today": 4.51, "day_cap": 20, "recent": [], "by_project": [],
         "by_model": [{"name": "Opus 5.5", "cost": 2.2}, {"name": "Sonnet 5.5", "cost": "1.69"}, {"name": "", "cost": 1},
                      {"name": "Free", "cost": 0}, "junk"],
         "windows": [{"kind": "five_hour", "label": "5-hour limit", "status": "allowed", "percent": 38,
                      "resets_at": \(resets), "heard": \(now.timeIntervalSince1970 - 60)},
                     {"kind": "seven_day", "status": "rejected", "percent": null, "resets_at": null, "heard": null, "reset": true}],
         "plan_heard": \(now.timeIntervalSince1970 - 60),
         "sessions": [{"id": 5, "title": "Fix share-sheet crash", "project": "askeden", "model": "Opus 5.5", "cost": 1.42,
                       "seconds": 2280, "working": true, "waiting": false},
                      {"id": "6", "title": "", "project": "askeden", "cost": 0.61, "seconds": 1080, "waiting": 1},
                      {"title": "no id"}]}
        """)
        XCTAssertEqual(usage.today, 4.51)
        XCTAssertEqual(usage.byModel, [PhoneUsage.ModelCost(name: "Opus 5.5", cost: 2.2), PhoneUsage.ModelCost(name: "Sonnet 5.5", cost: 1.69)])
        XCTAssertEqual(usage.windows[0].resetsAt?.timeIntervalSince1970 ?? 0, resets, accuracy: 0.5)
        XCTAssertEqual(usage.windows[0].status, "allowed")
        XCTAssertTrue(usage.windows[1].reset)
        XCTAssertNil(usage.windows[1].resetsAt)
        XCTAssertEqual(usage.planHeard?.timeIntervalSince1970 ?? 0, now.timeIntervalSince1970 - 60, accuracy: 0.5)
        XCTAssertEqual(usage.sessions.map(\.id), [5, 6])
        XCTAssertTrue(usage.sessions[0].working)
        XCTAssertEqual(usage.sessions[1].title, "askeden")  // (a session with no title is its project)
        XCTAssertTrue(usage.sessions[1].waiting)
    }

    func testAnOlderMacsAnswerStillReads() throws {
        let usage = try decode(#"{"today": 3.25, "day_cap": 0, "windows": [{"kind": "five_hour", "utilization": 0.42}]}"#)
        XCTAssertEqual(usage.byModel, [])
        XCTAssertEqual(usage.sessions, [])
        XCTAssertNil(usage.planHeard)
        XCTAssertEqual(usage.windows[0].percent ?? 0, 42, accuracy: 0.001)
        XCTAssertNil(usage.windows[0].resetsAt)
        XCTAssertNil(UsageText.resets(usage.windows[0], now: now, calendar: calendar))
        XCTAssertNil(UsageText.cap(usage))
        // (the same numbers again redraw nothing: a fresh answer isn't "new")
        XCTAssertEqual(try decode(#"{"today": 3.25, "windows": [{"kind": "five_hour", "utilization": 0.42}]}"#), usage)
        // It can't say each session's cost: the page says why the list is empty.
        XCTAssertFalse(usage.sessionsKnown)
        XCTAssertEqual(UsageText.noSessions(usage), "Each session’s cost shows here once Eden Code on your Mac is updated.")
        let newer = try decode(#"{"today": 3.25, "sessions": []}"#)
        XCTAssertTrue(newer.sessionsKnown)
        XCTAssertEqual(UsageText.noSessions(newer), "Today’s sessions are no longer listed on your Mac.")
        XCTAssertEqual(UsageText.noSessions(try decode(#"{"today": 0, "sessions": []}"#)), "No sessions have run today.")
        XCTAssertEqual(UsageText.noSessions(try decode(#"{"today": 0}"#)), "No sessions have run today.")
    }

    // MARK: - The words (mockups a-1 and a-3)

    func testWhenEachLimitResetsReadsAsTheMockupSaysIt() {
        XCTAssertEqual(said(UsageText.resets(window(), now: now, calendar: calendar)), "Resets in 1 h 39 min, at 11:20 AM")
        XCTAssertEqual(said(UsageText.resets(window(resetsIn: 24 * 60), now: now, calendar: calendar)), "Resets in 24 min, at 10:05 AM")
        let saturday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: 6))!
        let weekly = PhoneUsage.Window(kind: "seven_day", percent: 61, resetsAt: saturday)
        XCTAssertEqual(said(UsageText.resets(weekly, now: now, calendar: calendar)), "Resets Saturday at 6:00 AM")
        let tomorrow = calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 23))!
        XCTAssertEqual(said(UsageText.resets(PhoneUsage.Window(kind: "seven_day", percent: 1, resetsAt: tomorrow), now: now, calendar: calendar)),
                       "Resets tomorrow at 11:00 PM")
        let later = calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 6))!
        XCTAssertEqual(said(UsageText.resets(PhoneUsage.Window(kind: "seven_day", percent: 1, resetsAt: later), now: now, calendar: calendar)),
                       "Resets Nov 20 at 6:00 AM")
        XCTAssertEqual(said(UsageText.resets(window(resetsIn: -60, reset: true), now: now, calendar: calendar)), "Reset at 9:40 AM")
        XCTAssertEqual(UsageText.duration(30), "1 min")
        XCTAssertEqual(UsageText.duration(3600), "1 h")
        XCTAssertEqual(UsageText.duration(5940), "1 h 39 min")
    }

    func testTheLimitsAndTheUpdatedLine() {
        XCTAssertEqual(UsageText.used(window()), "38% used")
        XCTAssertEqual(UsageText.used(window(85.6)), "86% used")
        XCTAssertEqual(UsageText.used(window(nil, kind: "seven_day", status: "rejected")), "Used up")
        XCTAssertNil(UsageText.used(window(nil)))  // (no figure: no meter, never an empty bar)
        XCTAssertNil(UsageText.fill(window(nil)))
        XCTAssertEqual(UsageText.fill(window(90, reset: true)), 0)  // (started over since)
        XCTAssertFalse(UsageText.warns(window(79.4)))
        XCTAssertTrue(UsageText.warns(window(80)))
        XCTAssertEqual(UsageText.name("five_hour"), "5-hour limit")
        XCTAssertEqual(UsageText.name("seven_day"), "Weekly limit")
        XCTAssertEqual(UsageText.updated(now.addingTimeInterval(-10), now: now, calendar: calendar), "Updated just now")
        XCTAssertEqual(UsageText.updated(now.addingTimeInterval(-60), now: now, calendar: calendar), "Updated a minute ago")
        XCTAssertEqual(UsageText.updated(now.addingTimeInterval(-12 * 60), now: now, calendar: calendar), "Updated 12 minutes ago")
        XCTAssertEqual(UsageText.updated(now.addingTimeInterval(-3 * 3600), now: now, calendar: calendar), "Updated 3 hours ago")
        XCTAssertEqual(UsageText.updated(now.addingTimeInterval(-26 * 3600), now: now, calendar: calendar), "Updated yesterday")
        XCTAssertNil(UsageText.updated(nil, now: now))
    }

    func testEachSessionsLineAndTheBars() {
        let fixing = PhoneUsage.SessionCost(id: 5, title: "Fix share-sheet crash", model: "Opus 5.5", cost: 1.42, seconds: 2280, working: true)
        XCTAssertEqual(UsageText.sessionLine(fixing), "Opus 5.5 · 38 min so far")
        XCTAssertEqual(UsageText.sessionLine(PhoneUsage.SessionCost(id: 11, title: "Resume", model: "Model Router", seconds: 600)),
                       "Model Router · 10 min")
        XCTAssertEqual(UsageText.worked(3900, working: false), "1 h 5 min")
        XCTAssertEqual(UsageText.worked(7200, working: true), "2 h so far")
        XCTAssertEqual(UsageText.worked(20, working: false), "under a minute")
        XCTAssertEqual(UsageText.worked(20, working: true), "just started")
        // A working one's time goes on from when the answer came; a resting one's doesn't.
        XCTAssertEqual(UsageText.secondsNow(fixing, fetched: now, now: now.addingTimeInterval(120)), 2400)
        var resting = fixing
        resting.working = false
        XCTAssertEqual(UsageText.secondsNow(resting, fetched: now, now: now.addingTimeInterval(120)), 2280)
        let models = [PhoneUsage.ModelCost(name: "Opus 5.5", cost: 2.20), PhoneUsage.ModelCost(name: "Sonnet 5.5", cost: 1.69),
                      PhoneUsage.ModelCost(name: "Haiku 5", cost: 0.12)]
        XCTAssertEqual(UsageText.bar(2.20, of: models), 1)
        XCTAssertEqual(UsageText.bar(1.69, of: models), 0.768, accuracy: 0.001)  // the mockup's 76.8 %
        XCTAssertEqual(UsageText.bar(0.12, of: models), 0.055, accuracy: 0.001)
        XCTAssertEqual(UsageText.bar(1, of: []), 0)
    }

    func testTheButtonShowsTodaysCostUntilALimitPasses80Percent() {
        XCTAssertEqual(UsageText.button(nil).text, "Usage")
        var usage = PhoneUsage(today: 4.51, dayCap: 20, windows: [window(), window(61, kind: "seven_day")])
        var button = UsageText.button(usage)
        XCTAssertEqual(button.text, "$4.51")
        XCTAssertFalse(button.warn)
        XCTAssertEqual(button.label, "Usage: $4.51 today")
        XCTAssertEqual(UsageText.cap(usage), "of your $20.00 daily cap")
        usage.windows[0].percent = 86
        button = UsageText.button(usage)
        XCTAssertEqual(button.text, "86% used")
        XCTAssertTrue(button.warn)
        XCTAssertEqual(button.label, "Usage: 86% of the 5-hour limit used")
        usage.windows[1].percent = 92  // (the closest to running out)
        XCTAssertEqual(UsageText.button(usage).label, "Usage: 92% of the Weekly limit used")
        usage.windows = [window(nil, status: "rejected")]
        XCTAssertEqual(UsageText.button(usage).text, "Used up")
        XCTAssertEqual(UsageText.button(usage).label, "Usage: the 5-hour limit is used up")
        usage.windows = [window(95, reset: true)]
        XCTAssertEqual(UsageText.button(usage).text, "$4.51")  // (it started over)
    }

    /// The button's gauge is the mockup's own: a dial of radius 9 open at the bottom, over the
    /// top from (5.2, 18.6) to (18.8, 18.6), with its needle and hub inside.
    func testTheGaugeIsTheMockupsOpenDial() {
        let box = GaugeGlyph().path(in: CGRect(x: 0, y: 0, width: 24, height: 24)).cgPath.boundingBoxOfPath
        XCTAssertEqual(box.minX, 3, accuracy: 0.05)
        XCTAssertEqual(box.maxX, 21, accuracy: 0.05)
        XCTAssertEqual(box.minY, 12.704 - 9, accuracy: 0.05)  // (over the top)
        XCTAssertEqual(box.maxY, 18.6, accuracy: 0.05)  // (its ends: open at the bottom)
        let big = GaugeGlyph().path(in: CGRect(x: 10, y: 20, width: 48, height: 48)).cgPath.boundingBoxOfPath
        XCTAssertEqual(big.minX, 10 + 6, accuracy: 0.1)
        XCTAssertEqual(big.maxY, 20 + 37.2, accuracy: 0.1)
    }

    // MARK: - The Mac's line (mockup a-2)

    func testTheMacsLineSaysHowThePhoneReachesIt() {
        func link(_ issue: EdenCodeProblem.Kind? = nil, loaded: Bool = true, relayed: Bool = false, asleep: Bool = false,
                  off: Bool = false) -> MacLink {
            MacLink.from(issue: issue, switchedOff: off, loaded: loaded, relayed: relayed, asleep: asleep)
        }
        XCTAssertEqual(link(), .direct)
        XCTAssertEqual(link(relayed: true), .relay)
        XCTAssertEqual(link(.unreachable, asleep: true), .asleep)
        XCTAssertEqual(link(.unreachable), .unreachable)  // (no word from it of sleep: Problem.swift's words stay)
        XCTAssertEqual(link(.offline, asleep: true), .offline)
        XCTAssertEqual(link(loaded: false), .connecting)
        XCTAssertEqual(link(off: true), .switchedOff)
        XCTAssertEqual(link(.other), .unreachable)
        XCTAssertEqual(MacLink.direct.line(mac: "MacBook Air"), "Connected to MacBook Air")
        XCTAssertEqual(MacLink.relay.line(mac: "MacBook Air"), "Connected to MacBook Air through the relay")
        XCTAssertEqual(MacLink.asleep.line(mac: "MacBook Air"), "Reconnecting… MacBook Air is asleep")
        XCTAssertTrue(MacLink.relay.calm)
        XCTAssertFalse(MacLink.asleep.calm)
        // While it sleeps, the iPhone's wake card says it: the banner over the list steps aside
        // (the iPad's sidebar, with no wake card, keeps it).
        XCTAssertFalse(MacLink.asleep.bannerShows(phone: true))
        XCTAssertTrue(MacLink.asleep.bannerShows(phone: false))
        XCTAssertTrue(MacLink.unreachable.bannerShows(phone: true))
        XCTAssertTrue(MacLink.offline.bannerShows(phone: true))
    }

    /// A paired Mac's quiet pushes, as the app delegate hands them to the store: its sleep
    /// turns the line to "asleep" once requests fail (and stays known when the app opens
    /// again), another Mac's sleep isn't this one's, and its wake ends it and tells the owner
    /// who asked ("Tell me when it's back").
    @MainActor
    func testAPairedMacsSleepAndWakePushesTurnTheLine() throws {
        let fp = String(repeating: "5e", count: 32), other = String(repeating: "7a", count: 32)
        let mac = Pairing(baseURL: try XCTUnwrap(URL(string: "https://127.0.0.1:9")), token: "t", macName: "MacBook Air",
                          pairedAt: Date(), fingerprint: fp)
        let unreachable = EdenCodeProblem(.unreachable, "Can’t reach your Mac", "", .retry)
        func forget() {
            for id in [fp, other] {
                MacSleepNotes.set(id, asleep: false)
                MacSleepNotes.tell(id, false)
            }
        }
        forget()
        MacSleepNotes.tell(fp, true)  // (the owner asked on the wake card before)
        let store = EdenCodeStore()
        store.select(mac)
        defer {
            store.select(nil)
            forget()
        }
        XCTAssertFalse(store.demo)
        XCTAssertTrue(store.tellWhenBack)
        store.issue = unreachable
        XCTAssertEqual(store.link, .unreachable)

        store.heard(sleepNotice: ["aps": ["content-available": 1], "eden_code": ["kind": "code_mac_sleep", "fp": other]])
        XCTAssertEqual(store.link, .unreachable, "another Mac's sleep turned this one's line")
        store.heard(sleepNotice: ["aps": ["content-available": 1], "eden_code": ["kind": "code_mac_sleep", "fp": fp.uppercased()]])
        XCTAssertEqual(store.link, .asleep)
        XCTAssertEqual(store.link.line(mac: mac.macLabel), "Reconnecting… MacBook Air is asleep")

        let again = EdenCodeStore()  // (the app opened afresh while the Mac sleeps)
        again.select(mac)
        XCTAssertEqual(again.link, .asleep, "a sleep heard before isn't kept for the Mac")
        again.select(nil)

        store.heard(sleepNotice: ["eden_code": ["kind": "code_mac_awake", "fp": fp]])
        XCTAssertEqual(store.link, .unreachable, "still asleep after the Mac said it woke")
        XCTAssertFalse(store.tellWhenBack, "the wake card still waits to tell")
        XCTAssertFalse(MacSleepNotes.wantsTold(fp), "the wake wasn't told (asked once, told once)")
        XCTAssertFalse(MacSleepNotes.asleep(fp))
    }

    func testAMacsSleepIsKeptPerMacUntilItWakesOrAnswers() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "UsageTests-\(UUID().uuidString)"))
        let mac = String(repeating: "ab", count: 32)
        XCTAssertFalse(MacSleepNotes.asleep(mac, defaults: defaults))
        MacSleepNotes.set(mac.uppercased(), asleep: true, defaults: defaults)  // (as any case writes it)
        XCTAssertTrue(MacSleepNotes.asleep(mac, defaults: defaults))
        XCTAssertFalse(MacSleepNotes.asleep(String(repeating: "cd", count: 32), defaults: defaults))
        MacSleepNotes.tell(mac, true, defaults: defaults)
        XCTAssertTrue(MacSleepNotes.wantsTold(mac, defaults: defaults))
        MacSleepNotes.set(mac, asleep: false, defaults: defaults)
        XCTAssertFalse(MacSleepNotes.asleep(mac, defaults: defaults))
        MacSleepNotes.tell(mac, false, defaults: defaults)
        XCTAssertFalse(MacSleepNotes.wantsTold(mac, defaults: defaults))
        XCTAssertFalse(MacSleepNotes.asleep(nil, defaults: defaults))
        // The Mac's quiet pushes (companion_push's sleep notes).
        let sleep: [AnyHashable: Any] = ["aps": ["content-available": 1], "eden_code": ["kind": "code_mac_sleep", "fp": mac]]
        XCTAssertEqual(MacSleepNotes.notice(sleep)?.asleep, true)
        XCTAssertEqual(MacSleepNotes.notice(sleep)?.fingerprint, mac)
        let awake: [AnyHashable: Any] = ["jarvis": ["kind": "code_mac_awake", "fp": mac]]  // (Eden Secretary's key: read too)
        XCTAssertEqual(MacSleepNotes.notice(awake)?.asleep, false)
        XCTAssertNil(MacSleepNotes.notice(["eden_code": ["kind": "code_done", "fp": mac]]))
        XCTAssertNil(MacSleepNotes.notice(["eden_code": ["kind": "code_mac_sleep"]]))
        // Heard with the app woken in the background (no screen, no store): kept, and the
        // wake told once when it was asked for.
        MacSleepNotes.tell(mac, true, defaults: defaults)
        MacSleepNotes.heardAlone((mac, true), macs: [], defaults: defaults)
        XCTAssertTrue(MacSleepNotes.asleep(mac, defaults: defaults))
        XCTAssertTrue(MacSleepNotes.wantsTold(mac, defaults: defaults))  // (told on the wake, not the sleep)
        MacSleepNotes.heardAlone((mac, false), macs: [], defaults: defaults)
        XCTAssertFalse(MacSleepNotes.asleep(mac, defaults: defaults))
        XCTAssertFalse(MacSleepNotes.wantsTold(mac, defaults: defaults))  // (asked once, told once)
    }

    func testTheWakeCardNamesWhatTheSleepHolds() {
        XCTAssertEqual(WakeWords.plain(["Fix share-sheet crash", "VoiceOver labels"]),
                       "Open its lid or press a key. Fix share-sheet crash and VoiceOver labels are paused until it wakes.")
        XCTAssertEqual(WakeWords.plain(["Fix share-sheet crash"]),
                       "Open its lid or press a key. Fix share-sheet crash is paused until it wakes.")
        XCTAssertEqual(WakeWords.plain(["A", "B", "C", "D"]), "Open its lid or press a key. A, B and 2 more are paused until it wakes.")
        XCTAssertEqual(WakeWords.plain([]), "Open its lid or press a key.")
        XCTAssertEqual(WakeWords.body(["A", "B"]).filter(\.name).map(\.text), ["A", "B"])
    }

    // MARK: - The store

    @MainActor
    func testTheDemoSaysItsConnectionAndWhatASleepingMacPauses() {
        let store = EdenCodeStore()
        store.startDemo()
        // (The demo's sample Mac answers through the relay, as the home's mockup 01-home-a has it;
        // -EDENCODEMacLink direct shows the same network.)
        XCTAssertEqual(store.link, .relay)
        XCTAssertEqual(store.pausedByAsleep, [])
        store.demoLink = .direct
        XCTAssertEqual(store.link, .direct)
        store.demoLink = .asleep
        XCTAssertEqual(store.pausedByAsleep.map(\.title), ["Fix share-sheet crash", "VoiceOver labels"])
        store.askToBeToldWhenBack()
        XCTAssertTrue(store.tellWhenBack)
        store.open(url: URL(string: "edencode://usage")!)
        XCTAssertEqual(store.panel, .usage)
        XCTAssertEqual(store.usage?.byModel.map(\.name), ["Opus 5.5", "Sonnet 5.5", "GPT-6.1 Sol", "Haiku 5"])
        XCTAssertEqual(store.usage?.sessions.map(\.cost).reduce(0, +) ?? 0, 4.51, accuracy: 0.001)
        store.endDemo()
    }
}
