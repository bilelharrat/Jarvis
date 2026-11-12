import SwiftUI

/// The session's background jobs above the input bar, as the Mac window has them (Eden Code's
/// web/bg-jobs.js, 2026-11-10): one line whose height doesn't change as jobs come and go. One
/// or two jobs sit on it side by side, each with its Stop; more fold into "↳ 4 running in the
/// background ›", which opens them above it (so the line stays under the finger), newest
/// first, in a box of about five rows (at most a quarter of the screen) that scrolls, a Stop on
/// each. Opened or folded is kept per session. Rows keep their job's id, so a progress note
/// redraws its own row only. No "Stop all": the Mac has none.
struct BackgroundJobsBar: View, Equatable {
    let session: Int
    /// Whose session it is (MacStore.key): two Macs, or the demo, can have a session 5 each.
    var mac: String = ""
    /// Oldest first, as the Mac sends them.
    let jobs: [PhoneView.Job]
    var stopping: Set<String> = []
    /// The tallest the opened list may be (a quarter of the screen).
    var listMost: CGFloat = 220
    var onStop: (PhoneView.Job) -> Void

    @State private var open: Bool
    @ScaledMetric(relativeTo: .footnote) private var line: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Up to this many sit on the line itself.
    static let few = 2

    init(session: Int, mac: String = "", jobs: [PhoneView.Job], stopping: Set<String> = [], listMost: CGFloat = 220,
         onStop: @escaping (PhoneView.Job) -> Void) {
        self.session = session
        self.mac = mac
        self.jobs = jobs
        self.stopping = stopping
        self.listMost = listMost
        self.onStop = onStop
        _open = State(initialValue: BackgroundJobsMemory.isOpen(BackgroundJobsMemory.name(mac: mac, session: session)))
    }

    static func == (a: Self, b: Self) -> Bool {
        a.session == b.session && a.mac == b.mac && a.jobs == b.jobs && a.stopping == b.stopping && a.listMost == b.listMost
    }

    /// "4 running in the background".
    static func countText(_ count: Int) -> String { "\(count) running in the background" }

    private var newestFirst: [PhoneView.Job] { jobs.reversed() }
    private var folded: Bool { jobs.count > Self.few }

    var body: some View {
        if !jobs.isEmpty {
            VStack(spacing: 0) {
                if folded {
                    if open {
                        list
                            .transition(.opacity)
                        Rectangle().fill(EdenTheme.divider).frame(height: 1).accessibilityHidden(true)
                    }
                    countLine
                } else {
                    HStack(spacing: 0) {
                        ForEach(Array(newestFirst.enumerated()), id: \.element.id) { index, job in
                            if index > 0 {
                                Rectangle().fill(EdenTheme.divider).frame(width: 1).padding(.vertical, 10).accessibilityHidden(true)
                            }
                            BackgroundJobRow(job: job, stopping: stopping.contains(job.id), side: true, onStop: onStop)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: line)
                }
            }
            // The glass behind the rows, not around them: wrapped in it, the line's button took
            // the whole box as its frame for VoiceOver once the list was open.
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.clear)
                    .gGlass(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityHidden(true)
            }
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.9), value: open)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: folded)
        }
    }

    /// "↳ 4 running in the background ›": opens or folds the list.
    private var countLine: some View {
        Button {
            guard SwipeGuard.allowsTap() else { return }
            open.toggle()
            BackgroundJobsMemory.remember(BackgroundJobsMemory.name(mac: mac, session: session), open: open)
        } label: {
            HStack(spacing: 6) {
                Text("↳").foregroundStyle(EdenTheme.muted)
                Text(Self.countText(jobs.count))
                    .font(.eden(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(EdenTheme.ink2)
                    // (Two lines at the largest text sizes, not "4 running in th…".)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text("›")
                    .font(.eden(size: 17, weight: .medium))
                    .foregroundStyle(EdenTheme.chevron)
                    .rotationEffect(.degrees(open ? -90 : 0))
            }
            .font(.eden(size: 13))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: line)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Self.countText(jobs.count))
        .accessibilityValue(open ? "Shown" : "Hidden")
        .accessibilityHint(open ? "Hides them" : "Shows them, each with Stop")
    }

    /// The jobs, newest first, scrolling past about five rows.
    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(newestFirst) { job in
                    BackgroundJobRow(job: job, stopping: stopping.contains(job.id), side: false, onStop: onStop)
                        .frame(minHeight: line)
                }
            }
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(CGFloat(jobs.count) * line + 8, 5 * line + 8, max(line + 8, listMost)))
    }
}

/// One job: its dot, its name, its progress (the last tool it used; not when two share the
/// line), and Stop.
struct BackgroundJobRow: View {
    var job: PhoneView.Job
    var stopping: Bool
    /// Two side by side on the line: no room for its progress.
    var side: Bool
    var onStop: (PhoneView.Job) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(EdenTheme.accentFill).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(job.name)
                .font(.eden(size: 13, weight: .medium))
                .foregroundStyle(EdenTheme.ink2)
                .lineLimit(1)
            if !side && !job.last.isEmpty {
                Text(job.last)
                    .font(.eden(size: 12))
                    .foregroundStyle(EdenTheme.muted)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
            Spacer(minLength: 4)
            Button {
                guard SwipeGuard.allowsTap() else { return }
                onStop(job)
            } label: {
                Text(stopping ? "Stopping…" : "Stop")
                    .font(.eden(size: 12, weight: .semibold))
                    .foregroundStyle(stopping ? EdenTheme.muted : EdenTheme.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 28)
                    .background(EdenTheme.fill, in: .capsule)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(PressScale(scale: 0.94))
            .disabled(stopping)
            .accessibilityLabel(stopping ? "Stopping \(job.name)" : "Stop: \(job.name)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .accessibilityElement(children: .contain)
    }
}

/// Which sessions' background lists were left open (the Mac's jc-bg-open): on this iPhone,
/// each by its Mac and id, last opened last, the newest 50.
enum BackgroundJobsMemory {
    static let key = "edencode.bgOpen"
    static let keep = 50

    /// A session's name here: its Mac's key and its id.
    static func name(mac: String, session: Int) -> String { "\(mac)#\(session)" }

    static func isOpen(_ name: String, in defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: key) ?? []).contains(name)
    }

    static func remember(_ name: String, open: Bool, in defaults: UserDefaults = .standard) {
        var list = (defaults.stringArray(forKey: key) ?? []).filter { $0 != name }
        if open { list.append(name) }
        defaults.set(Array(list.suffix(keep)), forKey: key)
    }
}
