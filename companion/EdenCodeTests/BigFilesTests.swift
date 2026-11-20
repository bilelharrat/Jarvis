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

    struct TookTooLong: Error {}

    /// paths(of:) with a deadline: a file that never gets a path fails the test, not hangs it.
    private func paths(_ files: BigFiles, of chosen: [BigFile], within seconds: Double = 10) async throws -> [String] {
        try await withThrowingTaskGroup(of: [String].self) { group in
            group.addTask { try await files.paths(of: chosen) }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw TookTooLong()
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw TookTooLong() }
            return first
        }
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

    /// The Mac's answers, as companion_api.code_upload wrote them (Fixtures/code_upload.json,
    /// captured by Eden Code's tests/test_code_upload.py), decode as the replies they are; an
    /// answer with none of them doesn't.
    func testRepliesDecodeAsTheMacWritesThem() throws {
        func reply(_ json: String) throws -> UploadReply {
            try UploadReply(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
        }
        let replies = try Self.macReplies()
        XCTAssertEqual(try UploadReply(XCTUnwrap(replies["took"]?["body"])), .took(upload: "Qjrn2v-6PwNS-anuxZX0cw", have: 4_194_304))
        XCTAssertEqual(try UploadReply(XCTUnwrap(replies["took_again"]?["body"])), .took(upload: "Qjrn2v-6PwNS-anuxZX0cw", have: 8_388_608))
        XCTAssertEqual(try UploadReply(XCTUnwrap(replies["offset"]?["body"])), .offset(upload: "Qjrn2v-6PwNS-anuxZX0cw", have: 8_388_608))
        XCTAssertEqual(try UploadReply(XCTUnwrap(replies["done"]?["body"])),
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
        let paths = try await self.paths(files, of: chosen)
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
            _ = try await self.paths(files, of: chosen)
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
        let paths = try await self.paths(files, of: chosen)
        XCTAssertEqual(paths, ["/Users/me/Documents/Eden Code/From iPhone/ok.pdf"])
        XCTAssertEqual(good.state, .done(path: "/Users/me/Documents/Eden Code/From iPhone/ok.pdf"))
    }

    // MARK: - The 2026-11-15 sweep

    /// A retry goes on from the bytes the Mac confirmed, with the same upload (R2-45).
    func testARetryGoesOnFromWhereTheMacHasIt() async throws {
        let mac = Recorder()
        await mac.script([
            .success(.took(upload: "abc", have: 10)),
            .failure(.rejected("couldn't save")),
            .success(.took(upload: "abc", have: 20)),
            .success(.done(path: "/mac/clip.mov", name: "clip.mov")),
        ])
        let files = BigFiles()
        files.uploader = { ChunkedUpload(backend: $0, pieceBytes: 10, pause: { _ in }) }
        let clip = files.add(local: try file("clip.mov", bytes: 25), backend: mac)
        let chosen = files.claim()
        do {
            _ = try await self.paths(files, of: chosen)
            XCTFail("it should have failed")
        } catch is BigFiles.SendProblem {}
        XCTAssertEqual(clip.resume, ChunkedUpload.Resume(upload: "abc", offset: 10))
        files.retry(clip)
        XCTAssertEqual(clip.sent, 10, "the retry starts the bar from 0")
        let done = try await self.paths(files, of: chosen)
        XCTAssertEqual(done, ["/mac/clip.mov"])
        let pieces = await mac.pieces
        XCTAssertEqual(pieces, ["clip.mov 0 10 -", "clip.mov 10 10 abc", "clip.mov 10 10 abc", "clip.mov 20 5 abc"],
                       "the retry sent the file from byte 0 again")
        XCTAssertNil(clip.resume)
    }

    /// Each upload holds background time while it runs and gives it back after (R2-46).
    func testAnUploadHoldsBackgroundTimeWhileItRuns() async throws {
        final class Held: @unchecked Sendable { var begun = 0; var ended = 0 }
        let held = Held()
        let mac = Recorder()
        let files = BigFiles()
        files.uploader = { ChunkedUpload(backend: $0, pieceBytes: 10, pause: { _ in }) }
        files.background = BackgroundTime { _ in
            held.begun += 1
            return { held.ended += 1 }
        }
        files.add(local: try file("a.mov", bytes: 25), backend: mac)
        files.add(local: try file("b.pdf", bytes: 5), backend: mac)
        _ = try await self.paths(files, of: files.claim())
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(held.begun, 2)
        XCTAssertEqual(held.ended, 2)
    }

    /// The 4 GiB limit, a Mac stuck on one offset and an offset outside the file (R2-66).
    func testTooBigStuckAndOutOfRangeOffsetsStopTheUpload() async throws {
        let huge = FileManager.default.temporaryDirectory.appending(path: "bigfiles-sparse-\(UUID().uuidString).mov")
        XCTAssertTrue(FileManager.default.createFile(atPath: huge.path, contents: nil))
        defer { try? FileManager.default.removeItem(at: huge) }
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: UInt64(ChunkedUpload.mostBytes) + 1)  // (sparse: nothing written)
        try handle.close()
        let mac = Recorder()
        do {
            _ = try await uploader(mac).run(file: huge, name: "huge.mov")
            XCTFail("a file over 4 GiB went")
        } catch {
            XCTAssertEqual(error as? UploadProblem, .tooBig)
        }
        let none = await mac.pieces
        XCTAssertEqual(none, [], "a piece of a file over the limit went")

        let local = try file("a.mov", bytes: 25)
        await mac.script(Array(repeating: .success(.took(upload: "x", have: 0)), count: 6))
        do {
            _ = try await uploader(mac).run(file: local, name: "a.mov")
            XCTFail("it went on for ever")
        } catch {
            XCTAssertEqual(error as? UploadProblem, .stuck)
        }
        await mac.script([.success(.took(upload: "x", have: 999))])
        do {
            _ = try await uploader(mac).run(file: local, name: "a.mov")
            XCTFail("an offset past the file was taken")
        } catch {
            XCTAssertEqual(error as? JarvisError, .notJarvis)
        }
    }

    /// A piece that times out (its bytes stopped moving for the idle limit) is sent again in
    /// smaller pieces, which the Mac takes (R2-64).
    func testAPieceThatTimesOutGoesAgainSmaller() async throws {
        let mac = Recorder()
        await mac.script([.failure(.timedOut), .failure(.timedOut)])
        var upload = uploader(mac)
        upload.smallestPiece = 2
        let local = try file("slow.mov", bytes: 25)
        let done = try await upload.run(file: local, name: "slow.mov")
        XCTAssertEqual(done.name, "slow.mov")
        let sizes = await mac.pieces.map { Int($0.split(separator: " ")[2])! }
        XCTAssertEqual(Array(sizes.prefix(3)), [10, 5, 2], "a piece that timed out went again at the same size")
        XCTAssertEqual(sizes.reduce(0, +) - 10 - 5, 25)
    }

    /// R2-64 (Exterminator 57142e6a): a piece is cut when it stops moving, not when a whole
    /// request's time is up. A slow piece whose bytes keep going goes through though it takes
    /// three times the idle limit; one that stalls is cut soon after the limit, with a timeout
    /// (which ChunkedUpload tries again, from the bytes the Mac confirmed).
    func testAnUploadPieceIsCutOnlyWhenItStopsMoving() async throws {
        let slow = try await TransferWatch.run(idle: 0.3) { watch in
            for _ in 0..<18 {
                try await Task.sleep(for: .milliseconds(50))
                watch.moved()
            }
            return "taken"
        }
        XCTAssertEqual(slow, "taken", "a piece still moving was cut")

        let start = Date()
        do {
            _ = try await TransferWatch.run(idle: 0.3) { _ in
                try await Task.sleep(for: .seconds(10))
                return "late"
            }
            XCTFail("a stalled piece wasn't cut")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3, "a stalled piece waited far past the idle limit")
    }

    /// The bytes URLSession sends are what moves the watch, and an upload's session has no
    /// whole-request cap (the pinned one's 180 s): only its idle time ends a piece.
    func testUploadsHaveNoWholeRequestCapAndSentBytesAreProgress() async throws {
        XCTAssertGreaterThanOrEqual(PinnedSessions.transferConfiguration().timeoutIntervalForResource, 3600,
                                    "an upload piece is still capped as a whole")
        let delegate = ServerTrustDelegate(.pin(String(repeating: "ab", count: 32)))
        let watch = TransferWatch(idle: 60)
        delegate.watch = watch
        let before = watch.lastMoved
        try await Task.sleep(for: .milliseconds(20))
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: URL(string: "https://127.0.0.1:9")!)
        delegate.urlSession(session, task: task, didSendBodyData: 65_536, totalBytesSent: 65_536, totalBytesExpectedToSend: 4_194_304)
        XCTAssertGreaterThan(watch.lastMoved, before, "sent bytes didn't count as progress")
        session.invalidateAndCancel()
    }

    /// A chip removed while it's copied in stops the copy (R2-47); a copy that's stopped leaves
    /// nothing behind.
    func testRemovingAChipWhileItsCopiedStopsTheCopy() async throws {
        let files = BigFiles()
        let file = files.preparing(name: "Video", type: .movie, backend: Recorder())
        let copying = Task<Void, Never> { try? await Task.sleep(for: .seconds(30)) }
        file.preparingTask = copying
        files.remove(file)
        XCTAssertTrue(copying.isCancelled, "the copy went on after the chip was removed")

        let source = FileManager.default.temporaryDirectory.appending(path: "bigfiles-source-\(UUID().uuidString)")
        try Data(count: 1_000_000).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let before = (try? FileManager.default.contentsOfDirectory(atPath: AttachmentCopy.root.path))?.count ?? 0
        let stopped = Task.detached { () -> Result<URL, Error> in
            withUnsafeCurrentTask { $0?.cancel() }
            return Result { try AttachmentCopy.copy(source) }
        }
        let result = await stopped.value
        if case .success(let copy) = result { BigFiles.delete(copy) }
        XCTAssertThrowsError(try result.get(), "a stopped copy went on to the end") { XCTAssertTrue($0 is CancellationError) }
        let after = (try? FileManager.default.contentsOfDirectory(atPath: AttachmentCopy.root.path))?.count ?? 0
        XCTAssertEqual(after, before, "a stopped copy left its folder")
    }

    /// The launch's sweep runs off the main thread and takes an earlier launch's copies (R2-48,
    /// R2-50); a copy is readable only while unlocked or open (R2-50).
    func testTheSweepRunsOffTheMainThreadAndCopiesAreProtected() async throws {
        let left = AttachmentCopy.root.appending(path: "left-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: left.appending(path: "clip.mov"))
        await BigFiles.sweepInBackground().value
        XCTAssertEqual(BigFiles.lastSweepOnMain, false, "the sweep ran on the main thread")
        XCTAssertFalse(FileManager.default.fileExists(atPath: left.path), "an earlier launch's copy stayed")

        XCTAssertEqual(AttachmentCopy.protection, .completeUnlessOpen)
        #if !targetEnvironment(simulator)
        // (The simulator has no data protection: it reports none, whatever was asked.)
        let copy = try file("secret.pdf", bytes: 10)
        let protection = try FileManager.default.attributesOfItem(atPath: copy.path)[.protectionKey] as? FileProtectionType
        XCTAssertEqual(protection, .completeUnlessOpen)
        #endif
    }

    /// A file that never gets ready (Photos never hands it over) fails, and the send stops
    /// waiting with why (R2-49).
    func testAFileThatNeverGetsReadyStopsTheWait() async throws {
        let files = BigFiles()
        files.prepareLimit = 0.2
        let stuck = files.preparing(name: "Video", type: .movie, backend: Recorder())
        XCTAssertFalse(stuck.determinate, "preparing shows a bar at 0 %")  // (R2-56)
        do {
            _ = try await self.paths(files, of: files.claim(), within: 5)
            XCTFail("the send went on waiting")
        } catch let problem as BigFiles.SendProblem {
            XCTAssertTrue(problem.localizedDescription.contains("didn’t get ready"), problem.localizedDescription)
        }
        XCTAssertNotNil(stuck.failure)
    }

    /// A Files pick that failed says so under the chips; a cancelled one says nothing (R2-55).
    func testAFailedFilesPickIsSaid() {
        let files = BigFiles()
        files.importFailed(CocoaError(.userCancelled))
        XCTAssertNil(files.problem)
        files.importFailed(CocoaError(.fileReadNoSuchFile))
        XCTAssertTrue(files.problem?.hasPrefix("Couldn’t open that file.") ?? false, files.problem ?? "")
    }

    /// A new session's pictures that didn't go are said, and the bar keeps them (R2-51); what
    /// was typed and added while it started stays (R2-52, R2-53).
    func testANewSessionsPicturesThatDidntGoAreSaidAndKept() async throws {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        let mac = Recorder()
        store.use(testBackend: mac)
        store.newTask.project = "askeden"
        await mac.fail("pictures", with: JarvisError.connectionLost)
        let photo = CodeAttachment(name: "a.jpg", mediaType: "image/jpeg", data: Data([1]))
        let id = await store.newTask.start("Look", pictures: [photo], store: store)
        XCTAssertEqual(id, 1, "the session started")
        XCTAssertTrue(store.newTask.picturesFailed)
        XCTAssertTrue(store.newTask.problem?.hasPrefix("The session started, but its pictures didn’t go") ?? false, store.newTask.problem ?? "")

        let later = CodeAttachment(name: "b.jpg", mediaType: "image/jpeg", data: Data([2]))
        XCTAssertEqual(NewTask.picturesAfterStart(now: [photo, later], sent: [photo], failed: false).map(\.id), [later.id])
        XCTAssertEqual(NewTask.picturesAfterStart(now: [photo, later], sent: [photo], failed: true).count, 2)
        XCTAssertEqual(NewTask.draftAfterStart(now: "Summarise this", sent: "Summarise this"), "")
        XCTAssertEqual(NewTask.draftAfterStart(now: "Summarise this\nand the slides", sent: "Summarise this"), "and the slides")
        XCTAssertEqual(NewTask.draftAfterStart(now: "Something else", sent: "Summarise this"), "Something else")
    }

    /// A message that waits for its uploads is still on screen meanwhile (R2-54).
    func testAMessageWaitingForItsUploadsIsShown() {
        XCTAssertEqual(AttachmentChips.waitingLine("summarise this"), "Sends when the uploads finish: “summarise this”")
        XCTAssertEqual(AttachmentChips.waitingLine(" "), "Sends when the uploads finish.")
        XCTAssertEqual(AttachmentChips.waitingLine(nil), "Sends when the uploads finish.")
    }

    /// Fixtures/code_upload.json's answers: companion_api.code_upload's own, each as {status,
    /// body}, written by Eden Code's tests/test_code_upload.py (EDEN_WRITE_FIXTURES=1) and
    /// copied here unchanged, so a renamed field on the Mac fails here (R3-93).
    static func macReplies() throws -> JSONValue {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/code_upload.json")
        let fixture = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        XCTAssertTrue(fixture["source"]?.stringValue?.contains("test_code_upload.py") == true, "not the captured fixture")
        return try XCTUnwrap(fixture["replies"])
    }

    /// The Mac's own upload answers read as the app expects, through the status check
    /// CodeAPI.codeUpload makes: a piece taken, a 409, the last piece, and its refusals (R3-93).
    func testTheMacsUploadAnswersReadAsExpected() throws {
        let replies = try Self.macReplies()
        func reply(_ name: String) throws -> Result<UploadReply, Error> {
            let found = try XCTUnwrap(replies[name], name)
            let status = try XCTUnwrap(found["status"]?.intValue)
            let body = try XCTUnwrap(found["body"]).encoded()
            return Result {
                // (CodeAPI.codeUpload takes a 409 as an answer; any other status is checked.)
                let data = status == 409 ? body : try JarvisAPI.check(status: status, data: body)
                return try UploadReply(try JSONDecoder().decode(JSONValue.self, from: data))
            }
        }
        XCTAssertEqual(try reply("took").get(), .took(upload: "Qjrn2v-6PwNS-anuxZX0cw", have: 4_194_304))
        XCTAssertEqual(try reply("took_again").get(), .took(upload: "Qjrn2v-6PwNS-anuxZX0cw", have: 8_388_608))
        XCTAssertEqual(try reply("offset").get(), .offset(upload: "Qjrn2v-6PwNS-anuxZX0cw", have: 8_388_608))
        XCTAssertEqual(try reply("done").get(), .done(path: "/Users/me/Documents/Eden Code/From iPhone/clip 2.mov", name: "clip 2.mov"))
        XCTAssertThrowsError(try reply("gone").get()) { XCTAssertEqual($0 as? JarvisError, .gone("no such upload: start again")) }
        XCTAssertThrowsError(try reply("too_many").get()) { XCTAssertTrue(ChunkedUpload.worthRetrying(try! XCTUnwrap($0 as? JarvisError))) }
        XCTAssertThrowsError(try reply("size").get()) { XCTAssertEqual($0 as? JarvisError, .rejected("size: up to 4 GB")) }
        XCTAssertThrowsError(try reply("bad_offset").get()) { XCTAssertEqual($0 as? JarvisError, .rejected("offset")) }
        XCTAssertThrowsError(try reply("data").get()) { XCTAssertEqual($0 as? JarvisError, .rejected("data")) }
        XCTAssertThrowsError(try reply("name").get()) { XCTAssertEqual($0 as? JarvisError, .rejected("name")) }
        XCTAssertThrowsError(try reply("couldnt_save").get()) { XCTAssertEqual($0 as? JarvisError, .unavailable) }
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
