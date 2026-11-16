import SwiftUI
import UIKit
import XCTest
@testable import EdenCode

/// A streaming reply, smooth (2026-11-11; build 11's known issue: 9–11 ms of main thread for each
/// streamed answer on a long reply): the bubble is drawn at most every liveEvery, however fast
/// the Mac answers, and its Markdown is read a paragraph at a time, in paragraphs that sit where
/// a single Text puts them. What it costs: StreamSpeedTests and ComposerSpeedTests.
@MainActor
final class LiveReplyTests: XCTestCase {
    // MARK: - The streamed words

    /// However fast the answers come, the bubble is drawn at most every liveEvery: the newest
    /// words once it's up. Words gone (the reply's entry came) go at once.
    func testStreamedWordsAreDrawnAtMostEveryLiveEvery() async throws {
        final class Count: @unchecked Sendable { var draws = 0 }
        let model = SessionModel(id: 5, backend: Recorder())
        var view = PhoneView(id: 5)
        view.status = .working
        let count = Count()
        func watch() {
            withObservationTracking { _ = model.live } onChange: { Task { @MainActor in count.draws += 1; watch() } }
        }
        watch()
        for n in 1...10 {
            view.live = (1...n).map { "word\($0)" }.joined(separator: " ")
            view.v = "v\(n)"
            model.apply(view)
        }
        XCTAssertEqual(model.live, "word1", "the first words at once, the rest wait")
        // (Polled up to a deadline: on a loaded runner the second drawing can come late.)
        let end = Date().addingTimeInterval(3)
        while (model.live != view.live || count.draws < 2) && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.live, view.live, "the newest words once liveEvery is up")
        try await Task.sleep(for: .milliseconds(100))  // (a third drawing, if there were one, by now)
        XCTAssertEqual(count.draws, 2, "ten answers, drawn twice")
        view.live = ""
        view.v = "done"
        model.apply(view)
        XCTAssertEqual(model.live, "", "the reply's entry took its place: at once")
    }

    /// The iPhone's chat draws its streaming reply's rims by Core Animation (GlassRims). Drawn by
    /// SwiftUI, a reply that grows with every drawing had them drawn again each time, at a cost
    /// that grows with it: 11 ms a drawing at a few lines, 66 at a screen and a half, most of
    /// what a drawing cost (StreamProfileTests, 2026-11-11). The iPad's, as it was.
    func testOnlyTheIPhonesStreamingReplyDrawsItsRimsByCoreAnimation() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        defer { BodyCount.on = false }
        for (width, stream) in [(UserInterfaceSizeClass.regular, false), (.compact, true)] {
            let store = EdenCodeStore()
            store.startDemo()
            store.open(session: 11)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: SessionScreen(id: 11).environment(store)
                .environment(\.horizontalSizeClass, width))
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(1200))
            let model = try XCTUnwrap(store.sessionModel(11))
            var view = PhoneView(id: 11)
            view.status = .working
            view.live = "Back after the **restart**: it picks up"
            view.v = "live-1"
            BodyCount.reset()
            BodyCount.on = true
            model.apply(view)
            model.showLive()
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            BodyCount.on = false
            XCTAssertGreaterThan(BodyCount.count("LiveReply"), 0, "\(width): no reply streaming")
            XCTAssertEqual(BodyCount.count("GlassRims") > 0, stream, "\(width): the rims by Core Animation")
            window.isHidden = true
        }
    }

    /// GlassRims draw GGlass's rims as SwiftUI does: the streaming bubble looks the same with
    /// either, light and dark (so the reply doesn't change when its finished entry takes its place).
    func testTheRimsByCoreAnimationLookAsSwiftUIsDo() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let text = "All four are done: the **Windows** installer check passes.\n\nThe pairing sheet scans the `QR` code."
        func picture(layerRims: Bool, dark: Bool) async throws -> [UInt8] {
            let window = UIWindow(windowScene: scene)
            window.overrideUserInterfaceStyle = dark ? .dark : .light
            window.rootViewController = UIHostingController(rootView:
                LiveBubble(blocks: LiveMarkdown().blocks(for: text), layerRims: layerRims)
                    .frame(width: 346.6)
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(red: 0.62, green: 0.70, blue: 0.86)))
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            try await Task.sleep(for: .milliseconds(700))
            let size = CGSize(width: 402, height: 300)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 3
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let cg = try XCTUnwrap(image.cgImage)
            var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            let context = try XCTUnwrap(CGContext(data: &bytes, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                                  bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            return bytes
        }
        for dark in [false, true] {
            let swiftUI = try await picture(layerRims: false, dark: dark)
            let layers = try await picture(layerRims: true, dark: dark)
            XCTAssertEqual(swiftUI.count, layers.count)
            var most = 0, off = 0
            for pixel in stride(from: 0, to: min(swiftUI.count, layers.count), by: 4) {
                let diff = (0..<3).map { abs(Int(swiftUI[pixel + $0]) - Int(layers[pixel + $0])) }.max() ?? 0
                most = max(most, diff)
                if diff > 16 { off += 1 }
            }
            let share = Double(off) / Double(swiftUI.count / 4)
            let line = String(format: "EDENRIMS %@ most=%d/255 off(>16)=%d (%.3f%%)", dark ? "dark" : "light", most, off, share * 100)
            print(line)
            add(XCTAttachment(string: line))
            XCTAssertLessThanOrEqual(most, 48, line)
            XCTAssertLessThan(share, 0.01, line)
        }
    }

    // MARK: - The streaming reply's Markdown

    func testTheStreamingReplyIsCutIntoParagraphsOutsideCodeBlocks() {
        XCTAssertEqual(LiveMarkdown.paragraphs("One.\n\nTwo **bold**.\n\nThr").map(String.init), ["One.", "Two **bold**.", "Thr"])
        XCTAssertEqual(LiveMarkdown.paragraphs("A\n\n\nB").map(String.init), ["A", "\nB"])
        XCTAssertEqual(LiveMarkdown.paragraphs("Run:\n```\nnpm test\n\nnpm run lint\n```\n\nDone").map(String.init),
                       ["Run:\n```\nnpm test\n\nnpm run lint\n```", "Done"])
        XCTAssertEqual(LiveMarkdown.paragraphs("").map(String.init), [""])
    }

    /// The paragraphs done are read once; only the one being written is read again.
    func testOnlyTheParagraphBeingWrittenIsReadAgain() {
        let markdown = LiveMarkdown()
        let first = markdown.blocks(for: "One **two**.\n\nThree")
        XCTAssertEqual(first.map(\.id), [0, 1])
        XCTAssertEqual(String(first[0].text.characters), "One two.")
        let reads = markdown.reads
        let next = markdown.blocks(for: "One **two**.\n\nThree four")
        XCTAssertEqual(markdown.reads, reads + 1, "only the last paragraph was read again")
        XCTAssertEqual(next[0], first[0])
        XCTAssertEqual(String(next[1].text.characters), "Three four")
    }

    /// The streaming bubble's paragraphs sit exactly where a single Text puts them, so the
    /// reply doesn't move when its finished entry takes the bubble's place.
    func testTheStreamingBubbleIsAsTallAsTheReplyItBecomes() throws {
        let text = "All four are done: the **Windows** installer check passes.\n\nThe pairing sheet scans the `QR` code, two flaky tests wait for the server.\n\nAnd receipts load the last five turns."
        func height(_ view: some View) -> CGFloat {
            let host = UIHostingController(rootView: view.frame(width: 346.6))
            return host.sizeThatFits(in: CGSize(width: 346.6, height: 5000)).height
        }
        let live = height(LiveBubble(blocks: LiveMarkdown().blocks(for: text)))
        let whole = height(ReplyBubble(text: text, typing: true))
        XCTAssertEqual(live, whole, accuracy: 1.0)
    }
}
