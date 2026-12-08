import SwiftUI
import UIKit

// MARK: - The two app icons

/// The icon on the Home Screen: the Bilanz-Rose (primary) or the Tagesbogen (alternate icon set).
enum AppIconChoice: String, CaseIterable, Identifiable {
    case rose, bogen

    var id: String { rawValue }

    var title: String { self == .rose ? "Bilanz-Rose" : "Tagesbogen" }

    /// Name of the alternate icon set in the asset catalog; nil is the primary icon.
    var iconName: String? { self == .rose ? nil : "AppIconTagesbogen" }

    /// Where the logo animation comes to rest: the open rose, or the sun over the horizon.
    var progress: Double { self == .rose ? 1 : LogoGeometry.sunrise }

    @MainActor
    static var current: AppIconChoice {
        UIApplication.shared.alternateIconName == AppIconChoice.bogen.iconName ? .bogen : .rose
    }

    /// Switches the Home Screen icon; iOS tells the person about the change itself.
    @MainActor
    static func apply(_ choice: AppIconChoice) async -> Bool {
        guard UIApplication.shared.supportsAlternateIcons else { return false }
        guard UIApplication.shared.alternateIconName != choice.iconName else { return true }
        do {
            try await UIApplication.shared.setAlternateIconName(choice.iconName)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Geometry shared by the icons and the animation

/// One drawing for both icons. At progress 0 the horizon is empty, at `sunrise` the half rose stands over it
/// as the Tagesbogen, at 1 the fan has opened into the Bilanz-Rose. Coordinates in a 1024 square;
/// scripts/make_icons.py draws the icon files from the same numbers.
enum LogoGeometry {
    static let sunrise = 0.35
    /// Petals from left to right over the horizon; in the rose they run clockwise from ten o'clock.
    static let opacities: [Double] = [0.72, 0.95, 0.62, 0.8, 0.5]
    static let sunRadii: [Double] = [296, 340, 378, 340, 296]
    static let roseRadii: [Double] = [306, 380, 322, 290, 346]

    static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    static func easeInOut(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }

    /// 0 … 1 while the sun rises.
    static func rise(_ p: Double) -> Double { easeOut(clamp(p / sunrise)) }
    /// 0 … 1 while the fan opens into the rose.
    static func unfold(_ p: Double) -> Double { easeInOut(clamp((p - sunrise) / (1 - sunrise))) }

    static func center(_ p: Double) -> CGPoint {
        let y = p < sunrise ? lerp(1180, 704, rise(p)) : lerp(704, 548, unfold(p))
        return CGPoint(x: 512, y: y)
    }

    /// Petal `k`: its edges in radians (0 points right, angles grow clockwise on screen), its radius and corner radius.
    static func petal(_ k: Int, _ p: Double) -> (start: Double, end: Double, radius: Double, corner: Double) {
        let u = unfold(p)
        let mid = -162 + (36 + 36 * u) * Double(k)
        let half = lerp(14.5, 31, u)
        let radius = lerp(sunRadii[k], roseRadii[k], u)
        return ((mid - half) * Double.pi / 180, (mid + half) * Double.pi / 180, radius, lerp(18, 20, u))
    }

    static func hub(_ p: Double) -> Double { lerp(96, 94, unfold(p)) }
    /// The ground sinks out of the picture while the rose opens.
    static func horizon(_ p: Double) -> Double { lerp(704, 1110, unfold(p)) }
    /// The faint target circle behind the open rose.
    static func disc(_ p: Double) -> Double { 300 * unfold(p) }
}

struct LogoPalette {
    var top: Color
    var bottom: Color
    var ground: Color
    var petal: Color
    var hub: Color

    /// Amber tones on warm black, the look of the tinted icon.
    static let standard = LogoPalette(
        top: Color(red: 0.165, green: 0.122, blue: 0.078),
        bottom: Color(red: 0.055, green: 0.039, blue: 0.024),
        ground: Color(red: 0.039, green: 0.027, blue: 0.016),
        petal: Color(red: 0.941, green: 0.706, blue: 0.361),
        hub: Color(red: 0.984, green: 0.827, blue: 0.553)
    )
}

// MARK: - Shapes

private func logoScale(_ rect: CGRect) -> Double { Double(min(rect.width, rect.height)) / 1024 }

struct LogoPetal: Shape {
    var index: Int
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let s = logoScale(rect)
        guard s > 0 else { return Path() }
        let c = LogoGeometry.center(progress)
        let g = LogoGeometry.petal(index, progress)
        let ox = Double(rect.minX) + Double(c.x) * s
        let oy = Double(rect.minY) + Double(c.y) * s
        let radius = g.radius * s
        let corner = g.corner * s
        let reach = radius - corner
        // Rounded outer corners: circles that touch the rim and the side. The tip at the centre hides under the hub.
        let delta = asin(corner / reach)
        func point(_ angle: Double, _ r: Double) -> CGPoint {
            CGPoint(x: ox + r * cos(angle), y: oy + r * sin(angle))
        }
        var p = Path()
        p.move(to: point(0, 0))
        p.addArc(center: point(g.start + delta, reach), radius: CGFloat(corner),
                 startAngle: .radians(g.start - Double.pi / 2), endAngle: .radians(g.start + delta), clockwise: false)
        p.addArc(center: point(0, 0), radius: CGFloat(radius),
                 startAngle: .radians(g.start + delta), endAngle: .radians(g.end - delta), clockwise: false)
        p.addArc(center: point(g.end - delta, reach), radius: CGFloat(corner),
                 startAngle: .radians(g.end - delta), endAngle: .radians(g.end + Double.pi / 2), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// A circle around the logo's centre: the hub, or the faint target circle.
struct LogoCircle: Shape {
    var progress: Double
    var isDisc = false

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let s = logoScale(rect)
        let c = LogoGeometry.center(progress)
        let r = (isDisc ? LogoGeometry.disc(progress) : LogoGeometry.hub(progress)) * s
        guard r > 0.5 else { return Path() }
        let x = Double(rect.minX) + Double(c.x) * s
        let y = Double(rect.minY) + Double(c.y) * s
        return Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
}

/// The ground below the horizon, or the bright line on it.
struct LogoGround: Shape {
    var progress: Double
    var isLine = false

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let s = logoScale(rect)
        let y = Double(rect.minY) + LogoGeometry.horizon(progress) * s
        if isLine {
            let bar = CGRect(x: Double(rect.minX) + 232 * s, y: y - 13 * s, width: 560 * s, height: 26 * s)
            return Path(roundedRect: bar, cornerRadius: CGFloat(13 * s))
        }
        return Path(CGRect(x: Double(rect.minX), y: y, width: Double(rect.width), height: max(0, Double(rect.maxY) - y)))
    }
}

// MARK: - The mark

/// The app icon as a view, drawn at any point of the sunrise.
struct LogoArtwork: View {
    var progress: Double
    var palette: LogoPalette = .standard

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let tile = RoundedRectangle(cornerRadius: side * 0.2237, style: .continuous)
            ZStack {
                tile.fill(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
                LogoCircle(progress: progress, isDisc: true)
                    .fill(palette.petal.opacity(0.08))
                ForEach(0..<5, id: \.self) { k in
                    LogoPetal(index: k, progress: progress)
                        .fill(palette.petal.opacity(LogoGeometry.opacities[k]))
                }
                LogoCircle(progress: progress)
                    .fill(palette.hub)
                LogoGround(progress: progress)
                    .fill(palette.ground)
                LogoGround(progress: progress, isLine: true)
                    .fill(palette.hub.opacity(0.9))
            }
            .frame(width: side, height: side)
            .clipShape(tile)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The logo with its animation: the sun rises over the horizon and opens into the Bilanz-Rose,
/// or stays the Tagesbogen. Plays once on appearing and again on `replay`; still with Reduce Motion.
struct TagwerkMark: View {
    var target: Double = 1
    var replay = 0
    @State private var progress: Double = 0
    @State private var started = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LogoArtwork(progress: progress)
            .onAppear {
                guard !started else { return }
                started = true
                play()
            }
            .onChange(of: replay) { _, _ in play() }
            .onChange(of: target) { _, t in
                if reduceMotion {
                    progress = t
                } else {
                    withAnimation(.smooth(duration: 1.2)) { progress = t }
                }
            }
    }

    private func play() {
        guard !reduceMotion else {
            progress = target
            return
        }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { progress = 0 }
        let duration = 0.8 + 1.8 * target
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.linear(duration: duration)) { progress = target }
        }
    }
}

// MARK: - Settings

/// The end of the settings: which icon is on the Home Screen, then the logo with the version.
struct AppIdentitySection: View {
    @Environment(Store.self) private var store
    @State private var choice: AppIconChoice = .rose
    @State private var replay = 0
    @State private var failed = false

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                ForEach(AppIconChoice.allCases) { c in
                    iconButton(c)
                }
            }
            .padding(.vertical, 6)
            .onAppear { choice = AppIconChoice.current }
            if failed {
                Text("Das Symbol ließ sich gerade nicht wechseln. Versuch es später noch einmal.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("App-Symbol")
        } footer: {
            Text("Beide passen sich an, wenn du den Home-Bildschirm dunkel oder getönt darstellst.")
        }
        Section {
            VStack(spacing: 8) {
                TagwerkMark(target: choice.progress, replay: replay)
                    .frame(width: 88, height: 88)
                    .overlay {
                        RoundedRectangle(cornerRadius: 88 * 0.2237, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    }
                    .onTapGesture { replay += 1 }
                    .accessibilityElement()
                    .accessibilityLabel("Tagwerk-Symbol")
                    .accessibilityHint("Spielt die Animation noch einmal ab")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { replay += 1 }
                Text("Tagwerk")
                    .font(.headline)
                Text("Version \(version)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
        }
    }

    private func iconButton(_ c: AppIconChoice) -> some View {
        let selected = c == choice
        return Button {
            guard c != choice else { return }
            let previous = choice
            withAnimation(.smooth) { choice = c }
            failed = false
            guard !store.isDemo else { return }
            Task {
                if !(await AppIconChoice.apply(c)) {
                    failed = true
                    withAnimation(.smooth) { choice = previous }
                }
            }
        } label: {
            VStack(spacing: 8) {
                LogoArtwork(progress: c.progress)
                    .frame(width: 64, height: 64)
                    .padding(4)
                    .overlay {
                        RoundedRectangle(cornerRadius: 72 * 0.2237, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 0.5)
                    }
                HStack(spacing: 4) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    Text(c.title)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Symbol \(c.title)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
