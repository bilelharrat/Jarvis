import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The input bars' +: Photos (pictures and videos) or Files (any document: PDF, Office,
/// Keynote, Pages, Numbers, EPUB, text, audio, video). Up to BigFiles.most attachments with a
/// message; `room` is how many more may come.
struct AttachMenu<Content: View>: View {
    var added: Int
    var room: Int
    var onPhotos: ([PhotosPickerItem]) -> Void
    var onFiles: ([URL]) -> Void
    @ViewBuilder var label: () -> Content

    @State private var choosingPhotos = false
    @State private var choosingFiles = false
    @State private var picked: [PhotosPickerItem] = []
    /// The input bar's files, where a Files pick that failed is said (BigFiles.importFailed).
    @Environment(\.attachFiles) private var attachFiles

    /// Every kind of file (public.item covers documents, archives, audio and video).
    static var fileTypes: [UTType] { [.item] }

    var body: some View {
        Menu {
            Button { choosingPhotos = true } label: { Label("Photos and videos", systemImage: "photo.on.rectangle") }
                .accessibilityLabel("Photos and videos")
            Button { choosingFiles = true } label: { Label("Files", systemImage: "folder") }
                .accessibilityLabel("Files: documents, audio and video")
        } label: {
            label()
        }
        .disabled(room <= 0)
        .photosPicker(isPresented: $choosingPhotos, selection: $picked, maxSelectionCount: max(1, room),
                      matching: .any(of: [.images, .videos]))
        .fileImporter(isPresented: $choosingFiles, allowedContentTypes: Self.fileTypes, allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): if !urls.isEmpty { onFiles(urls) }
            case .failure(let error): attachFiles?.importFailed(error)
            }
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            onPhotos(items)
            picked = []
        }
        .accessibilityLabel(Self.spoken(added: added, room: room))
    }

    static func spoken(added: Int, room: Int) -> String {
        if room <= 0 { return "Attach: \(BigFiles.most) attachments added, the most" }
        return added > 0 ? "Attach photos, videos or files, \(added) added" : "Attach photos, videos or files"
    }
}

/// Above an input bar: the pictures (one chip, as before) and a chip for each video or
/// document with its name, size and upload; under them what went wrong, if anything.
struct AttachmentChips: View {
    @Binding var pictures: [CodeAttachment]
    let files: BigFiles
    /// A message waits for the uploads (send was pressed).
    var waiting = false
    /// Its words, shown while they wait (they left the box when send was pressed).
    var message: String? = nil

    var body: some View {
        let items = files.items
        if !pictures.isEmpty || !items.isEmpty || files.problem != nil {
            VStack(spacing: 4) {
                if !pictures.isEmpty || !items.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        row(items)
                        ScrollView(.horizontal) { row(items).padding(.horizontal, 12) }
                            .scrollIndicators(.hidden)
                            .scrollClipDisabled()
                    }
                }
                if let line = files.problem ?? files.failureLine {
                    Text(line)
                        .font(.eden(size: 12))
                        .foregroundStyle(EdenTheme.failInk)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                } else if waiting && files.uploading {
                    Text(Self.waitingLine(message))
                        .font(.eden(size: 12))
                        .foregroundStyle(EdenTheme.muted)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 20)
                }
            }
        }
    }

    /// Under the chips while a message waits for its uploads: what it says, so the words that
    /// left the box are still on screen.
    static func waitingLine(_ message: String?) -> String {
        let words = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return words.isEmpty ? "Sends when the uploads finish." : "Sends when the uploads finish: “\(words)”"
    }

    private func row(_ items: [BigFile]) -> some View {
        HStack(spacing: 6) {
            if !pictures.isEmpty { picturesChip }
            ForEach(items) { file in
                FileChip(file: file, onRemove: { files.remove(file) }, onRetry: { files.retry(file) })
            }
        }
    }

    private var picturesChip: some View {
        HStack(spacing: 6) {
            Label("\(pictures.count) picture\(pictures.count == 1 ? "" : "s")", systemImage: "photo")
            // (A 44 pt target on a capsule drawn 30 pt tall.)
            Button { pictures = [] } label: {
                Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44).contentShape(.rect)
            }
            .padding(.vertical, -7)
            .accessibilityLabel("Remove pictures")
        }
        .font(.eden(size: 12, weight: .medium)).foregroundStyle(EdenTheme.ink2)
        .padding(.leading, 10)
        .gGlass(Capsule())
    }
}

/// A video or document: its kind, name, size and how far its upload is; Retry when it failed,
/// and × to take it off (an upload that's going is stopped, the copy deleted).
struct FileChip: View {
    let file: BigFile
    var onRemove: () -> Void
    var onRetry: () -> Void

    var body: some View {
        let failed = file.failure != nil
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: failed ? "exclamationmark.triangle.fill" : file.symbol)
                    .foregroundStyle(failed ? EdenTheme.failInk : EdenTheme.ink2)
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.name)
                        .font(.eden(size: 12, weight: .medium))
                        .foregroundStyle(EdenTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(file.detail)
                        .font(.eden(size: 11))
                        .foregroundStyle(failed ? EdenTheme.failInk : EdenTheme.muted)
                        .lineLimit(1)
                        .monospacedDigit()
                }
                .frame(maxWidth: 150, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(file.spoken)
            if failed && file.local != nil {
                Button(action: onRetry) {
                    Image(systemName: "arrow.clockwise").frame(width: 36, height: 44).contentShape(.rect)
                }
                .padding(.vertical, -7)
                .accessibilityLabel("Try uploading \(file.name) again")
            }
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44).contentShape(.rect)
            }
            .padding(.vertical, -7)
            .accessibilityLabel(file.state == .uploading ? "Stop uploading and remove \(file.name)" : "Remove \(file.name)")
        }
        .font(.eden(size: 12, weight: .medium)).foregroundStyle(EdenTheme.ink2)
        .padding(.leading, 10)
        .frame(minHeight: 30)
        .overlay(alignment: .bottom) {
            if file.state == .uploading || file.state == .preparing {
                // (While it's copied in from Photos or iCloud, how long that takes isn't known:
                // a bar that moves by itself, not one stuck at 0 %.)
                Group {
                    if file.determinate {
                        ProgressView(value: file.fraction)
                    } else {
                        IndeterminateBar()
                    }
                }
                .tint(EdenTheme.accent)
                .padding(.horizontal, 14)
                .padding(.bottom, 2)
                .accessibilityHidden(true)
            }
        }
        .gGlass(Capsule())
    }
}

/// A thin bar whose stripe sweeps across: work under way whose length isn't known.
struct IndeterminateBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            GeometryReader { geo in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                let width = geo.size.width * 0.3
                Capsule().fill(.tint.opacity(0.2))
                    .overlay(alignment: .leading) {
                        Capsule().fill(.tint)
                            .frame(width: width)
                            .offset(x: reduceMotion ? (geo.size.width - width) / 2 : (geo.size.width + width) * phase - width)
                    }
                    .clipShape(Capsule())
            }
        }
        .frame(height: 2.5)
    }
}

extension EnvironmentValues {
    /// The input bar's files, for an attach menu to say when Files couldn't hand a pick over.
    @Entry var attachFiles: BigFiles? = nil
}
