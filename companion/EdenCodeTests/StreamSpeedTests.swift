import SwiftUI
import UIKit
import XCTest
@testable import EdenCode

/// What a streamed reply costs the main thread (build 11's known issue: about 9–11 ms an update
/// on a long reply, laying out one long Text and reading all its Markdown again). While Eden
/// writes, a Mac on the same Wi-Fi answers the long poll as fast as the words come, each answer
/// with the whole reply so far. The real session screen, in a window of its own, on the demo's
/// long session; every answer goes through SessionModel.apply as the long poll's do.
@MainActor
final class StreamSpeedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        BodyCount.on = false
        // (The view goes with its window: a hidden window keeps its views, their tasks and their
        // stores' polls, which then drew during the next test and were counted there.)
        window?.rootViewController = nil
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    /// 240 answers 8 ms apart (faster than a screen draws), the reply growing to 720 words with
    /// bold, code and a new paragraph every 90 words. Measured: the main thread's own time over
    /// the whole stream (every layout and redraw it set off), less what the screen costs at rest
    /// for as long, per answer; and how many times the reply was drawn.
    func testAFastStreamCostsTheMainThreadLittle() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.open(session: 99)  // the demo's long session (DEBUG only)
        try await show(SessionScreen(id: 99).environment(store))
        let model = try XCTUnwrap(store.sessionModel(99))
        let words = (1...720).map { $0 % 9 == 0 ? "**word\($0)**" : $0 % 13 == 0 ? "`code\($0)`" : "word\($0)" }
        func reply(_ count: Int) -> String {
            stride(from: 0, to: count, by: 90).map { words[$0..<min(count, $0 + 90)].joined(separator: " ") }.joined(separator: "\n\n")
        }
        var view = PhoneView(id: 99)
        view.status = .working
        view.title = "A long session"
        view.doing = "Writing"
        view.v = "live-0"
        model.apply(view)  // (it works now: the screen says so once, before the words come)
        try await Task.sleep(for: .milliseconds(500))

        // At rest first, for as long as the stream will take: what the screen costs anyway.
        let restWall = 2.4
        let rest = Self.mainThreadNow()
        try await Task.sleep(for: .seconds(restWall))
        let restCPU = Self.mainThreadNow() - rest

        BodyCount.reset()
        BodyCount.on = true
        let answers = 240
        let startWall = CACurrentMediaTime()
        let start = Self.mainThreadNow()
        for answer in 1...answers {
            view.live = reply(answer * 3)
            view.v = "live-\(answer)"
            model.apply(view)
            try await Task.sleep(for: .milliseconds(8))
        }
        try await Task.sleep(for: .milliseconds(300))  // the last words drawn
        let used = Self.mainThreadNow() - start
        let wall = CACurrentMediaTime() - startWall
        BodyCount.on = false
        let draws = BodyCount.count("LiveReply")
        let streamCost = max(0, used - restCPU * wall / restWall)
        let perAnswer = streamCost / Double(answers)
        let line = String(format: "EDENSPEED fast-stream answers=%d wall=%.2fs main=%.1fms rest=%.1fms/%.1fs per-answer=%.3fms reply-draws=%d per-draw=%.2fms bodies: %@",
                          answers, wall, used, restCPU, restWall, perAnswer, draws, streamCost / Double(max(draws, 1)),
                          BodyCount.counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
        print(line)
        let attachment = XCTAttachment(string: line)
        attachment.name = "EDENSPEED fast-stream"
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertTrue(model.live.hasPrefix("word1 word2"), "the reply isn't on screen")
        XCTAssertEqual(BodyCount.count("SessionScreen"), 0, "the session screen redrew for streamed words")
        // Drawn at most about 20 times a second, whatever the Mac's pace (it was once an answer).
        XCTAssertLessThanOrEqual(draws, Int(wall * 22) + 2, "the reply was drawn for every answer")
        // Build 11 on this simulator: 27-88 ms of the main thread an answer (every answer drawn,
        // all its Markdown read again, one long Text laid out, the glass's rims drawn again).
        XCTAssertLessThan(perAnswer, 8.0, "a streamed answer costs the main thread too much: \(line)")
    }

    // MARK: - Helpers

    /// The main thread's own CPU time so far, in milliseconds.
    static func mainThreadNow() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000
    }

    /// The view in a window of its own over the app's, settled.
    private func show(_ view: some View) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        self.window = window
        try await Task.sleep(for: .milliseconds(1500))  // the first answer, the transcript laid out
    }
}
