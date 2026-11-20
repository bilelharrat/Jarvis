import CoreTransferable
import Foundation
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Videos and big documents sent with a message (the Mac's code_upload, feat/big-files): each is
/// copied to a temporary file when it's picked, uploaded at once in 4 MiB pieces, and the
/// message goes with the Mac paths of the uploaded files (code/send's and code/new's `files`).
/// Pictures stay inline JPEGs (CodeAttachment), as before.

/// A piece's answer (POST /api/code/upload).
enum UploadReply: Equatable, Sendable {
    /// Taken: the Mac has `have` bytes of the upload so far.
    case took(upload: String, have: Int)
    /// 409: the piece wasn't at the Mac's offset; resume from `have`.
    case offset(upload: String, have: Int)
    /// The last piece: the file is on the Mac at `path`.
    case done(path: String, name: String)

    init(_ json: JSONValue) throws {
        if json["error"]?.stringValue == "offset", let upload = json["upload"]?.stringValue, let have = json["have"]?.intValue {
            self = .offset(upload: upload, have: have)
        } else if json["done"]?.boolValue == true, let path = json["path"]?.stringValue, !path.isEmpty {
            let name = json["name"]?.stringValue ?? ""
            self = .done(path: path, name: name.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : name)
        } else if let upload = json["upload"]?.stringValue, !upload.isEmpty, let have = json["have"]?.intValue {
            self = .took(upload: upload, have: have)
        } else if let error = json["error"]?.stringValue, !error.isEmpty {
            throw JarvisError.rejected(error)
        } else {
            throw JarvisError.notJarvis
        }
    }
}

/// Why a file couldn't go, in the app's words.
enum UploadProblem: LocalizedError, Equatable {
    case empty
    case tooBig
    case unreadable
    case olderMac
    case stuck
    case tooMany

    var errorDescription: String? {
        switch self {
        case .empty: "The file is empty."
        case .tooBig: "It’s bigger than 4 GB, the most your Mac takes."
        case .unreadable: "Couldn’t read the file on this device."
        case .olderMac: "Eden Code on your Mac needs an update to take videos and files."
        case .stuck: "Your Mac stopped taking the upload."
        case .tooMany: "Up to \(BigFiles.most) attachments with a message."
        }
    }
}

/// One file's upload, piece by piece: the file is read with a FileHandle 4 MiB at a time, never
/// whole. The first piece goes at offset 0 without an upload id; its answer names the upload,
/// and the rest follow in order with it. A 409 says where the Mac is: it goes on from there.
/// A 404 (the upload is gone: idle for an hour, the Mac restarted) starts again from 0. A piece
/// that fails on the way (no connection, a timeout, 429, a 5xx) is tried again after 1, 2, 4,
/// 8 s; others end the upload.
struct ChunkedUpload: Sendable {
    static let pieceBytes = 4 * 1024 * 1024
    static let mostBytes = 4 * 1024 * 1024 * 1024

    let backend: any CodeBackend
    var pieceBytes = ChunkedUpload.pieceBytes
    /// The smallest a piece gets: a piece that times out (its bytes stopped moving for
    /// JarvisAPI.uploadIdle: there's no whole-request cap, R2-64) is tried again at half the
    /// size, down to this, so a flaky link loses less each time. The Mac takes any piece up to
    /// 4 MiB.
    var smallestPiece = 256 * 1024
    /// Tries of one piece after the first.
    var retries = 4
    /// Starts from 0 after a 404.
    var restarts = 2
    var pause: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    struct Uploaded: Equatable, Sendable {
        var path: String
        var name: String
    }

    /// Where an upload the Mac has part of stands: its id and the bytes the Mac confirmed. A
    /// retry goes on from there (the Mac's 409 corrects it, its 404 starts again from 0).
    struct Resume: Equatable, Sendable {
        var upload: String
        var offset: Int
    }

    static func backoff(_ failure: Int) -> Duration { .seconds(min(16, 1 << max(0, failure - 1))) }

    static func worthRetrying(_ error: JarvisError) -> Bool {
        switch error {
        case .connectionLost, .timedOut, .unreachable, .busy, .unavailable: true
        case .server(let status, _): status >= 500
        default: false
        }
    }

    /// Uploads the file at `file` as `name`, from `resume` when the Mac has part of it already;
    /// `progress` hears the bytes the Mac has, `resumable` where to go on from if it stops.
    func run(file: URL, name: String, from resume: Resume? = nil,
             progress: @escaping @Sendable (Int) async -> Void = { _ in },
             resumable: @escaping @Sendable (Resume) async -> Void = { _ in }) async throws -> Uploaded {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: file) } catch { throw UploadProblem.unreadable }
        defer { try? handle.close() }
        let size = Int((try? handle.seekToEnd()) ?? 0)
        guard size > 0 else { throw UploadProblem.empty }
        guard size <= Self.mostBytes else { throw UploadProblem.tooBig }

        var offset = 0
        var upload: String?
        if let resume, (0..<size).contains(resume.offset) {
            offset = resume.offset
            upload = resume.upload
        }
        var failures = 0, restarted = 0, unmoved = 0
        var pieceSize = pieceBytes
        while true {
            try Task.checkCancellation()
            let piece: Data
            do {
                try handle.seek(toOffset: UInt64(offset))
                piece = try handle.read(upToCount: min(pieceSize, size - offset)) ?? Data()
            } catch {
                throw UploadProblem.unreadable
            }
            guard !piece.isEmpty else { throw UploadProblem.unreadable }  // (the file got shorter)

            let reply: UploadReply
            do {
                reply = try await backend.upload(name: name, size: size, offset: offset, piece: piece, upload: upload)
                failures = 0
            } catch let error as JarvisError {
                switch error {
                case .gone:
                    // The Mac no longer has it: from the start, as a new upload.
                    restarted += 1
                    guard restarted <= restarts else { throw error }
                    upload = nil
                    offset = 0
                    await progress(0)
                    continue
                case .unsupported:
                    throw UploadProblem.olderMac
                case _ where Self.worthRetrying(error):
                    failures += 1
                    guard failures <= retries else { throw error }
                    // (It stalled: smaller ones, so less goes again if it stalls once more.)
                    if error == .timedOut { pieceSize = max(min(smallestPiece, pieceSize), pieceSize / 2) }
                    try await pause(Self.backoff(failures))
                    continue
                default:
                    throw error
                }
            }

            switch reply {
            case .done(let path, let name):
                await progress(size)
                return Uploaded(path: path, name: name)
            case .took(let id, let have), .offset(let id, let have):
                guard (0..<size).contains(have) else { throw JarvisError.notJarvis }
                // (A Mac that keeps answering the same offset would loop for ever.)
                unmoved = have > offset ? 0 : unmoved + 1
                guard unmoved <= 3 else { throw UploadProblem.stuck }
                upload = id
                offset = have
                await resumable(Resume(upload: id, offset: have))
                await progress(have)
            }
        }
    }
}

/// A video or document in the input bar: its temporary copy, the upload's progress, and the
/// Mac path once it's there.
@MainActor
@Observable
final class BigFile: Identifiable {
    enum State: Equatable {
        /// Being copied from Photos or Files.
        case preparing
        case waiting
        case uploading
        case done(path: String)
        case failed(String)
    }

    let id = UUID()
    var name: String
    var size: Int = 0
    var type: UTType?
    var state: State = .preparing
    /// Bytes the Mac has.
    var sent = 0
    /// Claimed by a message that waits for it (send pressed while it uploads).
    var claimed = false
    @ObservationIgnored var local: URL?
    /// The Mac's part of it, when an upload stopped part way: a retry goes on from there.
    @ObservationIgnored var resume: ChunkedUpload.Resume?
    /// The copy from Photos or Files under way (stopped when the chip is removed).
    @ObservationIgnored var preparingTask: Task<Void, Never>?
    /// When the copy began: one that never ends fails after BigFiles.prepareLimit.
    @ObservationIgnored let preparingSince = Date()

    init(name: String, type: UTType?) {
        self.name = name
        self.type = type
    }

    var path: String? {
        if case .done(let path) = state { return path }
        return nil
    }

    var failure: String? {
        if case .failed(let why) = state { return why }
        return nil
    }

    var isVideo: Bool { type?.conforms(to: .movie) ?? false }

    var symbol: String {
        guard let type else { return "doc" }
        if type.conforms(to: .movie) { return "film" }
        if type.conforms(to: .audio) { return "waveform" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .presentation) { return "rectangle.on.rectangle" }
        if type.conforms(to: .spreadsheet) { return "tablecells" }
        if type.conforms(to: .text) { return "doc.plaintext" }
        return "doc"
    }

    var fraction: Double { size > 0 ? min(1, Double(sent) / Double(size)) : 0 }

    /// The chip's bar shows how far it is only while it uploads (or waits with part of it on
    /// the Mac); while it's copied in, how long that takes isn't known.
    var determinate: Bool {
        switch state {
        case .preparing: false
        case .waiting: sent > 0
        default: true
        }
    }

    var sizeText: String { size > 0 ? ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) : "" }

    /// The chip's second line.
    var detail: String {
        switch state {
        case .preparing: "Preparing…"
        case .waiting: [sizeText, "Waiting"].filter { !$0.isEmpty }.joined(separator: " · ")
        case .uploading: [sizeText, "\(Int((fraction * 100).rounded(.down))) %"].filter { !$0.isEmpty }.joined(separator: " · ")
        case .done: [sizeText, "Uploaded"].filter { !$0.isEmpty }.joined(separator: " · ")
        case .failed: "Didn’t upload"
        }
    }

    /// What VoiceOver says for the chip.
    var spoken: String {
        let kind = isVideo ? "Video" : "File"
        switch state {
        case .preparing: return "\(kind) \(name), preparing"
        case .waiting: return "\(kind) \(name), \(sizeText), waiting to upload"
        case .uploading: return "\(kind) \(name), \(sizeText), uploading, \(Int((fraction * 100).rounded(.down))) percent"
        case .done: return "\(kind) \(name), \(sizeText), uploaded"
        case .failed(let why): return "\(kind) \(name) didn’t upload. \(why)"
        }
    }
}

/// The input bar's videos and documents: one at a time to the Mac (its budget is 4 pieces at
/// once), in the order they were picked, starting as soon as each is picked. Send waits for
/// the ones it takes (paths(of:)).
@MainActor
@Observable
final class BigFiles {
    nonisolated static let most = 6

    private(set) var items: [BigFile] = []
    /// A line under the chips (too many picked, a file that couldn't be read).
    var problem: String?

    @ObservationIgnored private var current: (id: UUID, task: Task<Void, Never>)?
    @ObservationIgnored private var backend: (any CodeBackend)?
    /// How a file is uploaded (the tests' quick pauses).
    @ObservationIgnored var uploader: @MainActor (any CodeBackend) -> ChunkedUpload = { ChunkedUpload(backend: $0) }
    /// Time to finish an upload with the app in the background (the tests count it).
    @ObservationIgnored var background: BackgroundTime = .app
    /// How long a file may take to be copied in before it's said it couldn't be.
    @ObservationIgnored var prepareLimit: TimeInterval = 600

    /// Once a launch (a screen's state is made again each time its view is), off the main thread.
    private static let swept: Void = { sweepInBackground() }()

    init() {
        _ = Self.swept
    }

    /// The screen gone: its upload stops and the copies go.
    isolated deinit {
        current?.task.cancel()
        for file in items { if let local = file.local { Self.delete(local) } }
    }

    var uploading: Bool { items.contains { $0.state == .preparing || $0.state == .waiting || $0.state == .uploading } }

    // MARK: Picking

    /// A chip for a file being copied in; `ready` or `couldNotPrepare` follows.
    func preparing(name: String, type: UTType?, backend: (any CodeBackend)?) -> BigFile {
        if let backend { self.backend = backend }
        let file = BigFile(name: name, type: type)
        items.append(file)
        problem = nil
        return file
    }

    /// The file's copy is at `local`: it uploads when its turn comes.
    func ready(_ file: BigFile, at local: URL) {
        guard items.contains(where: { $0 === file }) else {
            // (Removed while it was copied.)
            Self.delete(local)
            return
        }
        file.local = local
        file.name = local.lastPathComponent
        if file.type == nil { file.type = UTType(filenameExtension: local.pathExtension) }
        let size = (try? local.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        file.size = size
        if size <= 0 {
            file.state = .failed(UploadProblem.empty.errorDescription ?? "")
        } else if size > ChunkedUpload.mostBytes {
            file.state = .failed(UploadProblem.tooBig.errorDescription ?? "")
        } else {
            file.state = .waiting
        }
        pump()
    }

    func couldNotPrepare(_ file: BigFile, _ why: String) {
        file.preparingTask = nil
        file.state = .failed(why)
    }

    /// A file added straight from its copy (tests, and the demo).
    @discardableResult
    func add(local: URL, backend: any CodeBackend) -> BigFile {
        let file = preparing(name: local.lastPathComponent, type: UTType(filenameExtension: local.pathExtension), backend: backend)
        ready(file, at: local)
        return file
    }

    /// Files from the Files app (fileImporter): each copied in, under its security scope, off
    /// the main thread; past `room`, left out with a line saying so.
    func add(files urls: [URL], room: Int, backend: (any CodeBackend)?) {
        let taken = Array(urls.prefix(max(0, room)))
        for url in taken {
            let file = preparing(name: url.lastPathComponent, type: UTType(filenameExtension: url.pathExtension), backend: backend)
            file.preparingTask = Task.detached(priority: .userInitiated) { [weak self] in
                do {
                    let copy = try AttachmentCopy.copy(scoped: url)
                    await self?.ready(file, at: copy)
                } catch is CancellationError {
                    // (removed while it was copied: the copy went with it)
                } catch {
                    await self?.couldNotPrepare(file, UploadProblem.unreadable.errorDescription ?? "")
                }
            }
        }
        if urls.count > taken.count { problem = UploadProblem.tooMany.errorDescription }
    }

    /// The Files app couldn't hand the files over (an iCloud file that didn't download): said
    /// under the chips, not dropped without a word.
    func importFailed(_ error: Error) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        let why = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        problem = "Couldn’t open that file. \(why)"
    }

    /// Picked in Photos: pictures come back to be sent inline as JPEGs, as before
    /// (SessionScreen.load); videos become chips here, copied through a file (PickedMovie),
    /// never loaded into memory.
    func take(_ items: [PhotosPickerItem], backend: (any CodeBackend)?) async -> [CodeAttachment] {
        var pictures: [PhotosPickerItem] = []
        for item in items {
            guard Self.isVideo(item.supportedContentTypes) else { pictures.append(item); continue }
            let type = item.supportedContentTypes.first { $0.conforms(to: .movie) }
            let file = preparing(name: "Video", type: type ?? .movie, backend: backend)
            file.preparingTask = Task {
                do {
                    guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw UploadProblem.unreadable }
                    if Task.isCancelled { BigFiles.delete(movie.url); return }
                    ready(file, at: movie.url)
                } catch is CancellationError {
                    // (removed while it was copied)
                } catch {
                    couldNotPrepare(file, "Couldn’t read this video from Photos.")
                }
            }
        }
        return await SessionScreen.load(pictures)
    }

    /// A video, not a picture (a Live Photo is a picture with a movie inside).
    nonisolated static func isVideo(_ types: [UTType]) -> Bool {
        types.contains { $0.conforms(to: .movie) } && !types.contains { $0.conforms(to: .image) }
    }

    // MARK: Chips

    func remove(_ file: BigFile) {
        if current?.id == file.id { current?.task.cancel() }
        // (Still being copied in: the copy stops, and what it wrote goes.)
        file.preparingTask?.cancel()
        file.preparingTask = nil
        items.removeAll { $0 === file }
        if let local = file.local { Self.delete(local) }
        file.local = nil
        if items.isEmpty { problem = nil }
        pump()
    }

    /// Tried again from where the Mac has it (the bytes it confirmed), not from the start.
    func retry(_ file: BigFile) {
        guard file.failure != nil, file.local != nil else { return }
        file.sent = file.resume?.offset ?? 0
        file.state = .waiting
        problem = nil
        pump()
    }

    /// Gone with a message that went: off the bar.
    func sent(_ files: [BigFile]) {
        for file in files { remove(file) }
    }

    func clear() {
        sent(items)
        problem = nil
    }

    // MARK: Sending

    /// The files a message takes: the ones not already taken by one that waits.
    func claim() -> [BigFile] {
        let free = items.filter { !$0.claimed }
        free.forEach { $0.claimed = true }
        return free
    }

    func unclaim(_ files: [BigFile]) {
        files.forEach { $0.claimed = false }
    }

    /// Waits for these files' uploads (the ones removed meanwhile are left out); their Mac
    /// paths in order, or the first failure.
    func paths(of files: [BigFile]) async throws -> [String] {
        while true {
            try Task.checkCancellation()
            let kept = files.filter { file in items.contains { $0 === file } }
            // A copy that never ends (Photos or iCloud never hands it over) fails, so the send
            // stops waiting with a reason.
            for file in kept where file.state == .preparing && Date().timeIntervalSince(file.preparingSince) > prepareLimit {
                file.preparingTask?.cancel()
                couldNotPrepare(file, "It didn’t get ready to upload. Remove it and pick it again.")
            }
            if let failed = kept.first(where: { $0.failure != nil }) {
                throw SendProblem.didNotUpload(name: failed.name, why: failed.failure ?? "")
            }
            let paths = kept.compactMap(\.path)
            if paths.count == kept.count { return paths }
            try await Task.sleep(for: .milliseconds(150))
        }
    }

    enum SendProblem: LocalizedError, Equatable {
        case didNotUpload(name: String, why: String)

        var errorDescription: String? {
            switch self {
            case .didNotUpload(let name, let why):
                "“\(name)” didn’t upload: \(why) Try it again or remove it, then send."
            }
        }
    }

    /// The first failed file's reason, for the line under the chips.
    var failureLine: String? {
        guard let failed = items.first(where: { $0.failure != nil }) else { return nil }
        return "“\(failed.name)” didn’t upload: \(failed.failure ?? "")"
    }

    // MARK: Uploading

    private func pump() {
        guard current == nil else { return }
        guard let next = items.first(where: { $0.state == .waiting }), let local = next.local else { return }
        guard let backend else {
            next.state = .failed("Not connected to your Mac.")
            return pump()
        }
        next.state = .uploading
        next.sent = next.resume?.offset ?? 0
        let upload = uploader(backend)
        let id = next.id
        let resume = next.resume
        // (Leaving the app mid-upload: iOS gives it time to finish, or to get as far as it can;
        // a retry goes on from there.)
        let endTime = background.begin("Eden Code upload")
        let task = Task { [weak self, weak next] in
            defer { endTime() }
            let name = next?.name ?? local.lastPathComponent
            do {
                let done = try await upload.run(file: local, name: name, from: resume, progress: { sent in
                    await MainActor.run { next?.sent = sent }
                }, resumable: { place in
                    await MainActor.run { next?.resume = place }
                })
                if let next, next.local != nil {
                    next.resume = nil
                    next.state = .done(path: done.path)
                    // On the Mac now: the copy here isn't needed.
                    Self.delete(local)
                    next.local = nil
                }
            } catch is CancellationError {
                // (removed)
            } catch {
                if let next, next.local != nil {
                    next.state = .failed(Self.describe(error))
                }
            }
            guard let self else { return }
            if self.current?.id == id { self.current = nil }
            self.pump()
        }
        current = (id, task)
    }

    static func describe(_ error: Error) -> String {
        if let problem = error as? UploadProblem { return problem.errorDescription ?? "" }
        let said = EdenCodeProblem.describe(error) ?? error.localizedDescription
        return said.hasSuffix(".") || said.hasSuffix("?") || said.hasSuffix("!") ? said : said + "."
    }

    // MARK: Temporary copies

    nonisolated static func delete(_ local: URL) {
        // Each copy is alone in a folder of its own (AttachmentCopy).
        let folder = local.deletingLastPathComponent()
        if folder.deletingLastPathComponent().standardizedFileURL == AttachmentCopy.root.standardizedFileURL {
            try? FileManager.default.removeItem(at: folder)
        } else {
            try? FileManager.default.removeItem(at: local)
        }
    }

    /// Copies left by an earlier launch (the app ended mid-upload): every one made before
    /// `before` (this launch's first screen with an input bar; a pick since is this launch's own).
    nonisolated static func sweep(before: Date = Date().addingTimeInterval(-86_400)) {
        lastSweepOnMain = Thread.isMainThread
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: AttachmentCopy.root, includingPropertiesForKeys: [.creationDateKey]) else { return }
        for folder in folders {
            let made = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if made < before { try? fm.removeItem(at: folder) }
        }
    }

    /// The launch's sweep, off the main thread: deleting multi-GB copies doesn't hold the first frame.
    @discardableResult
    nonisolated static func sweepInBackground() -> Task<Void, Never> {
        let now = Date()
        return Task.detached(priority: .utility) { sweep(before: now) }
    }

    /// Whether the last sweep ran on the main thread (the tests).
    nonisolated(unsafe) static var lastSweepOnMain: Bool?
}

/// Where picked files are copied: a folder each in tmp/EdenCodeUploads, named as picked.
enum AttachmentCopy {
    static var root: URL {
        FileManager.default.temporaryDirectory.appending(path: "EdenCodeUploads", directoryHint: .isDirectory)
    }

    /// A copy's protection: readable while the phone is unlocked, or while the upload has it open.
    static let protection = FileProtectionType.completeUnlessOpen

    /// Copied a piece at a time (stopped, and what it wrote deleted, when its task is
    /// cancelled), readable only while the phone is unlocked or the upload has it open.
    static func copy(_ source: URL, name: String? = nil) throws -> URL {
        let fm = FileManager.default
        let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = (name ?? source.lastPathComponent).trimmingCharacters(in: .whitespaces)
        let destination = folder.appending(path: name.isEmpty ? "file" : name)
        do {
            let input = try FileHandle(forReadingFrom: source)
            defer { try? input.close() }
            guard fm.createFile(atPath: destination.path, contents: nil, attributes: [.protectionKey: protection]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            while true {
                try Task.checkCancellation()
                let piece = try autoreleasepool { try input.read(upToCount: 4 * 1024 * 1024) } ?? Data()
                if piece.isEmpty { break }
                try output.write(contentsOf: piece)
            }
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
        return destination
    }

    /// A file from the Files app, outside the app's sandbox: copied under its security scope.
    static func copy(scoped source: URL) throws -> URL {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        return try copy(source)
    }
}

/// A video from Photos, through a file (not its bytes in memory): copied out of the file
/// Photos hands over, which is gone once the closure returns.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            PickedMovie(url: try AttachmentCopy.copy(received.file))
        }
    }
}

/// Time iOS gives an upload to finish once the app leaves the screen (UIApplication's
/// background task), or the tests' stand-in that counts. `begin` hands back how to end it.
struct BackgroundTime: Sendable {
    var begin: @MainActor @Sendable (String) -> @MainActor @Sendable () -> Void

    static let app = BackgroundTime { name in
        let hold = Hold()
        // (Out of time: what's on the Mac stays, and a retry goes on from it.)
        hold.id = UIApplication.shared.beginBackgroundTask(withName: name) { MainActor.assumeIsolated { hold.end() } }
        return { hold.end() }
    }

    final class Hold: @unchecked Sendable {
        var id = UIBackgroundTaskIdentifier.invalid
        @MainActor func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }
}
