import SwiftUI
import UIKit
import XCTest
@testable import EdenCode

/// What the iPhone's Changes costs (2026-11-11 redesign; smoothness is the point): the real
/// screens in a window of their own on the demo's data with a 4,000-line file of 40 changes
/// (-EDENCODEBigDiff), every body counted (BodyCount). Opening that file makes only the rows
/// near the screen; a Keep draws again only the rows it changed; typing a commit message
/// redraws the field, not the sheet. Each test prints an "EDENSPEED" line.
@MainActor
final class ChangesSpeedTests: XCTestCase {
    private var window: UIWindow?

    override func setUp() async throws {
        try await super.setUp()
        UserDefaults.standard.set(true, forKey: "EDENCODEBigDiff")
        DemoBackend.shared.reset()
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: "EDENCODEBigDiff")
        BodyCount.on = false
        window?.resignKey()
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    private func model() async -> (EdenCodeStore, ChangesModel) {
        let store = EdenCodeStore()
        store.startDemo()
        let model = ChangesModel(id: 5)
        model.attach(store)
        await model.load()
        return (store, model)
    }

    private func show(_ view: some View) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        self.window = window
        try await Task.sleep(for: .milliseconds(1200))
    }

    private func report(_ line: String) {
        print("EDENSPEED " + line)
        let attachment = XCTAttachment(string: line)
        attachment.name = "EDENSPEED"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testABigFileMakesOnlyTheRowsNearTheScreen() async throws {
        let (store, model) = await model()
        let big = try XCTUnwrap(model.files.first { $0.path == "web/chat/generated.js" })
        let rows = DiffRows.rows(big)
        XCTAssertGreaterThan(rows.count, 4_000)
        BodyCount.reset()
        BodyCount.on = true
        let start = CACurrentMediaTime()
        try await show(NavigationStack { FileDiffScreen(model: model, start: big.path) }.environment(store))
        let made = BodyCount.count("DiffRowView")
        report(String(format: "open-big rows=%d made=%d pages=%d in %.0f ms (with the 1.2 s settle)",
                      rows.count, made, BodyCount.count("FilePage"), (CACurrentMediaTime() - start) * 1000))
        XCTAssertGreaterThan(made, 0, "the file's rows show")
        XCTAssertLessThan(made, 400, "only the rows near the screen are made, never the file's 4,000")
    }

    func testAKeepDrawsAgainOnlyTheRowsItChanged() async throws {
        let (store, model) = await model()
        let path = "web/chat/share.js"
        try await show(NavigationStack { FileDiffScreen(model: model, start: path) }.environment(store))
        BodyCount.reset()
        BodyCount.on = true
        let start = CACurrentMediaTime()
        await model.keep("h1", kept: false)
        window?.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        let rows = BodyCount.count("DiffRowView")
        report(String(format: "keep rows=%d pages=%d in %.1f ms", rows, BodyCount.count("FilePage"), (CACurrentMediaTime() - start) * 1000))
        XCTAssertTrue(model.files[0].hunks[0].kept)
        // Its Keep and Undo became "Kept", and the next change took the hint: a few rows, not
        // the file's lines; the other files' pages aren't drawn again at all.
        XCTAssertLessThanOrEqual(rows, 6, "a Keep drew \(rows) rows again")
        XCTAssertLessThanOrEqual(BodyCount.count("FilePage"), 1, "pages other than share.js's were drawn again")
    }

    func testTypingACommitMessageRedrawsOnlyTheField() async throws {
        let (store, model) = await model()
        try await show(CommitSheet(model: model).environment(store))
        let scene = try XCTUnwrap(window)
        let field = try XCTUnwrap(ComposerSpeedTests.field(in: scene), "no field")
        XCTAssertTrue(field.becomeFirstResponder())
        try await Task.sleep(for: .milliseconds(900))
        guard let input = field as? UIKeyInput else { throw XCTSkip("not a text input") }
        BodyCount.reset()
        BodyCount.on = true
        for character in ComposerSpeedTests.forty {
            input.insertText(String(character))
            window?.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
        try await Task.sleep(for: .milliseconds(300))
        BodyCount.on = false
        report("commit-typing sheet=\(BodyCount.count("CommitSheet")) field=\(BodyCount.count("CommitMessageField"))")
        XCTAssertEqual(ComposerSpeedTests.text(of: field), ComposerSpeedTests.forty)
        // Once: the first letter turns Commit on.
        XCTAssertLessThanOrEqual(BodyCount.count("CommitSheet"), 2, "the sheet redrew for keys")
    }
}
