import XCTest
@testable import EdenCode

/// The session's background jobs above the input bar (as the Mac window's line, 2026-11-11):
/// what the Mac sends, Stop on one job, and the list left open per session.
@MainActor
final class BackgroundJobsTests: XCTestCase {
    override func tearDown() {
        SessionModel.stopPatience = 12
        UserDefaults.standard.removeObject(forKey: BackgroundJobsMemory.key)
        super.tearDown()
    }

    func testTheViewCarriesTheJobsAsTheMacSendsThem() throws {
        let view = try LiveBackend.decode(PhoneView.self, Data("""
        {"id": 5, "status": "working", "background": [
          {"id": "b1", "name": "npm test -- --watch", "kind": "local_bash", "status": "running", "last": "Bash"},
          {"id": 7, "description": "Review the share flow", "kind": "local_agent"},
          {"id": "b3", "kind": "local_bash"},
          {"id": "", "name": "no id"},
          {"name": "no id either"},
          "junk"
        ]}
        """.utf8))
        XCTAssertEqual(view.background.map(\.id), ["b1", "7", "b3"])
        XCTAssertEqual(view.background.map(\.name), ["npm test -- --watch", "Review the share flow", "local_bash"])
        XCTAssertEqual(view.background[0].last, "Bash")
        // An older Mac sends none.
        XCTAssertEqual(try LiveBackend.decode(PhoneView.self, Data(#"{"id": 5}"#.utf8)).background, [])
    }

    func testStopAsksTheMacForThatJobAndSaysStoppingUntilItEnds() async throws {
        SessionModel.stopPatience = 0.05
        let demo = DemoBackend()
        let model = SessionModel(id: 5, backend: demo)
        model.apply(try await demo.session(id: 5, after: 0, seen: 0, v: "", wait: 0))
        XCTAssertEqual(model.view.background.map(\.id), ["b1", "b2", "b3", "b4"])

        let first = model.view.background[0]
        let stopping = Task { await model.stopBackground(first) }
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(model.stoppingJobs, ["b1"], "its row says Stopping… at once")
        await stopping.value
        // The Mac took it (bg_stop): its list no longer has the job.
        model.apply(try await demo.session(id: 5, after: 0, seen: 0, v: "", wait: 0))
        XCTAssertEqual(model.view.background.map(\.id), ["b2", "b3", "b4"])
        XCTAssertTrue(model.stoppingJobs.isEmpty)
    }

    func testAJobThatEndsIsNoLongerStopping() async throws {
        SessionModel.stopPatience = 30  // (the Mac's list drops it first)
        let demo = DemoBackend()
        let model = SessionModel(id: 5, backend: demo)
        model.apply(try await demo.session(id: 5, after: 0, seen: 0, v: "", wait: 0))
        let job = model.view.background[1]
        let stopping = Task { await model.stopBackground(job) }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(model.stoppingJobs, [job.id])
        model.apply(try await demo.session(id: 5, after: 0, seen: 0, v: "", wait: 0))
        XCTAssertTrue(model.stoppingJobs.isEmpty, "gone from the Mac's list: no longer stopping")
        stopping.cancel()
    }

    func testOpenedOrFoldedIsKeptPerMacAndSessionNewestFifty() {
        let defaults = UserDefaults(suiteName: "BackgroundJobsTests")!
        defaults.removePersistentDomain(forName: "BackgroundJobsTests")
        let five = BackgroundJobsMemory.name(mac: "studio", session: 5)
        let six = BackgroundJobsMemory.name(mac: "studio", session: 6)
        XCTAssertFalse(BackgroundJobsMemory.isOpen(five, in: defaults))
        BackgroundJobsMemory.remember(five, open: true, in: defaults)
        BackgroundJobsMemory.remember(six, open: true, in: defaults)
        XCTAssertTrue(BackgroundJobsMemory.isOpen(five, in: defaults))
        // Another Mac's (or the demo's) session 5 is its own.
        XCTAssertFalse(BackgroundJobsMemory.isOpen(BackgroundJobsMemory.name(mac: "air", session: 5), in: defaults))
        BackgroundJobsMemory.remember(five, open: false, in: defaults)
        XCTAssertFalse(BackgroundJobsMemory.isOpen(five, in: defaults))
        XCTAssertTrue(BackgroundJobsMemory.isOpen(six, in: defaults))
        // Last opened last: 60 more push out the oldest, never one just opened again.
        for id in 100..<160 { BackgroundJobsMemory.remember(BackgroundJobsMemory.name(mac: "studio", session: id), open: true, in: defaults) }
        BackgroundJobsMemory.remember(BackgroundJobsMemory.name(mac: "studio", session: 100), open: true, in: defaults)
        XCTAssertFalse(BackgroundJobsMemory.isOpen(six, in: defaults))
        XCTAssertTrue(BackgroundJobsMemory.isOpen(BackgroundJobsMemory.name(mac: "studio", session: 100), in: defaults))
        XCTAssertEqual(defaults.stringArray(forKey: BackgroundJobsMemory.key)?.count, BackgroundJobsMemory.keep)
        defaults.removePersistentDomain(forName: "BackgroundJobsTests")
    }

    func testTheLineWordsAndFolding() {
        XCTAssertEqual(BackgroundJobsBar.countText(14), "14 running in the background")
        XCTAssertEqual(BackgroundJobsBar.few, 2)
        // At the largest text sizes one sits on the line: two side by side cut their names and
        // Stop to "xco…" and "St…" (build 14's AX3 screenshots); two fold.
        XCTAssertEqual(BackgroundJobsBar.few(largest: false), 2)
        XCTAssertEqual(BackgroundJobsBar.few(largest: true), 1)
    }
}
