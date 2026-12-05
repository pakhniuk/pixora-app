import SwiftUI

extension Color {
    static let paper = Color(red: 0.953, green: 0.945, blue: 0.933)
    static let ink = Color(red: 0.098, green: 0.098, blue: 0.090)
    static let studioChip = Color(red: 0.884, green: 0.874, blue: 0.854)
    static let soft = Color(red: 0.913, green: 0.902, blue: 0.884)
    static let muted = Color(red: 0.34, green: 0.32, blue: 0.29)
    static let danger = Color(red: 0.57, green: 0.17, blue: 0.14)
    static let studioDark = Color(red: 0.145, green: 0.141, blue: 0.133)
    static let studioPanel = Color(red: 0.207, green: 0.201, blue: 0.184)
    static let studioMuted = Color(red: 0.83, green: 0.81, blue: 0.77)
    /// The one soft accent: the suggested choice. Sage text on sage keeps well over 4.5:1.
    static let sage = Color(red: 0.851, green: 0.875, blue: 0.804)
    static let sageInk = Color(red: 0.184, green: 0.227, blue: 0.133)
    /// Pale yellow for photos waiting in Ready to clear: noticed, not alarming. Its text keeps over 4.5:1.
    static let butter = Color(red: 0.984, green: 0.953, blue: 0.851)
    static let butterInk = Color(red: 0.310, green: 0.227, blue: 0.024)
    static let butterMuted = Color(red: 0.400, green: 0.310, blue: 0.075)
    /// Pale blue with its ink: the offer of notifications about new photos.
    static let sky = Color(red: 0.878, green: 0.918, blue: 0.961)
    static let skyInk = Color(red: 0.098, green: 0.212, blue: 0.361)
    /// Pale lilac with its ink: the beta's request for usage numbers.
    static let lilac = Color(red: 0.925, green: 0.906, blue: 0.965)
    static let lilacInk = Color(red: 0.282, green: 0.188, blue: 0.420)
}

struct PrimaryButton: ButtonStyle {
    var destructive = false
    var onDark = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                destructive ? Color.danger : onDark ? .paper : .ink,
                in: RoundedRectangle(cornerRadius: 24)
            )
            .foregroundStyle(onDark && !destructive ? Color.ink : .paper)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct StudioPillButton: ButtonStyle {
    var onDark = false
    /// Dark on the light library: a small action that should stand out from the grey ones.
    var prominent = false
    /// Sage: the suggested action beside a grey one, without another black button.
    var suggested = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .tapTarget(width: 44)
            .foregroundStyle(onDark || prominent ? Color.paper : suggested ? .sageInk : .ink)
            .background(
                prominent ? Color.ink : suggested ? .sage : onDark ? Color.studioPanel : .studioChip, in: Capsule()
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct StudioQueueButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let count: Int
    var onDark = false
    let identifier: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            // The count sits beside the tray rather than in a badge, so it grows with the text size.
            HStack(spacing: 6) {
                // The tray bounces when photos arrive, so it is clear where a decision went.
                Image(systemName: "tray").symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : count)
                if count > 0 {
                    Text(count.formatted()).font(.subheadline.monospacedDigit().weight(.semibold))
                        .contentTransition(.numericText(value: Double(count)))
                        .transition(.opacity.combined(with: .scale))
                }
            }
            .padding(.horizontal, count > 0 ? 14 : 0)
            .animation(reduceMotion ? nil : .studioSpring, value: count)
            .tapTarget(width: 44)
            .background(onDark ? Color.studioPanel : .studioChip, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ready to clear")
        .accessibilityValue("\(count) \(count == 1 ? "photo" : "photos")")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier)
    }
}

/// Two or more lists as a segmented control: the selected tab is a dark pill that slides
/// across a grey track, so it reads as a switch at a glance and never sits next to the
/// progress bar below as a second line.
struct StudioTabs<Tab: Hashable>: View {
    let tabs: [(tab: Tab, title: String, count: Int, id: String)]
    @Binding var selection: Tab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs, id: \.tab) { item in
                let selected = item.tab == selection
                Button {
                    withAnimation(reduceMotion ? nil : .studioSpring) { selection = item.tab }
                } label: {
                    HStack(spacing: 6) {
                        Text(item.title)
                        Text(item.count.formatted())
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(item.count)))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? Color.paper : .ink)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background {
                        if selected {
                            Capsule().fill(Color.ink).matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.title) \(item.count)")
                .accessibilityIdentifier(item.id)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(4)
        .background(Color.studioChip, in: Capsule())
    }
}

/// A small coloured offer on Home: an icon, one line of title, a short sentence and two small
/// actions, so it asks without taking over the screen.
struct StudioOfferCard: View {
    let symbol: String
    let title: String
    let text: String
    let accept: String
    let acceptID: String
    let background: Color
    let ink: Color
    var note: String?
    let onAccept: () -> Void
    let onDecline: () -> Void
    let declineID: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline)
                .frame(width: 32, height: 32)
                .background(ink.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.caption)
                if let note {
                    Text(note).font(.caption.weight(.medium)).accessibilityIdentifier("alerts-blocked")
                }
                HStack(spacing: 6) {
                    Button(accept, action: onAccept)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(background)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 32)
                        .background(ink, in: Capsule())
                        .tapTarget(width: 44)
                        .accessibilityIdentifier(acceptID)
                    Button("Not now", action: onDecline)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .tapTarget(width: 44)
                        .accessibilityIdentifier(declineID)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 4)
        .background(background, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
    }
}

/// A thin bar for how much of a list is done.
struct StudioProgress: View {
    let fraction: Double

    var body: some View {
        Capsule().fill(Color.studioChip).frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(Color.ink).frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .animation(.studioSpring, value: fraction)
            .accessibilityHidden(true)
    }
}

struct StudioHeading: View {
    let title: String
    let size: CGFloat

    init(_ title: String, size: CGFloat = 42) {
        self.title = title
        self.size = size
    }

    var body: some View {
        Text(title)
            .scaledFont(size, weight: .semibold)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

struct StudioState: View {
    let symbol: String
    let title: String
    var detail: String? = nil
    var onDark = false
    var titleID: String? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .frame(width: 56, height: 56)
                .background(onDark ? Color.studioPanel : .studioChip, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityHidden(true)
            if let titleID {
                StudioHeading(title, size: 30).accessibilityIdentifier(titleID)
            } else {
                StudioHeading(title, size: 30)
            }
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(onDark ? Color.studioMuted : .muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

struct StudioWordmark: View {
    @ScaledMetric(relativeTo: .subheadline) private var dotDiameter: CGFloat = 5.6
    var identifier = "studio-wordmark"

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Circle().fill(Color.ink).frame(width: dotDiameter, height: dotDiameter)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.bottom] }
                .accessibilityHidden(true)
            Text("PIXORA")
                .scaledFont(16, weight: .bold, relativeTo: .subheadline)
                .tracking(1.15)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Pixora")
                .accessibilityIdentifier(identifier)
        }
        .foregroundStyle(Color.ink)
    }
}

struct StudioSamplePhoto: View {
    let name: String

    private static let samples: [String: UIImage] = ["studio-cat-1", "studio-cat-2", "studio-cat-3", "forest"]
        .reduce(into: [:]) { images, name in
            guard let path = Bundle.main.path(forResource: name, ofType: "jpg") else { return }
            images[name] = UIImage(contentsOfFile: path)
        }

    var body: some View {
        if let image = Self.samples[name] {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Color.studioChip
        }
    }
}

/// Pixora's icons follow one rule: SF Symbols in outline, at regular weight, whatever the weight
/// of the text beside them. A filled glyph only marks a state (kept, selected, favorite).
struct StudioLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.fontWeight(.regular)
            configuration.title
        }
    }
}

extension Image {
    /// The small round mark on a photo's corner: suggested, kept, favorite or edited. One size and
    /// weight everywhere; on dark screens it turns light.
    func studioBadge(onDark: Bool = false) -> some View {
        font(.caption2.weight(.semibold))
            .foregroundStyle(onDark ? Color.ink : Color.paper)
            .frame(minWidth: 20, minHeight: 20)
            .background(onDark ? Color.paper : Color.ink, in: Circle())
            .padding(4)
            .accessibilityHidden(true)
    }

    /// The light chevron at the end of a row that opens another screen.
    func studioChevron() -> some View {
        font(.footnote).foregroundStyle(Color.muted).accessibilityHidden(true)
    }
}

struct StudioCover<Content: View>: View {
    let height: CGFloat
    var radius: CGFloat = 22
    @ViewBuilder var content: () -> Content

    var body: some View {
        Color.soft
            .overlay { content() }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

/// The scan screen: an abstract constellation of tiles that find their families and gather into
/// groups, and a count that glides up below. It shows no real photos; it only says that photos
/// are being read and sorted. With Reduce Motion it holds still.
struct StudioScanCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let activity: String
    let progress: ScanProgress?
    let isPausing: Bool
    let pause: () -> Void
    /// What the counter shows: a stepped copy of `progress`, updated at most once a second.
    @State private var shown: ScanProgress?
    /// The newest progress, read by the once-a-second update.
    @State private var latest: ScanProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Constellation()
            counter
            Text(stage).font(.subheadline).foregroundStyle(Color.studioMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("studio-scan-activity")
            Text(
                progress?.downloading == true
                    ? "iCloud downloads can take a while. Pause to review the photos already read and continue later."
                    : "Keep Pixora open while it scans. If it closes, the next scan continues where it stopped."
            )
            .font(.caption).foregroundStyle(Color.studioMuted)
            .fixedSize(horizontal: false, vertical: true)
            Button(action: pause) {
                Label("Pause", systemImage: "pause")
            }
            .buttonStyle(PrimaryButton(onDark: true))
            .disabled(isPausing).accessibilityIdentifier("pause-scan")
            .accessibilityHint("Sorts the photos already read. Continue to scan the rest later.")
        }
        .foregroundStyle(Color.paper)
        .padding(16)
        .background(Color.studioDark, in: RoundedRectangle(cornerRadius: 24))
    }

    /// The activity without its count, which the large number already shows.
    private var stage: String {
        activity.components(separatedBy: " · ").first ?? activity
    }

    private var counter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let progress = shown ?? progress?.shown {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(progress.done.formatted())
                        .scaledFont(34, weight: .semibold).monospacedDigit()
                        .contentTransition(.numericText(value: Double(progress.done)))
                    Text("of \(progress.total.formatted()) photos").font(.subheadline)
                        .foregroundStyle(Color.studioMuted)
                }
                HStack(spacing: 10) {
                    Capsule().fill(Color.studioPanel).frame(height: 6)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule().fill(Color.paper).frame(width: proxy.size.width * progress.fraction)
                            }
                        }
                    // Sized for "100%", so the bar keeps its length as the number grows.
                    Text("100%").hidden()
                        .overlay(alignment: .trailing) {
                            Text(progress.fraction.formatted(.percent.precision(.fractionLength(0))))
                                .contentTransition(.numericText(value: progress.fraction))
                        }
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            } else {
                Text("Scanning").scaledFont(34, weight: .semibold)
            }
        }
        // Photos are read many times a second. The counter moves in round steps at most once a
        // second, rolling its digits, so it stays readable and calm.
        .onChange(of: progress, initial: true) { _, value in latest = value }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let next = latest?.shown
                if next != shown {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) { shown = next }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scanning")
        .accessibilityValue(progress.map { "\($0.done) of \($0.total) photos" } ?? "")
        .accessibilityHint(progress.map { $0.fraction.formatted(.percent.precision(.fractionLength(0))) } ?? "")
        .accessibilityIdentifier("scan-count")
    }
}

/// Scattered photo tiles in four pastel families. They appear one by one, drifting a little;
/// lines reach out between tiles of the same family, the tiles gather into four rings the way
/// Pixora groups similar photos, then let go and start again. Everything follows the clock, so
/// the motion stays smooth whatever the scan is doing.
private struct Constellation: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let period = 7.0
    static let count = 22
    /// Two shades for each family: lilac, mint, peach and sky.
    static let families: [[Color]] = [
        [Color(red: 0.788, green: 0.722, blue: 0.941), Color(red: 0.847, green: 0.784, blue: 0.961)],
        [Color(red: 0.725, green: 0.890, blue: 0.776), Color(red: 0.710, green: 0.878, blue: 0.878)],
        [Color(red: 0.969, green: 0.788, blue: 0.690), Color(red: 0.961, green: 0.875, blue: 0.627)],
        [Color(red: 0.659, green: 0.796, blue: 0.937), Color(red: 0.784, green: 0.871, blue: 0.957)],
    ]
    /// Where each family gathers, as fractions of the canvas.
    static let centres: [CGPoint] = [
        CGPoint(x: 0.27, y: 0.30), CGPoint(x: 0.73, y: 0.27), CGPoint(x: 0.30, y: 0.73), CGPoint(x: 0.71, y: 0.70),
    ]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            Canvas { canvas, size in
                // Reduce Motion holds the moment the groups have formed.
                let time = reduceMotion ? Self.period * 0.72 : context.date.timeIntervalSinceReferenceDate
                draw(in: &canvas, size: size, time: time)
            }
        }
        .aspectRatio(1.25, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, time: Double) {
        let phase = time.truncatingRemainder(dividingBy: Self.period) / Self.period
        let ease = Self.ease
        let fadeOut = 1 - ease((phase - 0.9) / 0.1)
        let gather = ease((phase - 0.45) / 0.3) * (1 - ease((phase - 0.88) / 0.12))
        let link = ease((phase - 0.25) / 0.25) * fadeOut
        let tile = size.width * 0.064
        let ring = size.width * 0.12

        struct Dot {
            var point: CGPoint
            var family: Int
            var shown: Double
        }
        var dots: [Dot] = []
        for index in 0..<Self.count {
            let family = Int(Self.hash(index + 7) * 4) % 4
            let centre: CGPoint = Self.centres[family]
            let angle: Double = Double(index) * 2.4 + time * 0.4
            let drift: Double = sin(time * 0.6 + Double(index)) * 6
            let looseX: Double = (0.1 + Self.hash(index + 1) * 0.8) * size.width + drift
            let looseY: Double = (0.1 + Self.hash(index + 40) * 0.8) * size.height
            let heldX: Double = centre.x * size.width + cos(angle) * ring * 0.55
            let heldY: Double = centre.y * size.height + sin(angle) * ring * 0.45
            let order: Double = Double(index) / Double(Self.count) * 0.6
            let shown: Double = ease((phase * 1.6 - order) / 0.15) * fadeOut
            let point = CGPoint(x: looseX + (heldX - looseX) * gather, y: looseY + (heldY - looseY) * gather)
            dots.append(Dot(point: point, family: family, shown: shown))
        }

        // Lines grow from each tile towards its nearby relatives.
        for a in dots.indices {
            for b in dots.indices where b > a && dots[a].family == dots[b].family {
                let from = dots[a].point
                let to = dots[b].point
                guard hypot(from.x - to.x, from.y - to.y) < size.width * 0.36 else { continue }
                var line = Path()
                line.move(to: from)
                line.addLine(to: CGPoint(x: from.x + (to.x - from.x) * link, y: from.y + (to.y - from.y) * link))
                let alpha = link * 0.45 * min(dots[a].shown, dots[b].shown)
                canvas.stroke(line, with: .color(.paper.opacity(alpha)), lineWidth: 1)
            }
        }
        for (index, dot) in dots.enumerated() {
            let rect = CGRect(x: dot.point.x - tile / 2, y: dot.point.y - tile / 2, width: tile, height: tile)
            let tone = Self.families[dot.family][index % 2]
            canvas.fill(Path(roundedRect: rect, cornerRadius: tile * 0.25), with: .color(tone.opacity(dot.shown)))
        }
        for centre in Self.centres {
            let point = CGPoint(x: centre.x * size.width, y: centre.y * size.height)
            canvas.stroke(
                Path(ellipseIn: CGRect(x: point.x - ring, y: point.y - ring, width: ring * 2, height: ring * 2)),
                with: .color(.paper.opacity(gather * 0.7)), lineWidth: 1.5)
        }
    }

    /// The same scatter every round, so tiles reappear where the eye expects them.
    static func hash(_ index: Int) -> Double {
        let value = sin(Double(index) * 127.1) * 43_758.5
        return value - value.rounded(.down)
    }

    /// Slow at both ends and clamped, so every stage glides in and out.
    static func ease(_ value: Double) -> Double {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }
}
