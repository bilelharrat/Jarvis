import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import EdenCode

/// Videos and big documents: uploaded in pieces in order (POST /api/code/upload), resumed from
/// the Mac's offset on a 409, started again on a 404, retried with backoff when a piece fails
/// on the way; the Mac path goes into code/send's and code/new's `files`. The Mac is the test
/// Recorder (a fake CodeBackend, as the other tests use), so nothing touches the network.
@MainActor
final class BigFilesTests: XCTestCase {
    private var made: [URL] = []

    override func tearDown() async throws {
        for url in made { BigFiles.delete(url) }
        made = []
    }

    /// A file of `bytes` bytes in the app's temporary copies, as a pick leaves it.
    private func file(_ name: String, bytes: Int) throws -> URL {
        let source = FileManager.default.temporaryDirectory.appending(path: "bigfiles-test-\(UUID().uuidString)")
        try Data((0..<bytes).map { UInt8($0 % 251) }).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let copy = try AttachmentCopy.copy(source, name: name)
        made.append(copy)
        return copy
    }

    /// Pieces of 10 bytes, no waiting between tries; the pauses asked for are kept.
    private func uploader(_ mac: Recorder, pauses: Pauses = Pauses()) -> ChunkedUpload {
        ChunkedUpload(backend: mac, pieceBytes: 10, pause: { await pauses.add($0) })
    }

    actor Pauses {
        var asked: [Duration] = []
        func add(_ d: Duration) { asked.append(d) }
    }

    actor Progress {
        var heard: [Int] = []
        func add(_ n: Int) { heard.append(n) }
    }

    func testPiecesAre4MiBEach() {
        XCTAssertEqual(ChunkedUpload.pieceBytes, 4_194_304)
        XCTAssertEqual(ChunkedUpload.mostBytes, 4_294_967_296)
        XCTAssertEqual(ChunkedUpload(backend: Recorder()).pieceBytes, 4_194_304)
    }

    /// The first piece at 0 without an id, the rest in order with the id its answer named;
    /// the last one's answer is the Mac path.
    func testPiecesGoInOrderWithTheirOffsets() async throws {
        let mac = Recorder()
        let local = try file("clip.mov", bytes: 25)
        let progress = Progress()
        let done = try await uploader(mac).run(file: local, name: "clip.mov") { await progress.add($0) }
        let pieces = await mac.pieces
        XCTAssertEqual(pieces, ["clip.mov 0 10 -", "clip.mov 10 10 u1", "clip.mov 20 5 u1"])
        XCTAssertEqual(done, ChunkedUpload.Uploaded(path: "/Users/me/Documents/Eden Code/From iPhone/clip.mov", name: "clip.mov"))
        let heard = await progress.heard
        XCTAssertEqual(heard, [10, 20, 25])
    }

    /// A piece whose answer was lost is tried again (after 1 s); the Mac's 409 says it has it
    /// already, and the upload goes on from there, not from the start.
    func testResumesFromTheMacsOffsetOn409() async throws {
        let mac = Recorder()
        await mac.script([
            .success(.took(upload: "abc", have: 10)),
            .failure(.timedOut),
            .success(.offset(upload: "abc", have: 20)),
            .success(.done(path: "/mac/clip.mov", name: "clip.mov")),
        ])
        let pauses = Pauses()
        let local = try file("clip.mov", bytes: 25)
        let done = try await uploader(mac, pauses: pauses).run(file: local, name: "clip.mov")
        let pieces = await mac.pieces
        XCTAssertEqual(pieces, ["clip.mov 0 10 -", "clip.mov 10 10 abc", "clip.mov 10 10 abc", "clip.mov 20 5 abc"])
        XCTAssertEqual(done.path, "/mac/clip.mov")
        let asked = await pauses.asked
        XCTAssertEqual(asked, [.seconds(1)])
    }

    /// A 409 behind where the phone is (the Mac lost a piece) goes back to the Mac's offset.
    func testA409BehindGoesBackToTheMacsOffset() async throws {
        let mac = Recorder()
        await mac.script([
            .success(.took(upload: "abc", have: 10)),
            .success(.took(upload: "abc", have: 20)),
            .success(.offset(upload: "abc", have: 10)),
            .success(.took(upload: "abc", have: 20)),
            .success(.done(path: "/mac/notes.pdf", name: "notes.pdf")),
        ])
        let local = try file("notes.pdf", bytes: 25)
        _ = try await uploader(mac).run(file: local, name: "notes.pdf")
        let offsets = await mac.pieces.map { $0.split(separator: " ")[1] }
        XCTAssertEqual(offsets, ["0", "10", "20", "10", "20"])
    }

    /// 404: the upload is gone (an hour idle, the Mac restarted): from 0 again, as a new one.
    func testStartsAgainFromZeroOn404() async throws {
        let mac = Recorder()
        await mac.script([
            .success(.took(upload: "old", have: 10)),
            .failure(.gone("no such upload: start again")),
        ])
        let progress = Progress()
        let local = try file("talk.mp4", bytes: 25)
        let done = try await uploader(mac).run(file: local, name: "talk.mp4") { await progress.add($0) }
        let pieces = await mac.pieces
        XCTAssertEqual(pieces, ["talk.mp4 0 10 -", "talk.mp4 10 10 old", "talk.mp4 0 10 -", "talk.mp4 10 10 u1", "talk.mp4 20 5 u1"])
        XCTAssertEqual(done.name, "talk.mp4")
        let heard = await progress.heard
        XCTAssertEqual(heard, [10, 0, 10, 20, 25])
    }

    /// The Mac keeps dropping it: it stops after the restarts, saying so.
    func testGivesUpAfterTheRestarts() async throws {
        let mac = Recorder()
        let gone = Result<UploadReply, JarvisError>.failure(.gone("no such upload: start again"))
        let took = Result<UploadReply, JarvisError>.success(.took(upload: "x", have: 10))
        await mac.script([took, gone, took, gone, took, gone])
        let local = try file("a.mov", bytes: 25)
        do {
            _ = try await uploader(mac).run(file: local, name: "a.mov")
            XCTFail("it should have stopped")
        } catch let error as JarvisError {
            XCTAssertEqual(error, .gone("no such upload: start again"))
        }
        let count = await mac.pieces.count
        XCTAssertEqual(count, 6)
    }

    /// A piece that fails on the way is tried again after 1, 2, 4, 8 s, then the upload fails.
    func testRetriesAPieceWithBackoffThenFails() async throws {
        let mac = Recorder()
        await mac.script(Array(repeating: .failure(.connectionLost), count: 10))
        let pauses = Pauses()
        let local = try file("a.mov", bytes: 25)
        do {
            _ = try await uploader(mac, pauses: pauses).run(file: local, name: "a.mov")
            XCTFail("it should have failed")
        } catch let error as JarvisError {
            XCTAssertEqual(error, .connectionLost)
        }
        let asked = await pauses.asked
        XCTAssertEqual(asked, [.seconds(1), .seconds(2), .seconds(4), .seconds(8)])
        let count = await mac.pieces.count
        XCTAssertEqual(count, 5)
    }

    /// A Mac without the upload route (404 without a reason), a refusal, an empty file.
    func testOlderMacsRefusalsAndEmptyFilesSaySo() async throws {
        let mac = Recorder()
        await mac.script([.failure(.unsupported)])
        let local = try file("a.mov", bytes: 25)
        do {
            _ = try await uploader(mac).run(file: local, name: "a.mov")
            XCTFail()
        } catch {
            XCTAssertEqual(error as? UploadProblem, .olderMac)
        }
        await mac.script([.failure(.rejected("size: up to 4 GB"))])
        do {
            _ = try await uploader(mac).run(file: local, name: "a.mov")
            XCTFail()
        } catch {
            XCTAssertEqual(error as? JarvisError, .rejected("size: up to 4 GB"))
        }
        let empty = try file("empty.txt", bytes: 0)
        do {
            _ = try await uploader(mac).run(file: empty, name: "empty.txt")
            XCTFail()
        } catch {
            XCTAssertEqual(error as? UploadProblem, .empty)
        }
    }

    /// The Mac's answers as companion_api.code_upload writes them.
    func testRepliesDecodeAsTheMacWritesThem() throws {
        func reply(_ json: String) throws -> UploadReply {
            try UploadReply(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
        }
        XCTAssertEqual(try reply(#"{"ok": true, "upload": "k1", "have": 4194304}"#), .took(upload: "k1", have: 4_194_304))
        XCTAssertEqual(try reply(#"{"error": "offset", "upload": "k1", "have": 8388608}"#), .offset(upload: "k1", have: 8_388_608))
        XCTAssertEqual(try reply(#"{"ok": true, "upload": "k1", "done": true, "path": "/Users/me/Documents/Eden Code/From iPhone/clip 2.mov", "name": "clip 2.mov"}"#),
                       .done(path: "/Users/me/Documents/Eden Code/From iPhone/clip 2.mov", name: "clip 2.mov"))
        XCTAssertThrowsError(try reply(#"{"ok": true}"#))
        // code/send's and code/new's files.
        XCTAssertEqual(try String(decoding: JarvisAPI.filesField(["/a/b.mov"]).encoded(), as: UTF8.self), #"[{"path":"/a/b.mov"}]"#)
    }

    /// A picked file uploads at once, one at a time; send waits for it and passes the Mac path
    /// in `files`. Its copy here is deleted once it's on the Mac, and the chip goes once sent.
    func testTheUploadedPathGoesIntoSend() async throws {
        let mac = Recorder()
        let files = BigFiles()
        files.uploader = { ChunkedUpload(backend: $0, pieceBytes: 10, pause: { _ in }) }
        let video = try file("clip.mov", bytes: 25)
        let deck = try file("deck.key", bytes: 12)
        files.add(local: video, backend: mac)
        files.add(local: deck, backend: mac)
        XCTAssertEqual(files.items.map(\.name), ["clip.mov", "deck.key"])
        XCTAssertTrue(files.items[0].isVideo)
        let chosen = files.claim()
        XCTAssertEqual(files.claim().count, 0, "a second send takes none of them")
        let paths = try await files.paths(of: chosen)
        XCTAssertEqual(paths, ["/Users/me/Documents/Eden Code/From iPhone/clip.mov", "/Users/me/Documents/Eden Code/From iPhone/deck.key"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: video.path), "the copy stays after the upload")
        // One upload at a time, in the order picked.
        let pieces = await mac.pieces
        XCTAssertEqual(pieces, ["clip.mov 0 10 -", "clip.mov 10 10 u1", "clip.mov 20 5 u1", "deck.key 0 10 -", "deck.key 10 2 u2"])

        let model = SessionModel(id: 3, backend: mac)
        let sent = await model.send("What happens at 2:10?", steer: true, files: paths)
        XCTAssertTrue(sent)
        let calls = await mac.calls
        XCTAssertEqual(calls.last, "files 3 What happens at 2:10? /Users/me/Documents/Eden Code/From iPhone/clip.mov,/Users/me/Documents/Eden Code/From iPhone/deck.key")
        files.sent(chosen)
        XCTAssertTrue(files.items.isEmpty)

        // A message of files alone goes too.
        let alone = await model.send("", steer: false, files: ["/mac/a.pdf"])
        XCTAssertTrue(alone)
        let last = await mac.calls.last
        XCTAssertEqual(last, "files 3  /mac/a.pdf")
    }

    /// A new session takes the paths with its first message (code/new's files).
    func testANewSessionTakesThePaths() async throws {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        let mac = Recorder()
        store.use(testBackend: mac)
        store.newTask.project = "askeden"
        let id = await store.newTask.start("", pictures: [], files: ["/mac/spec.pdf"], store: store)
        XCTAssertEqual(id, 1)
        let calls = await mac.calls
        XCTAssertTrue(calls.contains("new askeden  /mac/spec.pdf"), "\(calls)")
        XCTAssertEqual(NewTask.prompt("", pictures: true, files: false), "Look at these pictures.")
        XCTAssertEqual(NewTask.prompt("", pictures: true, files: true), "")
        XCTAssertEqual(NewTask.prompt("Sum it up", pictures: false, files: true), "Sum it up")
    }

    /// A failed upload stops the send with its reason; removing it lets the rest go; removing
    /// one that uploads stops it and deletes its copy.
    func testAFailedUploadSaysWhyAndCanBeRemoved() async throws {
        let mac = Recorder()
        await mac.script([.failure(.rejected("size: up to 4 GB"))])
        let files = BigFiles()
        files.uploader = { ChunkedUpload(backend: $0, pieceBytes: 10, pause: { _ in }) }
        let bad = files.add(local: try file("big.mov", bytes: 25), backend: mac)
        let good = files.add(local: try file("ok.pdf", bytes: 5), backend: mac)
        let chosen = files.claim()
        do {
            _ = try await files.paths(of: chosen)
            XCTFail("it should have said the upload failed")
        } catch let error as BigFiles.SendProblem {
            XCTAssertTrue(error.localizedDescription.hasPrefix("“big.mov” didn’t upload:"), error.localizedDescription)
        }
        XCTAssertNotNil(bad.failure)
        XCTAssertNotNil(files.failureLine)
        XCTAssertTrue(bad.spoken.hasPrefix("Video big.mov didn’t upload."))
        let local = try XCTUnwrap(bad.local)
        files.remove(bad)
        XCTAssertFalse(FileManager.default.fileExists(atPath: local.path))
        let paths = try await files.paths(of: chosen)
        XCTAssertEqual(paths, ["/Users/me/Documents/Eden Code/From iPhone/ok.pdf"])
        XCTAssertEqual(good.state, .done(path: "/Users/me/Documents/Eden Code/From iPhone/ok.pdf"))
    }

    /// Photos: a video goes as a file; a picture, and a Live Photo, stay inline pictures.
    func testOnlyRealVideosGoAsFiles() {
        XCTAssertTrue(BigFiles.isVideo([.quickTimeMovie]))
        XCTAssertTrue(BigFiles.isVideo([.mpeg4Movie]))
        XCTAssertFalse(BigFiles.isVideo([.jpeg]))
        XCTAssertFalse(BigFiles.isVideo([.heic, .quickTimeMovie]))  // a Live Photo
        XCTAssertEqual(AttachMenu<EmptyView>.spoken(added: 0, room: 6), "Attach photos, videos or files")
        XCTAssertEqual(AttachMenu<EmptyView>.spoken(added: 2, room: 4), "Attach photos, videos or files, 2 added")
    }
}
