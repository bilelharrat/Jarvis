import SwiftUI

/// Eden Code's look on the iPhone (the owner's approved mockups, 2026-10-16): Apple's system
/// colours and SF type over a soft blue, violet and teal light, every surface Liquid Glass;
/// light and dark follow the iPhone. The composer is Eden chat's own (EdenComposer).
///
/// Every colour that writes words keeps WCAG's 4.5:1 (chevrons and marks 3:1), light and dark,
/// wherever the words sit: on the wallpaper itself at its worst place (the centre of its darkest
/// light, or in dark mode its brightest), so on the glass over it too (ContrastTests). Apple's
/// system blue, orange, green and red don't, so words take the deeper inks below; the plain
/// colours are for dots and fills.
enum EdenTheme {
    /// Blue words and icons: links, "Working", checkmarks.
    static let accent = Color(light: 0x004A9B, dark: 0x91C8FF)
    /// Blue under white words or icons (Allow, Keep, your own bubbles), and blue tints, bars and
    /// shadows: the system blue a little deeper, so white on it reads.
    static let accentFill = Color(light: 0x0062CC, dark: 0x0A6CE0)
    /// For dots and fills, not words.
    static let orange = Color(light: 0xFF9500, dark: 0xFF9F0A)
    /// Orange under white words (the count badges, an ask's icon).
    static let orangeFill = Color(light: 0xBF5000, dark: 0xBF5000)
    static let green = Color(light: 0x34C759, dark: 0x30D158)
    static let red = Color(light: 0xFF3B30, dark: 0xFF453A)
    static let ink = Color(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let ink2 = Color(light: 0x3A3A3C, dark: 0xD1D1D6)
    static let onInk = Color(light: 0xFFFFFF, dark: 0x1D1D1F)
    static let muted = Color(light: 0x4C4C50, dark: 0xC3C3C6)
    /// Chevrons and the dots between words.
    static let chevron = Color(light: 0x65656A, dark: 0xA0A0A4)
    static let checkGreen = Color(light: 0x175727, dark: 0x5BDB7B)
    static let needsInk = Color(light: 0x783C00, dark: 0xFFB441)
    static let failInk = Color(light: 0x941E15, dark: 0xFFAEA9)
    static let fill = Color(light: 0x787880, dark: 0x787880, lightAlpha: 0.14, darkAlpha: 0.24)
    static let card = Color(light: 0xFFFFFF, dark: 0x2C2C30, lightAlpha: 0.78, darkAlpha: 0.62)
    static let cardRim = Color(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.16)
    static let divider = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.08)
    static let addedBG = Color(light: 0xE6F6EA, dark: 0x1E3A26)
    static let addedInk = Color(light: 0x185427, dark: 0x8FE3A4)
    static let removedBG = Color(light: 0xFDECEC, dark: 0x45201F)
    static let removedInk = Color(light: 0x901A1A, dark: 0xFFB4AE)

    static func dot(_ status: CodeStatus) -> Color {
        switch status {
        case .working: accent
        case .needsYou: orange
        case .done: green
        case .failed: red
        default: chevron
        }
    }

    static func subtitleInk(_ status: CodeStatus) -> Color {
        switch status {
        case .needsYou: needsInk
        case .failed: failInk
        default: muted
        }
    }
}

extension Color {
    /// A colour for light and one for dark, as hex.
    init(light: UInt32, dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) {
        self = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light, alpha: lightAlpha)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: Double = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// The G design's wallpaper (GChat.dc.html, 2026-10-16): four soft lights over a pale blue,
/// as the mockup's four CSS radial gradients draw them (blue top left, violet right, teal low
/// left, peach bottom right; each fades out at its own share of the farthest corner). Dark is
/// the same lights, deeper, over a night blue, so the glass on top reads the same way.
struct EdenBackground: View {
    @Environment(\.colorScheme) private var scheme

    /// x and y as a share of the screen, the colour light and dark, and where it has faded.
    static let lights: [(x: CGFloat, y: CGFloat, light: UInt32, dark: UInt32, fade: CGFloat)] = [
        (0.85, 0.95, 0xFFC9A8, 0x5A3A4E, 0.40),
        (0.25, 0.78, 0x8BE6D4, 0x14585A, 0.45),
        (0.92, 0.38, 0xCDB2FF, 0x4A3591, 0.42),
        (0.12, 0.08, 0x8EC2FF, 0x24479A, 0.45),
    ]

    var body: some View {
        let dark = scheme == .dark
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Color(UIColor(hex: dark ? 0x0E1220 : 0xE4EAF6))
                ForEach(0..<Self.lights.count, id: \.self) { index in
                    let light = Self.lights[index]
                    let center = CGPoint(x: w * light.x, y: h * light.y)
                    // CSS "circle" sizes to the farthest corner.
                    let far = max(hypot(center.x, center.y), hypot(w - center.x, center.y),
                                  hypot(center.x, h - center.y), hypot(w - center.x, h - center.y))
                    let hex = dark ? light.dark : light.light
                    RadialGradient(colors: [Color(UIColor(hex: hex)), Color(UIColor(hex: hex, alpha: 0))],
                                   center: UnitPoint(x: light.x, y: light.y), startRadius: 0, endRadius: far * light.fade)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The G design's glass: Liquid Glass (iOS 26's `.glassEffect`) carrying the mockup's milky
/// white (42 % over a 24 pt blur), its bright rim, and its soft blue shadow. Dark derives from
/// it: a smoky glass, a faint rim, a deeper shadow.
struct GGlass<S: InsettableShape>: ViewModifier {
    var shape: S
    /// The mockup's white: 0.42 for controls and bubbles, 0.5 for the input bar, 0.55 for the ask card.
    var white: Double = 0.42
    /// The mockup's shadow: 0 6 18 (controls), 0 16 40 (the ask card).
    var shadowRadius: CGFloat = 9
    var shadowY: CGFloat = 6
    var shadowOpacity: Double = 0.10
    var interactive = false
    /// The shadow from the shape's outline (ShapeShadow) rather than from the whole glass
    /// view: for the transcript's bubbles and steps, which a long session has many of on
    /// screen while it scrolls. In light mode it draws the same (screenshots matched to
    /// within 8/255); in dark mode, whose shadow is deeper, the glass picked up a little
    /// more of it, and in a card with glass inside it tinted the inner glass, so those keep
    /// the view's shadow.
    var pathShadow = false
    /// The two rims drawn by Core Animation from the outline (GlassRims), not by SwiftUI: for
    /// glass that changes size as often as it's drawn (the reply streaming in on the iPhone).
    /// SwiftUI draws them again with everything under them, at a cost that grows with the
    /// shape: 11 ms a drawing at a few lines, 66 at a screen and a half (2026-11-11).
    var layerRims = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background {
                // Liquid Glass frosts on its own; half the mockup's white on top of it reads as the
                // mockup's milky 42 %.
                shape.fill(dark ? Color(UIColor(hex: 0x2A2F45, alpha: white * 0.8)) : Color.white.opacity(white * 0.5))
            }
            .overlay {
                if layerRims {
                    GlassRims(shape: shape, dark: dark)
                } else {
                    ZStack {
                        shape.strokeBorder(Color.white.opacity(dark ? 0.10 : 0.55), lineWidth: 1)
                        shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(dark ? 0.22 : 0.95), location: 0),
                                                                  .init(color: .clear, location: 0.18)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    }
                    .allowsHitTesting(false)
                }
            }
            .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            .modifier(GlassShadow(shape: shape, dark: dark, radius: shadowRadius, y: shadowY, opacity: shadowOpacity, path: pathShadow && !dark))
    }
}

/// GGlass's soft shadow: of the whole glass view, or (path) from the shape's outline by Core
/// Animation, under the glass, with no copy of the view off screen on each frame it moves.
private struct GlassShadow<S: Shape>: ViewModifier {
    var shape: S
    var dark: Bool
    var radius: CGFloat
    var y: CGFloat
    var opacity: Double
    var path: Bool

    func body(content: Content) -> some View {
        if path {
            content.background {
                ShapeShadow(shape: shape, color: dark ? UIColor(white: 0, alpha: opacity * 3.5) : UIColor(hex: 0x283C78, alpha: opacity),
                            radius: radius, y: y)
            }
        } else {
            content.shadow(color: dark ? .black.opacity(opacity * 3.5) : Color(UIColor(hex: 0x283C78, alpha: opacity)), radius: radius, y: y)
        }
    }
}

/// A shape's shadow alone (nothing drawn in the shape): Core Animation draws it from the
/// shape's path, with no copy of the view off screen.
struct ShapeShadow<S: Shape>: UIViewRepresentable {
    var shape: S
    var color: UIColor
    var radius: CGFloat
    var y: CGFloat

    func makeUIView(context: Context) -> ShadowView {
        let view = ShadowView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.layer.shadowOpacity = 1
        return view
    }

    func updateUIView(_ view: ShadowView, context: Context) {
        view.layer.shadowColor = color.cgColor
        view.layer.shadowRadius = radius
        view.layer.shadowOffset = CGSize(width: 0, height: y)
        let shape = shape
        view.outline = { shape.path(in: $0).cgPath }
    }

    final class ShadowView: UIView {
        var outline: ((CGRect) -> CGPath)? {
            didSet { setNeedsLayout() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            layer.shadowPath = outline?(bounds)
        }
    }
}

/// GGlass's two rims (a white line just inside the outline, and a brighter one that fades out
/// down the first 18 % of the shape) drawn by Core Animation from the outline: a shape that grows
/// costs the main thread a new path, not a new drawing of the rims.
struct GlassRims<S: InsettableShape>: UIViewRepresentable {
    var shape: S
    var dark: Bool

    func makeUIView(context: Context) -> RimsView {
        let view = RimsView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: RimsView, context: Context) {
        BodyCount.tick("GlassRims")
        view.line.strokeColor = UIColor(white: 1, alpha: dark ? 0.10 : 0.55).cgColor
        view.top.colors = [UIColor(white: 1, alpha: dark ? 0.22 : 0.95).cgColor, UIColor(white: 1, alpha: 0).cgColor]
        let shape = shape
        // (strokeBorder: a 1 pt line just inside the outline.)
        view.outline = { shape.inset(by: 0.5).path(in: $0).cgPath }
    }

    final class RimsView: UIView {
        /// The white line, and the top's bright one: a gradient seen through the same line.
        let line = CAShapeLayer()
        let top = CAGradientLayer()
        private let topLine = CAShapeLayer()
        var outline: ((CGRect) -> CGPath)? {
            didSet { setNeedsLayout() }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            for stroke in [line, topLine] {
                stroke.fillColor = nil
                stroke.lineWidth = 1
            }
            topLine.strokeColor = UIColor.black.cgColor
            top.mask = topLine
            top.locations = [0, 0.18]
            top.startPoint = CGPoint(x: 0.5, y: 0)
            top.endPoint = CGPoint(x: 0.5, y: 1)
            layer.addSublayer(line)
            layer.addSublayer(top)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            // (At once, as the shape it rims: a layer's own changes would animate.)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let path = outline?(bounds)
            line.frame = bounds
            line.path = path
            top.frame = bounds
            topLine.frame = bounds
            topLine.path = path
            CATransaction.commit()
        }
    }
}

extension View {
    /// The G design's glass in a shape (see GGlass).
    func gGlass<S: InsettableShape>(_ shape: S, white: Double = 0.42, shadowRadius: CGFloat = 9, shadowY: CGFloat = 6,
                                    shadowOpacity: Double = 0.10, interactive: Bool = false, pathShadow: Bool = false,
                                    layerRims: Bool = false) -> some View {
        modifier(GGlass(shape: shape, white: white, shadowRadius: shadowRadius, shadowY: shadowY,
                        shadowOpacity: shadowOpacity, interactive: interactive, pathShadow: pathShadow, layerRims: layerRims))
    }
}

/// One word for where a session is, and its colour (G1's title pill, G2's drawer rows).
enum GStatus {
    /// A session whose messages wait (the weekly stop on its Claude account, a spending cap).
    static let heldWord = "On hold"

    /// The title pill: "Working", "Needs your OK", "Done".
    static func word(_ status: CodeStatus) -> String {
        switch status {
        case .working: "Working"
        case .needsYou: "Needs your OK"
        case .done: "Done"
        case .failed: "Failed"
        // Not "Waiting": that read as "waiting on you" (owner, TestFlight 2). A session at
        // rest is just resting; orange "Needs your OK" is the only word that wants the owner.
        case .idle, .resting: "Resting"
        case .unknown: "Session"
        }
    }

    /// Whether a status is worth a dot or spinner in the drawer: one at rest gets none.
    static func showsIndicator(_ status: CodeStatus) -> Bool {
        switch status {
        case .working, .needsYou, .done, .failed: true
        default: false
        }
    }

    /// A resting session's quiet line in the drawer: when it last did something ("Resting ·
    /// 2 hr. ago"), or just "Resting".
    static func restingLine(_ updatedAt: Date?, now: Date = Date()) -> String {
        guard let updatedAt else { return "Resting" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return "Resting · " + formatter.localizedString(for: min(updatedAt, now), relativeTo: now)
    }

    /// The drawer: "Working…", "Needs your OK", "Done · ready to review".
    static func drawerWord(_ status: CodeStatus) -> String {
        switch status {
        case .working: "Working…"
        case .done: "Done · ready to review"
        default: word(status)
        }
    }

    /// The word's ink (orange-brown, blue, green, red; grey otherwise).
    static func ink(_ status: CodeStatus) -> Color {
        switch status {
        case .working: EdenTheme.accent
        case .needsYou: Color(light: 0x902500, dark: 0xFFB441)
        case .done: EdenTheme.checkGreen
        case .failed: EdenTheme.failInk
        default: EdenTheme.muted
        }
    }
}

/// The navy tile with the Eden mark (G2's Mac, G3's hero).
struct EdenMarkTile: View {
    var size: CGFloat
    var mark: CGFloat
    var radius: CGFloat
    var line: CGFloat

    var body: some View {
        EdenMark()
            .stroke(.white, style: StrokeStyle(lineWidth: line, lineJoin: .round))
            .frame(width: mark, height: mark)
            .frame(width: size, height: size)
            .background(Color(light: 0x0E2747, dark: 0x1D3C66), in: .rect(cornerRadius: radius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A 14 pt ring turning (the mockups' "working" spinner): three quarters of a circle, 2 pt,
/// turning from 45° to 360° every 0.9 s. Core Animation turns it in the render server, as
/// UIKit's own spinners do; a SwiftUI repeatForever animation ran on the main thread on
/// every frame for as long as a session worked.
struct Spinner: View {
    var size: CGFloat = 14

    var body: some View {
        SpinnerRing(diameter: size - 2)
            .frame(width: size - 2, height: size - 2)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct SpinnerRing: UIViewRepresentable {
    var diameter: CGFloat

    func makeUIView(context: Context) -> SpinnerRingView { SpinnerRingView() }

    func updateUIView(_ view: SpinnerRingView, context: Context) {
        view.diameter = diameter
    }
}

final class SpinnerRingView: UIView {
    private let ring = CAShapeLayer()
    var diameter: CGFloat = 12 {
        didSet { if diameter != oldValue { setNeedsLayout() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        ring.fillColor = nil
        ring.lineWidth = 2
        ring.lineCap = .butt
        layer.addSublayer(ring)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: SpinnerRingView, _: UITraitCollection) in
            view.colour()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = diameter
        ring.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        ring.position = CGPoint(x: bounds.midX, y: bounds.midY)
        ring.contentsScale = window?.screen.scale ?? traitCollection.displayScale
        // SwiftUI's Circle().trim(from: 0, to: 0.75): from 3 o'clock, clockwise, three quarters.
        let radius = side / 2
        ring.path = UIBezierPath(arcCenter: CGPoint(x: radius, y: radius), radius: radius,
                                 startAngle: 0, endAngle: .pi * 1.5, clockwise: true).cgPath
        colour()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { turn() }
    }

    private func colour() {
        ring.strokeColor = UIColor(hex: traitCollection.userInterfaceStyle == .dark ? 0x0A84FF : 0x007AFF).cgColor
    }

    private func turn() {
        guard ring.animation(forKey: "turn") == nil else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = CGFloat.pi / 4
        turn.toValue = CGFloat.pi * 2
        turn.duration = 0.9
        turn.repeatCount = .infinity
        turn.timingFunction = CAMediaTimingFunction(name: .linear)
        turn.isRemovedOnCompletion = false
        ring.add(turn, forKey: "turn")
    }
}

/// A grouped surface: the mockups' white glass card (18–20 pt corners, a bright rim).
struct EdenGlassCard: ViewModifier {
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .background(EdenTheme.card, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(EdenTheme.cardRim, lineWidth: 1))
    }
}

extension View {
    func edenCard(radius: CGFloat = 18) -> some View { modifier(EdenGlassCard(radius: radius)) }
}

/// The frosted band behind a floating bar (a session's ☰ · title · ✎, the input bar): what
/// scrolls under it blurs and fades instead of colliding with the controls, and the top one
/// reaches up behind the clock and the Dynamic Island. Clear at its inner edge, so the
/// wallpaper still reads as one piece.
struct GBarScrim: View {
    var edge: VerticalEdge

    var body: some View {
        Rectangle()
            .fill(.thinMaterial)
            .mask {
                LinearGradient(stops: edge == .top
                               ? [.init(color: .black, location: 0), .init(color: .black, location: 0.78), .init(color: .clear, location: 1)]
                               : [.init(color: .clear, location: 0), .init(color: .black, location: 0.38), .init(color: .black, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .padding(edge == .top ? .bottom : .top, -16)
            .ignoresSafeArea(.container, edges: edge == .top ? .top : .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A frosted band behind the clock and the Dynamic Island for a screen whose content
    /// scrolls up under them (Changes, pairing): it blurs instead of colliding with the clock.
    func statusBarScrim() -> some View {
        overlay(alignment: .top) {
            GBarScrim(edge: .top).frame(height: 0)
        }
    }
}

extension Font {
    /// The design's sizes (the mockups' points at the default text size), scaled with the
    /// owner's text size, as Apple's text styles scale: the phone's Dynamic Type setting and
    /// Settings' Text size on top of it (EdenType). RootView redraws the app when either changes.
    static func eden(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: EdenType.scaled(size), weight: weight, design: design)
    }
}

extension View {
    /// Settings' text size on what's presented over the app (a sheet, a popover, the
    /// terminal): RootView's .dynamicTypeSize doesn't reach UIKit's presentations, so
    /// Settings stayed at the device's size as its own slider moved. Observed: it follows.
    func edenTextSize() -> some View { modifier(EdenTextSize()) }
}

private struct EdenTextSize: ViewModifier {
    func body(content: Content) -> some View { content.dynamicTypeSize(EdenType.shown.drawn) }
}

/// The text size the app draws at: the phone's Dynamic Type setting, every size up to AX5,
/// moved by the steps chosen in Settings › Text size (none by default: the phone's own size).
/// RootView applies it (.dynamicTypeSize) to the whole app, and Font.eden scales by it.
/// (UIFontMetrics on its own reads the phone's setting, not the app's, so Font.eden asks here.)
enum EdenType {
    /// Every text size, smallest to largest (xSmall … AX5).
    static let sizes: [DynamicTypeSize] = DynamicTypeSize.allCases
    /// Where Settings' steps are kept.
    static let stepsKey = "edencode.textSteps"

    /// The device's own text size and the one drawn, as RootView last set them. Observed:
    /// a screen whose words use Font.eden draws again when the size changes, Settings' slider
    /// included, without rebuilding the app around an open sheet.
    @Observable final class Shown {
        var system: DynamicTypeSize = .large
        var drawn: DynamicTypeSize = .large
    }
    static let shown = Shown()

    /// RootView's: the device's size and Settings' steps, kept for Font.eden; the size drawn.
    @discardableResult
    static func show(system: DynamicTypeSize, steps: Int) -> DynamicTypeSize {
        let drawn = drawn(system: system, steps: steps)
        if shown.system != system { shown.system = system }
        if shown.drawn != drawn { shown.drawn = drawn }
        return drawn
    }

    /// The device's own text size: iOS's setting (or the launch's
    /// -UIPreferredContentSizeCategoryName), whatever the app's windows were told.
    @MainActor static func deviceSize() -> DynamicTypeSize {
        DynamicTypeSize(UIApplication.shared.preferredContentSizeCategory) ?? .large
    }

    /// The phone's size moved by `steps`, no smaller than xSmall nor larger than AX5.
    static func drawn(system: DynamicTypeSize, steps: Int) -> DynamicTypeSize {
        let at = sizes.firstIndex(of: system) ?? sizes.firstIndex(of: .large)!
        return sizes[min(max(at + steps, 0), sizes.count - 1)]
    }

    /// The steps Settings' slider can take from the phone's size: down to xSmall, up to AX5.
    static func stepRange(system: DynamicTypeSize) -> ClosedRange<Int> {
        let at = sizes.firstIndex(of: system) ?? sizes.firstIndex(of: .large)!
        return -at...(sizes.count - 1 - at)
    }

    /// `steps` within what the slider can take at `system` (the device's size may have moved
    /// since they were chosen).
    static func steps(_ steps: Int, within system: DynamicTypeSize) -> Int {
        let range = stepRange(system: system)
        return min(max(steps, range.lowerBound), range.upperBound)
    }

    /// Settings' words for the steps chosen ("iPhone" or "iPad").
    static func stepsSaid(_ steps: Int, device: String = "iPhone") -> String {
        switch steps {
        case 0: "This \(device)’s size"
        case 1: "1 step larger"
        case -1: "1 step smaller"
        case let n where n > 1: "\(n) steps larger"
        default: "\(-steps) steps smaller"
        }
    }

    /// `points` at the size the app draws at.
    static func scaled(_ points: CGFloat) -> CGFloat {
        scaled(points, at: UIContentSizeCategory(shown.drawn))
    }

    /// The same at a given text size (the tests, the capped bars).
    static func scaled(_ points: CGFloat, at size: UIContentSizeCategory) -> CGFloat {
        UIFontMetrics.default.scaledValue(for: points, compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
    }
}
