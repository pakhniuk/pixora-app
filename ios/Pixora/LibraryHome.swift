import SwiftUI

/// What the last scan found, as Home shows it: how many photos were read, the similar groups
/// still to review, and each clean-up section, with the space each would free.
struct LibrarySummary: Equatable {
    struct Category: Equatable {
        let kind: CleanupKind
        let count: Int
        let bytes: Int64
    }

    /// Every item read, videos included.
    let photos: Int
    var videos = 0
    let groupsToReview: Int
    /// Space the groups to review free if the suggested photo is kept in each.
    let similarBytes: Int64
    let categories: [Category]
    /// True while some photos are still being measured, so a missing size reads as "measuring"
    /// rather than as nothing to clear.
    var measuring = false
    /// What deletions through Pixora have already freed, shown under the total.
    var freedBytes: Int64 = 0

    /// The order Home lists the clean-up sections in: the photos people least want to keep first.
    static let order: [CleanupKind] = [.lowQuality, .videos, .screenshots]

    var totalBytes: Int64 { similarBytes + categories.map(\.bytes).reduce(0, +) }

    /// What was read, with videos named apart, since a scan counts both.
    var scannedText: String {
        let stills = photos - videos
        let still = "\(stills.formatted()) \(stills == 1 ? "photo" : "photos")"
        guard videos > 0 else { return still }
        return "\(still) and \(videos.formatted()) \(videos == 1 ? "video" : "videos")"
    }

    /// True when the total leaves something out: sizes still being measured, or a part with
    /// items but no known size. The total then says it is an estimate so far.
    var totalIsPartial: Bool {
        measuring || (groupsToReview > 0 && similarBytes == 0)
            || categories.contains { $0.count > 0 && $0.bytes == 0 }
    }

    /// True when anything at all waits for a decision, sized or not.
    var hasItems: Bool { groupsToReview > 0 || categories.contains { $0.count > 0 } }

    /// Where the total starts rolling from: a tenth of it, so the digits climb rather than the
    /// unit jumping from bytes to megabytes.
    static func rollStart(_ total: Int64) -> Int64 { total / 10 }

    /// A size in words when there is no number to show, so a blank never reads as an error.
    static func sizeText(_ bytes: Int64, measuring: Bool, hasItems: Bool) -> String {
        if bytes > 0 { return "≈ \(PhotoSizes.text(bytes))" }
        if measuring { return "Measuring…" }
        return hasItems ? "Size unknown" : "Nothing to clear"
    }
}

extension LibraryStore {
    var summary: LibrarySummary {
        derived.cached(\.summary) { makeSummary() }
    }

    private func makeSummary() -> LibrarySummary {
        LibrarySummary(
            // The demo's groups stand in for a library; a real scan counts every photo it read.
            photos: showingDemo ? groups.map(\.shots.count).reduce(0, +) : scanned.count,
            videos: showingDemo ? 0 : scanned.count(where: \.isVideo),
            groupsToReview: pendingGroups.count,
            similarBytes: suggestedBytes,
            categories: LibrarySummary.order.map { kind in
                let shots = candidates(kind)
                return LibrarySummary.Category(kind: kind, count: shots.count, bytes: shots.bytes)
            },
            measuring: !showingDemo && libraryBytes == nil,
            freedBytes: cleared.bytes)
    }
}

/// Sizes on Home are approximate: Photos reports the originals, some of which may be in iCloud.
private func approximate(_ bytes: Int64) -> String { "≈ \(PhotoSizes.text(bytes))" }

/// Home after a scan: one card with the similar groups on top and a row for each clean-up
/// section. Every part opens its own screen, where the person decides; nothing here deletes.
struct LibraryDashboard: View {
    let summary: LibrarySummary
    let openSimilar: () -> Void
    let openCleanup: (CleanupKind) -> Void
    @EnvironmentObject private var store: LibraryStore
    /// Layouts switch on the text size rather than on what fits, so Apple's audit sees the same
    /// text grow instead of a different view taking its place.
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The total as it rolls up to `summary.totalBytes`.
    @State private var shownTotal: Int64 = 0
    /// The height of a large figure, so a word in its place takes the same room.
    @ScaledMetric(relativeTo: .largeTitle) private var numberHeight: CGFloat = 41

    var body: some View {
        VStack(spacing: 0) {
            total
            Divider().overlay(Color.studioChip)
            similar
            ForEach(summary.categories, id: \.kind) { category in
                Divider().overlay(Color.studioChip)
                row(category)
            }
        }
        .background(Color.white.opacity(0.45), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.studioChip, lineWidth: 1))
        .disabled(store.deleting)
    }

    /// The sum of every part below: the number the person came for. What was already freed sits
    /// under it, so coming back feels like progress, not a new chore.
    private var total: some View {
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveStack(spacing: 8) {
                Text("You can free").font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(
                    LibrarySummary.sizeText(
                        summary.totalBytes > 0 ? max(shownTotal, 1) : 0, measuring: summary.measuring,
                        hasItems: summary.hasItems)
                )
                .scaledFont(summary.totalBytes > 0 ? 28 : 17, weight: .semibold).monospacedDigit()
                .contentTransition(.numericText(value: Double(shownTotal)))
            }
            .accessibilityElement(children: .ignore)
            // VoiceOver hears the final number, never one rolling up.
            .accessibilityLabel(
                "You can free, "
                    + LibrarySummary.sizeText(
                        summary.totalBytes, measuring: summary.measuring, hasItems: summary.hasItems)
            )
            .accessibilityIdentifier("home-total")
            // The total rolls up when Home first shows it, after a scan or at launch, and rolls
            // to each new value after that, so the space found feels earned rather than printed.
            .task(id: summary.totalBytes) {
                if shownTotal == 0 { shownTotal = LibrarySummary.rollStart(summary.totalBytes) }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.9)) { shownTotal = summary.totalBytes }
            }
            if summary.totalBytes > 0 && summary.totalIsPartial {
                Text(summary.measuring ? "Estimate so far, still measuring" : "Estimate so far; some sizes are unknown")
                    .font(.footnote).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home-total-partial")
            }
            if summary.freedBytes > 0 {
                // "Removed", not "freed": the space returns only once Recently Deleted empties.
                Label("\(PhotoSizes.text(summary.freedBytes)) removed with Pixora", systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.sageInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("freed-so-far")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var similar: some View {
        Button(action: openSimilar) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Similar photos").font(.headline)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").studioChevron().foregroundStyle(Color.muted)
                }
                if !textSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 16) {
                        figure(summary.groupsToReview.formatted(), groupsCaption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Rectangle().fill(Color.studioChip).frame(width: 1).frame(maxHeight: .infinity)
                        figure(bytesText, "space to clear").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        figure(summary.groupsToReview.formatted(), groupsCaption)
                        figure(bytesText, "space to clear")
                    }
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Similar photos")
        .accessibilityValue(
            "\(summary.groupsToReview) \(groupsCaption)"
                + (summary.similarBytes > 0 ? ", about \(PhotoSizes.text(summary.similarBytes)) to clear" : "")
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home-similar")
    }

    private var groupsCaption: String { summary.groupsToReview == 1 ? "group to review" : "groups to review" }
    private var bytesText: String {
        LibrarySummary.sizeText(
            summary.similarBytes, measuring: summary.measuring, hasItems: summary.groupsToReview > 0)
    }

    /// A number is large; a word in its place ("Measuring…") is set smaller so it reads as a note.
    private func figure(_ value: String, _ caption: String) -> some View {
        let number = value.first?.isNumber == true || value.hasPrefix("≈")
        return VStack(alignment: .leading, spacing: 2) {
            Text(value).scaledFont(number ? 34 : 17, weight: .semibold).monospacedDigit()
                // Keeps the caption level with the one beside it, which sits under a large number.
                .frame(minHeight: number ? nil : numberHeight, alignment: .bottomLeading)
                .contentTransition(.numericText())
            Text(caption).font(.subheadline).foregroundStyle(Color.muted)
        }
    }

    private func row(_ category: LibrarySummary.Category) -> some View {
        Button {
            openCleanup(category.kind)
        } label: {
            AdaptiveStack(spacing: 14) {
                Image(systemName: category.kind.icon).font(.body).frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.kind.title).font(.subheadline.weight(.semibold))
                    Text(Self.countText(category)).font(.subheadline).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 8)
                if category.bytes > 0 {
                    Text(approximate(category.bytes))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                } else if summary.measuring && category.count > 0 {
                    Text("Measuring…").font(.subheadline).foregroundStyle(Color.muted)
                }
                Image(systemName: "chevron.right").studioChevron().foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cleanup-open-\(category.kind.rawValue)")
    }

    static func countText(_ category: LibrarySummary.Category) -> String {
        guard category.count > 0 else { return "All sorted" }
        let noun =
            switch category.kind {
            case .screenshots: category.count == 1 ? "screenshot" : "screenshots"
            case .videos: category.count == 1 ? "video" : "videos"
            case .lowQuality: category.count == 1 ? "photo" : "photos"
            }
        return "\(category.count.formatted()) \(noun)"
    }
}

/// Under the Library card: what the sizes mean, so the space freed matches what iPhone Storage
/// shows later.
struct SpaceNote: View {
    var body: some View {
        Text(
            "Sizes are of the originals, so some of it may be in iCloud. Deleted photos stay in Recently Deleted for 30 days; the space returns after that, or when you empty it."
        )
        .font(.footnote).foregroundStyle(Color.muted)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("space-note")
    }
}

/// Home before the first scan: what Pixora will do, and the one button that starts it.
struct ScanInvite: View {
    let scan: () -> Void
    let demo: () -> Void
    var disabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioHeading("Scan your library", size: 40)
            Text("Find similar photos and see what you can clear.")
                .font(.subheadline).foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
            PixelField()
                .padding(16)
                .background(Color.soft, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.studioChip, lineWidth: 1))
            Text("Your photos stay on this iPhone.")
                .font(.subheadline).foregroundStyle(Color.muted)
            Button(action: scan) {
                Text("Scan Photos")
            }
            .buttonStyle(PrimaryButton()).disabled(disabled)
            .accessibilityIdentifier("scan-photos")
            Button("Try the demo", action: demo).buttonStyle(StudioPillButton())
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("try-demo")
        }
    }
}

/// A library as a field of small squares, filled like a bar chart: a quiet picture of photos
/// piling up, drawn once rather than animated.
struct PixelField: View {
    private static let columns = 27
    private static let rows = 10
    /// How many squares each column fills from the bottom: a gentle, uneven skyline.
    static let heights: [Int] = (0..<columns).map { column in
        let wave = sin(Double(column) * 0.55) * 1.4 + sin(Double(column) * 1.7 + 1) * 0.9
        return max(2, min(rows - 2, Int((4.6 + wave).rounded())))
    }

    var body: some View {
        Canvas { context, size in
            let gap: CGFloat = 4
            let side = min(
                (size.width - gap * CGFloat(Self.columns - 1)) / CGFloat(Self.columns),
                (size.height - gap * CGFloat(Self.rows - 1)) / CGFloat(Self.rows))
            let width = side * CGFloat(Self.columns) + gap * CGFloat(Self.columns - 1)
            let left = (size.width - width) / 2
            for column in 0..<Self.columns {
                for row in 0..<Self.rows {
                    let filled = Self.rows - row <= Self.heights[column]
                    let rect = CGRect(
                        x: left + CGFloat(column) * (side + gap), y: CGFloat(row) * (side + gap),
                        width: side, height: side)
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: side * 0.18),
                        with: .color(filled ? Color.ink : Color.studioChip))
                }
            }
        }
        .aspectRatio(CGFloat(Self.columns) / CGFloat(Self.rows) * 0.98, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
