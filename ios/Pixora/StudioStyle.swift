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
    /// Soft yellow for photos waiting in Ready to clear, on the banner and the header's bin. Ink on
    /// it keeps over 12:1.
    static let amber = Color(red: 0.969, green: 0.902, blue: 0.659)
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
                // The bin bounces when photos arrive, so it is clear where a decision went.
                Image(systemName: "trash").symbolEffect(
                    .bounce, options: .nonRepeating, value: reduceMotion ? 0 : count)
                if count > 0 {
                    Text(count.formatted()).font(.subheadline.monospacedDigit().weight(.semibold))
                        .contentTransition(.numericText(value: Double(count)))
                        .transition(.opacity.combined(with: .scale))
                }
            }
            // Yellow as soon as one photo waits, like the Ready to clear banner it opens.
            .foregroundStyle(count > 0 ? Color.ink : onDark ? Color.paper : Color.ink)
            .padding(.horizontal, count > 0 ? 14 : 0)
            .animation(reduceMotion ? nil : .studioSpring, value: count)
            .tapTarget(width: 44)
            .background(count > 0 ? Color.amber : onDark ? Color.studioPanel : .studioChip, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ready to clear")
        .accessibilityValue("\(count) \(count == 1 ? "photo" : "photos")")
        .accessibilityAddTraits(.isButton)
        // In a navigation bar iOS caps the text size, so a long press shows the count enlarged.
        .accessibilityShowsLargeContentViewer {
            Label("\(count) to clear", systemImage: "trash")
        }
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

/// PIXORA spelled in photo tiles, like the scan grid and the app icon's P. VoiceOver reads "Pixora".
struct StudioWordmark: View {
    /// One tile's step. It grows with text size, but only so far: a logo stays one line.
    @ScaledMetric(relativeTo: .subheadline) private var scaledUnit: CGFloat = 4
    var identifier = "studio-wordmark"

    private var unit: CGFloat { min(scaledUnit, 6) }

    var body: some View {
        let cells = Self.cells
        Canvas { context, _ in
            let tile = unit * 0.84
            for cell in cells {
                let rect = CGRect(
                    x: CGFloat(cell.column) * unit, y: CGFloat(cell.row) * unit, width: tile, height: tile)
                context.fill(Path(roundedRect: rect, cornerRadius: unit * 0.2), with: .color(Color.ink))
            }
        }
        .frame(width: CGFloat(Self.columns) * unit - unit * 0.16, height: 6 * unit - unit * 0.16)
        .accessibilityRepresentation { Text("Pixora") }
        .accessibilityIdentifier(identifier)
    }

    /// Each letter on a six-row grid, one empty column between letters. The P is the app icon's.
    static let letters: [[String]] = [
        ["111.", "1..1", "1..1", "111.", "1...", "1..."],  // P
        ["1", "1", "1", "1", "1", "1"],  // I
        ["1..1", "1..1", ".11.", ".11.", "1..1", "1..1"],  // X
        [".11.", "1..1", "1..1", "1..1", "1..1", ".11."],  // O
        ["111.", "1..1", "1..1", "111.", "1.1.", "1..1"],  // R
        [".11.", "1..1", "1..1", "1111", "1..1", "1..1"],  // A
    ]

    static var columns: Int { letters.reduce(0) { $0 + $1[0].count } + letters.count - 1 }

    static let cells: [(row: Int, column: Int)] = {
        var cells: [(row: Int, column: Int)] = []
        var start = 0
        for letter in letters {
            for (row, line) in letter.enumerated() {
                for (column, mark) in line.enumerated() where mark == "1" {
                    cells.append((row, start + column))
                }
            }
            start += letter[0].count + 1
        }
        return cells
    }()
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

extension View {
    /// A word on a photo in Compare: opaque, so it stays readable over any photo and while
    /// Compare fades in.
    func studioPhotoTag() -> some View {
        font(.caption.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(Color.paper)
            .background(Color.studioDark, in: Capsule())
            .padding(12)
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

/// A symbolic preview of grouping above the real scan count.
struct StudioScanCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let activity: String
    let progress: ScanProgress?
    let isPausing: Bool
    let isFinishing: Bool
    let animationStartedAt: Date
    let pause: () -> Void
    /// What the counter shows: a stepped copy of `progress`, updated at most once a second.
    @State private var shown: ScanProgress?
    /// The newest progress, read by the once-a-second update.
    @State private var latest: ScanProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Edge to edge, past Home's side margins, with no frame: the grid is the screen.
            ScanTileGrid(startedAt: animationStartedAt, finishing: isFinishing)
                .padding(.horizontal, -20)
                .padding(.bottom, 8)
            counter
            Text(stage).font(.subheadline).foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("studio-scan-activity")
            Text(
                progress?.downloading == true
                    ? "iCloud downloads can take a while. Pause to review the photos already read and continue later."
                    : "Keep Pixora open while it scans. If it closes, the next scan continues where it stopped."
            )
            .font(.caption).foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
            Button(action: pause) {
                Label("Pause", systemImage: "pause")
            }
            .buttonStyle(PrimaryButton())
            .disabled(isPausing || isFinishing).accessibilityIdentifier("pause-scan")
            .accessibilityHint("Sorts the photos already read. Continue to scan the rest later.")
        }
        .foregroundStyle(Color.ink)
    }

    /// The activity without its count, which the large number already shows.
    private var stage: String {
        if isFinishing { return "Scan complete" }
        return activity.components(separatedBy: " · ").first ?? activity
    }

    private var counter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let progress = (isFinishing ? latest : shown) ?? progress?.shown {
                AdaptiveStack(spacing: 6) {
                    Text(progress.done.formatted())
                        .scaledFont(34, weight: .semibold).monospacedDigit()
                        .contentTransition(.numericText(value: Double(progress.done)))
                    Text("of \(progress.total.formatted()) photos").font(.subheadline)
                        .foregroundStyle(Color.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Scanning")
                .accessibilityValue("\(progress.done.formatted()) of \(progress.total.formatted()) photos")
                .accessibilityIdentifier("scan-count")
                HStack(spacing: 10) {
                    Capsule().fill(Color.soft).frame(height: 3)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule().fill(Color.ink).frame(width: proxy.size.width * progress.fraction)
                            }
                        }
                    Text(progress.fraction.formatted(.percent.precision(.fractionLength(0))))
                        .contentTransition(.numericText(value: progress.fraction))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .accessibilityIdentifier("scan-percent")
                }
            } else {
                Text("Scanning").scaledFont(34, weight: .semibold).accessibilityIdentifier("scan-count")
            }
        }
        // Photos are read many times a second. The counter moves in round steps at most once a
        // second, rolling its digits, so it stays readable and calm.
        .onChange(of: progress, initial: true) { _, value in
            if let value { latest = value }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let next = latest?.shown
                if next != shown {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) { shown = next }
                }
            }
        }
    }
}

/// Plays the sample scan, grouping and selection on a loop for as long as the scan runs, so a
/// long scan never looks stuck on a still picture. Each round holds the checked tiles for a
/// moment, fades and starts again. When the scan ends, the round in progress finishes and the
/// checked tiles stay. With Reduce Motion it shows the finished picture only.
struct ScanTileGrid: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// True once a finished scan has played its round to the end; the picture then stays still.
    @State private var settled = false
    let startedAt: Date
    var finishing = false

    /// One round ends here, with the suggested shots checked.
    static let durationSeconds = 3.2
    /// The checked tiles stay until here, then fade out before the next round.
    private static let holdEnd = 3.9
    /// A whole round, fade included.
    static let cycleSeconds = 4.4
    private static let fadeIn = 0.25

    /// Where in its round the picture is, `elapsed` seconds after the scan started.
    static func loopTime(elapsed: Double) -> Double {
        max(0, elapsed).truncatingRemainder(dividingBy: cycleSeconds)
    }

    /// The picture fades out at the end of a round and back in at the start of the next, so the
    /// loop never jumps. The very first round starts at full strength.
    static func opacity(elapsed: Double) -> Double {
        let time = loopTime(elapsed: elapsed)
        if time >= holdEnd { return max(0, 1 - (time - holdEnd) / (cycleSeconds - holdEnd)) }
        if elapsed >= cycleSeconds && time < fadeIn { return time / fadeIn }
        return 1
    }

    /// How long a finished scan waits for the round in progress to reach its checked tiles.
    /// A round that already shows them, or is fading out, ends at once.
    static func remaining(at date: Date, since start: Date) -> Duration {
        let time = loopTime(elapsed: date.timeIntervalSince(start))
        return .seconds(time < durationSeconds ? durationSeconds - time : 0)
    }
    private static let groupingStart = 2.95
    private static let finishGrouping = 0.78
    private static let finishSelection = 1.42
    private static let finishMerge = 1.94
    private static let completedGroups = 4.45
    private static let columns = 6
    private static let rows = 5
    private static let symbols = ["camera.macro", "mountain.2", "camera", "moon", "sun.max"]

    private struct Tile {
        let symbol: Int
        let column: Double
        let row: Double
        let target: CGPoint?
        let representative: Bool

        init(
            _ symbol: Int, _ column: Double, _ row: Double, target: CGPoint? = nil,
            representative: Bool = false
        ) {
            self.symbol = symbol
            self.column = column
            self.row = row
            self.target = target
            self.representative = representative
        }
    }

    private static let tiles = [
        Tile(0, 1, 2, target: CGPoint(x: 0, y: 4), representative: true),
        Tile(1, 3, 2, target: CGPoint(x: 2, y: 4), representative: true),
        Tile(3, 4, 1),
        Tile(0, 0, 1, target: CGPoint(x: 1, y: 4)),
        Tile(2, 5, 2, target: CGPoint(x: 4, y: 4), representative: true),
        Tile(1, 2, 1, target: CGPoint(x: 3, y: 4)),
        Tile(0, 1, 1, target: CGPoint(x: 0, y: 3)),
        Tile(4, 0, 0),
        Tile(2, 4, 2, target: CGPoint(x: 5, y: 4)),
        Tile(1, 3, 1, target: CGPoint(x: 2, y: 3)),
        Tile(2, 5, 1, target: CGPoint(x: 4, y: 3)),
    ]

    /// The steps of one round, used to time it.
    enum Phase: Equatable {
        case scanning, grouping, suggested
    }

    static func phase(elapsed: Double) -> Phase {
        if elapsed >= finishSelection { return .suggested }
        return elapsed >= finishGrouping ? .grouping : .scanning
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || settled)) { timeline in
            let still = reduceMotion || settled
            let since = timeline.date.timeIntervalSince(startedAt)
            let elapsed = still ? Self.durationSeconds : Self.loopTime(elapsed: since)
            // A picture only: the stage under the counter is the one status the person reads.
            Canvas { canvas, size in
                var canvas = canvas
                canvas.opacity = still ? 1 : Self.opacity(elapsed: since)
                draw(in: canvas, size: size, elapsed: elapsed)
            }
            .aspectRatio(CGFloat(Self.columns) / CGFloat(Self.rows), contentMode: .fit)
            .accessibilityHidden(true)
        }
        // Loops while scanning; once the scan ends, the round in progress plays out and stays.
        .task(id: [startedAt.timeIntervalSince1970, finishing ? 1 : 0]) {
            settled = false
            guard finishing, !reduceMotion else { return }
            do { try await Task.sleep(for: Self.remaining(at: Date(), since: startedAt)) } catch { return }
            settled = true
        }
    }

    private func draw(in canvas: GraphicsContext, size: CGSize, elapsed: Double) {
        let cell = size.width / CGFloat(Self.columns)
        var lines = Path()
        for column in 1..<Self.columns {
            let x = CGFloat(column) * cell
            lines.move(to: CGPoint(x: x, y: 0))
            lines.addLine(to: CGPoint(x: x, y: size.height))
        }
        for row in 0...Self.rows {
            let y = CGFloat(row) * cell
            lines.move(to: CGPoint(x: 0, y: y))
            lines.addLine(to: CGPoint(x: size.width, y: y))
        }
        canvas.stroke(lines, with: .color(.ink.opacity(0.10)), lineWidth: 1)
        drawOthers(in: canvas, cell: cell, finish: elapsed)

        let staged = min(Self.completedGroups, Self.groupingStart + max(0, elapsed - Self.finishGrouping) * 2.2)
        drawTiles(in: canvas, cell: cell, time: staged, finish: elapsed)
        if !reduceMotion {
            drawSweep(in: canvas, size: size, progress: (elapsed - 0.18) / 0.50)
        }
    }

    private func drawSweep(in canvas: GraphicsContext, size: CGSize, progress: Double) {
        guard (0...1).contains(progress) else { return }
        let y = (0.05 + progress * 0.90) * size.height
        let band = CGRect(x: 0, y: y - 12, width: size.width, height: 12)
        canvas.fill(
            Path(band),
            with: .linearGradient(
                Gradient(colors: [.clear, .paper.opacity(0.85)]),
                startPoint: CGPoint(x: 0, y: band.minY), endPoint: CGPoint(x: 0, y: y)
            )
        )
        var line = Path()
        line.move(to: CGPoint(x: 0, y: y))
        line.addLine(to: CGPoint(x: size.width, y: y))
        canvas.stroke(line, with: .color(.paper), lineWidth: 4)
        canvas.stroke(line, with: .color(.ink.opacity(0.88)), lineWidth: 1.5)
    }

    /// Photos with no match fill the rest of the grid. They stay where they are and fade back
    /// once the matches are found, so the grid reads as a whole library, not a few tiles.
    private func drawOthers(in canvas: GraphicsContext, cell: CGFloat, finish: Double) {
        let found = ease((finish - Self.finishGrouping) / 0.6)
        for other in Self.others {
            let side = cell * 0.73
            let center = CGPoint(x: (other.column + 0.5) * cell, y: (other.row + 0.5) * cell)
            let rect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
            let shape = Path(roundedRect: rect, cornerRadius: 5)
            var layer = canvas
            layer.opacity = 1 - found * 0.55
            layer.fill(shape, with: .color(.soft))
            var glyph = layer.resolve(Text(Image(systemName: other.symbol)).font(.system(size: cell * 0.30)))
            glyph.shading = .color(.ink.opacity(0.45))
            layer.draw(glyph, at: center)
        }
    }

    private struct Other {
        let symbol: String
        let column: Double
        let row: Double
    }

    /// The cells the moving tiles never use.
    private static let others = [
        Other(symbol: "leaf", column: 1, row: 0), Other(symbol: "cloud", column: 2, row: 0),
        Other(symbol: "heart", column: 3, row: 0), Other(symbol: "person", column: 4, row: 0),
        Other(symbol: "car", column: 5, row: 0), Other(symbol: "building.2", column: 0, row: 2),
        Other(symbol: "fish", column: 2, row: 2),
    ]

    private func drawGroups(in canvas: GraphicsContext, cell: CGFloat, time: Double, finish: Double) {
        for group in 0..<3 {
            var layer = canvas
            let dock = ease((time - groupStart(group)) / 0.46)
            let merge = mergeProgress(finish, group: group)
            layer.opacity = dock * (1 - merge)
            let rect = CGRect(
                x: Double(group) * 2 * cell + 2, y: 3 * cell + 2, width: 2 * cell - 4, height: 2 * cell - 4)
            let frame = Path(roundedRect: rect, cornerRadius: 7)
            layer.fill(frame, with: .color(.ink.opacity(0.05)))
            layer.stroke(frame, with: .color(.ink.opacity(0.55)), lineWidth: 1)
        }
    }

    private func groupStart(_ group: Int) -> Double {
        Self.groupingStart + Double(group) * 0.19
    }

    private func mergeProgress(_ finish: Double, group: Int) -> Double {
        return ease((finish - Self.finishMerge - Double(group) * 0.10) / 0.48)
    }

    private func drawTiles(
        in canvas: GraphicsContext, cell: CGFloat, time: Double, finish: Double
    ) {
        drawGroups(in: canvas, cell: cell, time: time, finish: finish)
        let glyphs = Self.symbols.map { canvas.resolve(Text(Image(systemName: $0)).font(.system(size: cell * 0.34))) }
        let selection = ease((finish - Self.finishSelection) / 0.18)
        // Draw the representative last so the other tiles fold behind it as they converge.
        for tile in Self.tiles.filter({ !$0.representative }) + Self.tiles.filter(\.representative) {
            var point = CGPoint(x: tile.column, y: tile.row)
            var alpha = 1.0
            var grouped = false
            if let target = tile.target {
                let dock = ease((time - groupStart(tile.symbol)) / 0.46)
                let merge = mergeProgress(finish, group: tile.symbol)
                point.x = interpolate(interpolate(point.x, target.x, dock), Double(tile.symbol) * 2 + 0.5, merge)
                point.y = interpolate(interpolate(point.y, target.y, dock), 4, merge)
                grouped = dock == 1
                if !tile.representative {
                    alpha = (1 - selection * 0.38) * (1 - ease((merge - 0.52) / 0.48))
                }
            }
            let side = cell * 0.73
            let center = CGPoint(x: (point.x + 0.5) * cell, y: (point.y + 0.5) * cell)
            let rect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
            let shape = Path(roundedRect: rect, cornerRadius: 5)
            var layer = canvas
            layer.opacity = alpha
            layer.fill(shape, with: .color(grouped ? .ink : .paper))
            if !grouped { layer.stroke(shape, with: .color(.ink.opacity(0.30)), lineWidth: 1) }
            var glyph = glyphs[tile.symbol]
            glyph.shading = .color(grouped ? .paper : .ink)
            layer.draw(glyph, at: center)
            if tile.representative && selection > 0 {
                drawSelection(in: layer, tile: rect, progress: selection)
            }
        }
    }

    private func drawSelection(in canvas: GraphicsContext, tile: CGRect, progress: Double) {
        var badgeLayer = canvas
        badgeLayer.opacity *= progress
        badgeLayer.stroke(
            Path(roundedRect: tile.insetBy(dx: -1, dy: -1), cornerRadius: 6), with: .color(.sageInk), lineWidth: 1.5)
        let diameter = tile.width * 0.38
        let badge = CGRect(
            x: tile.maxX - diameter * 0.76, y: tile.minY - diameter * 0.24, width: diameter, height: diameter)
        badgeLayer.fill(Path(ellipseIn: badge), with: .color(.sage))
        badgeLayer.stroke(Path(ellipseIn: badge), with: .color(.sageInk), lineWidth: 1)
        var check = badgeLayer.resolve(
            Text(Image(systemName: "checkmark")).font(.system(size: diameter * 0.53, weight: .bold)))
        check.shading = .color(.sageInk)
        badgeLayer.draw(check, at: CGPoint(x: badge.midX, y: badge.midY))
    }

    private func ease(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }

    private func interpolate(_ from: Double, _ to: Double, _ progress: Double) -> Double {
        from + (to - from) * progress
    }
}
