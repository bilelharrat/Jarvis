import SwiftUI
import XCTest
@testable import EdenCode

/// Every colour the app writes words in keeps WCAG's 4.5:1 (marks such as chevrons 3:1) at the
/// worst place it sits, light and dark (build 12's audit found 154 words too faint).
///
/// The worst place: the wallpaper itself at the centre of its darkest light (light mode: the
/// blue one) or its brightest (dark mode: the teal one). Section headings, the search's results
/// and Settings' notes sit right on it; the glass over it only lightens it (light) or darkens it
/// (dark). The input box's own colours are measured on its glass. Words on a coloured fill (white
/// on blue or orange) are measured against the fill.
final class ContrastTests: XCTestCase {
    private struct RGB {
        var r, g, b: Double

        init(_ hex: UInt32) {
            r = Double((hex >> 16) & 0xFF) / 255
            g = Double((hex >> 8) & 0xFF) / 255
            b = Double(hex & 0xFF) / 255
        }

        init(_ color: UIColor) {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            (self.r, self.g, self.b) = (Double(r), Double(g), Double(b))
            precondition(a > 0.999, "a word's colour is see-through")
        }

        /// `top` at `alpha` over this colour, mixed as iOS draws it (in sRGB).
        func under(_ top: RGB, alpha: Double) -> RGB {
            var mixed = self
            mixed.r = top.r * alpha + r * (1 - alpha)
            mixed.g = top.g * alpha + g * (1 - alpha)
            mixed.b = top.b * alpha + b * (1 - alpha)
            return mixed
        }

        /// WCAG 2's relative luminance.
        var luminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        func contrast(_ other: RGB) -> Double {
            let (a, b) = (luminance, other.luminance)
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    private func resolved(_ color: Color, dark: Bool) -> RGB {
        RGB(UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)))
    }

    /// Where words sit: the wallpaper's plain ground and the centre of each of its four lights
    /// (EdenBackground), light or dark; with `glass`, under the mockup's glass (42 % white; dark,
    /// GGlass's smoky 2A2F45 at 0.42 × 0.8).
    private func grounds(dark: Bool, glass: Bool) -> [(name: String, color: RGB)] {
        let base: UInt32 = dark ? 0x0E1220 : 0xE4EAF6
        return ([("ground", base)] + EdenBackground.lights.map { (String(format: "light %06X", dark ? $0.dark : $0.light), dark ? $0.dark : $0.light) })
            .map { name, hex in
                guard glass else { return (name, RGB(hex)) }
                return ("glass over the " + name, dark ? RGB(hex).under(RGB(0x2A2F45), alpha: 0.42 * 0.8) : RGB(hex).under(RGB(0xFFFFFF), alpha: 0.42))
            }
    }

    /// The colour's worst contrast, and where.
    private func worst(_ color: Color, dark: Bool, glass: Bool) -> (ratio: Double, ground: String) {
        let ink = resolved(color, dark: dark)
        return grounds(dark: dark, glass: glass).map { (ink.contrast($0.color), $0.name) }.min { $0.0 < $1.0 }!
    }

    private func check(_ tokens: [(String, Color)], atLeast minimum: Double, glass: Bool = false, dark modes: [Bool] = [false, true],
                       file: StaticString = #filePath, line: UInt = #line) {
        for (name, color) in tokens {
            for dark in modes {
                let (ratio, ground) = worst(color, dark: dark, glass: glass)
                XCTAssertGreaterThanOrEqual(ratio, minimum, String(format: "%@ (%@) is %.2f:1 on the %@",
                                                                   name, dark ? "dark" : "light", ratio, ground), file: file, line: line)
            }
        }
    }

    /// The words' colours: 4.5:1 on the wallpaper.
    func testWordsAreReadableOnTheWallpaper() {
        var words: [(String, Color)] = [
            ("ink", EdenTheme.ink), ("ink2", EdenTheme.ink2), ("muted", EdenTheme.muted), ("accent", EdenTheme.accent),
            ("checkGreen", EdenTheme.checkGreen), ("needsInk", EdenTheme.needsInk), ("failInk", EdenTheme.failInk),
            // (A diff's counts, "+60 −6", sit on the wallpaper too.)
            ("addedInk", EdenTheme.addedInk), ("removedInk", EdenTheme.removedInk),
        ]
        for status in [CodeStatus.working, .needsYou, .done, .failed, .idle, .resting, .unknown] {
            words.append(("GStatus.ink(\(status))", GStatus.ink(status)))
            words.append(("subtitleInk(\(status))", EdenTheme.subtitleInk(status)))
        }
        check(words, atLeast: 4.5)
    }

    /// The input box's own colours (Eden chat's), its placeholder too: 4.5:1 on its glass.
    func testTheInputBoxsWordsAreReadable() {
        for dark in [false, true] {
            check([("ComposerInk.ink", ComposerInk.ink(dark)), ("ComposerInk.ink2", ComposerInk.ink2(dark)),
                   ("ComposerInk.accentInk", ComposerInk.accentInk(dark)), ("ComposerInk.subtle (the placeholder)", ComposerInk.subtle(dark))],
                  atLeast: 4.5, glass: true, dark: [dark])
        }
    }

    /// Chevrons and the dots between words: 3:1, as marks need.
    func testMarksAreVisibleOnTheWallpaper() {
        check([("chevron", EdenTheme.chevron)], atLeast: 3)
    }

    /// White words and icons on the blue and orange fills (Allow, Keep, your own bubbles, Start,
    /// Send, the count badges): 4.5:1 against the fill.
    func testWhiteWordsAreReadableOnTheFills() {
        let white = RGB(0xFFFFFF)
        for (name, fill) in [("accentFill", EdenTheme.accentFill), ("orangeFill", EdenTheme.orangeFill)] {
            for dark in [false, true] {
                let ratio = white.contrast(resolved(fill, dark: dark))
                XCTAssertGreaterThanOrEqual(ratio, 4.5, String(format: "white on %@ (%@) is %.2f:1", name, dark ? "dark" : "light", ratio))
            }
        }
        for dark in [false, true] {
            let ratio = white.contrast(resolved(ComposerInk.accent(dark), dark: dark))
            XCTAssertGreaterThanOrEqual(ratio, 4.5, String(format: "white on ComposerInk.accent (%@) is %.2f:1", dark ? "dark" : "light", ratio))
        }
    }

    /// A diff's added and removed lines: their code and their numbers (lighter) on their own grounds.
    func testDiffLinesAreReadable() {
        for (name, ink, ground) in [("added", EdenTheme.addedInk, EdenTheme.addedBG), ("removed", EdenTheme.removedInk, EdenTheme.removedBG)] {
            for dark in [false, true] {
                let (code, under) = (resolved(ink, dark: dark), resolved(ground, dark: dark))
                let number = under.under(code, alpha: NumberedLine.numberOpacity)
                for (what, color) in [("code", code), ("number", number)] {
                    let ratio = color.contrast(under)
                    XCTAssertGreaterThanOrEqual(ratio, 4.5, String(format: "the %@ line's %@ (%@) is %.2f:1", name, what, dark ? "dark" : "light", ratio))
                }
            }
        }
    }

    /// Plain orange, green and red are for dots and fills: as words or icons they don't reach
    /// 4.5:1 on the glass (needsInk, checkGreen and failInk do). The app's own views, read as text.
    func testNoWordsInPlainOrangeGreenOrRed() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("EdenCode/Views")
        let files = try FileManager.default.contentsOfDirectory(at: views, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty, "the views weren't found at \(views.path)")
        let plain = try NSRegularExpression(pattern: #"\.foregroundStyle\([^\n]*EdenTheme\.(orange|green|red)\b"#)
        var found: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (index, line) in text.components(separatedBy: "\n").enumerated()
            where plain.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                found.append("\(file.lastPathComponent):\(index + 1)")
            }
        }
        XCTAssertEqual(found, [], "words or icons in plain orange, green or red")
    }
}
