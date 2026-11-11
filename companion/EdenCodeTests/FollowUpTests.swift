import XCTest
@testable import EdenCode

/// A message sent while the session works waits on the Mac (it shows in the transcript only
/// once the session takes it up): the iPhone says where it went, steered into the running
/// step or queued, for a few seconds (it used to vanish from the input bar without a word).
@MainActor
final class FollowUpTests: XCTestCase {
    func testAMessageSentWhileItWorksSaysWhereItWent() async {
        let model = SessionModel(id: 5, backend: Recorder())
        var view = PhoneView(id: 5)
        view.status = .working
        model.apply(view)
        _ = await model.send("use the other API", steer: true)
        XCTAssertEqual(model.said, SessionModel.sentNote(steered: true))
        _ = await model.send("then the docs", steer: false)
        XCTAssertEqual(model.said, SessionModel.sentNote(steered: false))
        // At rest, a message starts the session at once: nothing to say.
        view.status = .done
        model.apply(view)
        model.said = nil
        _ = await model.send("again", steer: false)
        XCTAssertNil(model.said)
    }

    func testANoteGoesAfterAWhileUnlessANewerOneCame() async throws {
        let model = SessionModel(id: 5, backend: Recorder())
        model.note("first", for: 0.05)
        model.note("second", for: 0.4)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(model.said, "second", "the first note's time doesn't take the second away")
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertNil(model.said)
    }
}
