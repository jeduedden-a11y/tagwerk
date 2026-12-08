import SwiftUI
import UIKit
import TagwerkCore

let germanLocale = Locale(identifier: "de_DE")

extension Color {
    init(rgb: RGB) {
        self.init(.sRGB, red: rgb.r / 255, green: rgb.g / 255, blue: rgb.b / 255, opacity: 1)
    }

    init(hex: String) {
        if let rgb = RGB(hex: hex) {
            self.init(rgb: rgb)
        } else {
            self.init(.sRGB, red: 0.56, green: 0.56, blue: 0.58, opacity: 1)
        }
    }

    /// The colour scale of the rating chart in the vault.
    static func rating(_ value: Double?) -> Color {
        guard let value else { return Color(.sRGB, red: 0.55, green: 0.57, blue: 0.62, opacity: 1) }
        return Color(rgb: RatingScale.color(for: value))
    }

    static func habitScore(_ score: Double) -> Color { Color(rgb: RatingScale.color(forScore: score)) }

    /// The score colour for text and thin strokes: lighter on dark backgrounds, darker on light ones, so it stays readable.
    static func habitScoreText(_ score: Double) -> Color {
        let c = RatingScale.color(forScore: score)
        return Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            func channel(_ v: Double) -> CGFloat {
                CGFloat(dark ? (v + (255 - v) * 0.28) / 255 : v * 0.72 / 255)
            }
            return UIColor(red: channel(c.r), green: channel(c.g), blue: channel(c.b), alpha: 1)
        })
    }
}

enum Format {
    /// "7,4"
    static func rating(_ v: Double?) -> String {
        guard let v else { return "–" }
        return RatingScale.format(v).replacingOccurrences(of: ".", with: ",")
    }

    static func decimal(_ s: String?) -> String {
        (s ?? "").replacingOccurrences(of: ".", with: ",")
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "noch nie" }
        if abs(date.timeIntervalSinceNow) < 60 { return "gerade eben" }
        return date.formatted(.relative(presentation: .named).locale(germanLocale))
    }

    /// "07:05"
    static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(germanLocale))
    }

    /// "07:05" today, "gestern 21:40", "Sa 18:02" before that.
    static func moment(_ date: Date, relativeTo now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return clock(date) }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: yesterday) {
            return "gestern \(clock(date))"
        }
        return date.formatted(.dateTime.weekday(.abbreviated).locale(germanLocale)) + " " + clock(date)
    }

    static func iso(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    /// "Do, 12. November"
    static func dayTitle(_ key: String) -> String {
        guard let d = DayKey.date(key) else { return key }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.wide).locale(germanLocale))
    }

    static func when(date: String, start: String?, end: String?, allDay: Bool) -> String {
        let day = dayTitle(date)
        if allDay || start == nil { return "\(day) · ganztägig" }
        if let start, let end { return "\(day) · \(start)–\(end)" }
        return "\(day) · \(start ?? "")"
    }

    static func due(_ key: String, today: String) -> String {
        guard let d = DayKey.distance(from: today, to: key) else { return key }
        switch d {
        case 0: return "heute"
        case 1: return "morgen"
        case 2: return "übermorgen"
        case 3...6: return "in \(d) Tagen"
        case -1: return "seit gestern überfällig"
        case ..<(-1): return "seit \(-d) Tagen überfällig"
        default: return dayTitle(key)
        }
    }
}

/// Content-layer surface: standard material, never Liquid Glass (HIG, Materials).
struct CardSurface: ViewModifier {
    var padding: CGFloat = 16
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: .rect(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.10 : 0.05), lineWidth: 0.5)
            }
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardSurface(padding: padding)) }

    /// Keeps pages readable on the iPad: one centred column instead of full width.
    func readableColumn(_ maxWidth: CGFloat = 760) -> some View {
        frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
    }
}

/// Slight press-down for custom tappable tiles.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

/// The day's colour as a quiet wash behind the content: the rating scale of the vault.
struct DayBackground: View {
    var tint: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let strong = scheme == .dark ? 0.50 : 0.30
        let soft = scheme == .dark ? 0.26 : 0.16
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.55, 0], [1, 0],
                    [0, 0.42], [0.62, 0.36], [1, 0.48],
                    [0, 1], [0.5, 1], [1, 1],
                ],
                colors: [
                    tint.opacity(strong), tint.opacity(soft), tint.opacity(strong * 0.8),
                    tint.opacity(soft * 0.7), .clear, tint.opacity(soft * 0.6),
                    .clear, .clear, .clear,
                ]
            )
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: tint)
    }
}

struct SectionLabel: View {
    var title: String
    var systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
            .foregroundStyle(.primary)
    }
}

/// The card heading of the Bilanz, used across the app: symbol and title, a detail on the right,
/// and below it one plain sentence that says what the card shows.
struct CardHeader<Trailing: View>: View {
    var title: String
    var systemImage: String
    var insight: String?
    var trailing: Trailing

    init(_ title: String, systemImage: String, insight: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.systemImage = systemImage
        self.insight = insight
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionLabel(title: title, systemImage: systemImage)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                trailing
            }
            if let insight, !insight.isEmpty {
                Paragraph(text: insight)
            }
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(_ title: String, systemImage: String, insight: String? = nil) {
        self.init(title, systemImage: systemImage, insight: insight) { EmptyView() }
    }
}

/// A wrapped paragraph drawn by UIKit, always complete. SwiftUI's Text sized a sentence whose line sat right
/// on the edge one line shorter than it then drew it, and cut it off with "…" (the Bilanz on the iPhone,
/// with fixedSize, without line limit); UILabel measures and draws with the same layout.
struct Paragraph: UIViewRepresentable {
    var text: String
    var style: UIFont.TextStyle = .subheadline
    var color: UIColor = .secondaryLabel

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.font = .preferredFont(forTextStyle: style)
        label.textColor = color
        label.text = text
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView label: UILabel, context: Context) -> CGSize? {
        // No width or an endless one: the sentence on one line, as wide as it is.
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let fitting = label.sizeThatFits(CGSize(width: width ?? .greatestFiniteMagnitude,
                                                height: .greatestFiniteMagnitude))
        return CGSize(width: width ?? ceil(fitting.width), height: ceil(fitting.height))
    }
}

/// Places views side by side like words in a sentence and starts a new line when the next one no longer fits.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(sizes(of: subviews), width: proposal.width ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let measured = sizes(of: subviews)
        var y = bounds.minY
        for line in arrange(measured, width: bounds.width) {
            var x = bounds.minX
            for index in line.items {
                let size = measured[index]
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func sizes(of subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(.unspecified) }
    }

    private func arrange(_ sizes: [CGSize], width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for (index, size) in sizes.enumerated() {
            let needed = line.items.isEmpty ? size.width : line.width + spacing + size.width
            if needed > width, !line.items.isEmpty {
                lines.append(line)
                line = Line(items: [index], width: size.width, height: size.height)
            } else {
                line.items.append(index)
                line.width = needed
                line.height = max(line.height, size.height)
            }
        }
        if !line.items.isEmpty { lines.append(line) }
        return lines
    }
}

/// A score of the Habits Overview as a small tinted capsule: "+1,5".
struct ScoreChip: View {
    var score: Double

    var body: some View {
        Text(Balance.format(score))
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Color.habitScoreText(score))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.habitScore(score).opacity(0.2), in: .capsule)
            .contentTransition(.numericText(value: score))
    }
}

/// Short feedback at the edge of the screen; with "Widerrufen" when the action can be taken back.
struct ToastView: View {
    @Environment(Store.self) private var store
    var edge: Edge = .top

    var body: some View {
        Group {
            if let undo = store.undo {
                HStack(spacing: 14) {
                    Text(undo.message)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Button("Widerrufen") { store.performUndo() }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                }
                .padding(.leading, 18)
                .padding(.trailing, 14)
                .padding(.vertical, 11)
                .glassEffect(.regular.interactive(), in: .capsule)
                .id(undo.id)
            } else if let message = store.toast {
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .padding(edge == .top ? .top : .bottom, 8)
        .padding(.horizontal, 16)
        .transition(.move(edge: edge).combined(with: .opacity))
    }
}

/// One colour language for states across the app: green means on track, orange a deviation worth a look,
/// red only what is overdue or failed. System colours, so they follow dark mode and increased contrast.
extension Color {
    static let onTrack = Color.green
    static let offTrack = Color.orange
    static let overdue = Color.red
}

/// One figure in a row of figures: what it is, the value and a short detail.
struct StatColumn: View {
    var title: String
    var value: String
    var detail: String? = nil
    var tint: Color = .primary
    /// A change in the detail line, coloured by the goal (green towards it, orange away).
    var detailTint: Color = .secondary

    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let detail {
                Text(detail)
                    .font(detailTint == Color.secondary ? Font.caption2 : Font.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(detailTint)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The moment a goal is reached: a short bounce and the success haptic, each time it turns true on the same day.
/// Switching to a day that was already done stays quiet; with Reduce Motion only the haptic remains.
struct GoalReachedEffect: ViewModifier {
    var reached: Bool
    var id: String
    @State private var bursts = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Key: Equatable {
        var id: String
        var reached: Bool
    }

    func body(content: Content) -> some View {
        content
            .phaseAnimator(reduceMotion ? [1.0] : [1.0, 1.08, 1.0], trigger: bursts) { view, scale in
                view.scaleEffect(scale)
            } animation: { _ in
                .spring(response: 0.28, dampingFraction: 0.55)
            }
            .onChange(of: Key(id: id, reached: reached)) { old, new in
                if old.id == new.id, new.reached, !old.reached { bursts += 1 }
            }
            .sensoryFeedback(.success, trigger: bursts)
    }
}

extension View {
    func goalReached(_ reached: Bool, id: String = "") -> some View {
        modifier(GoalReachedEffect(reached: reached, id: id))
    }
}
