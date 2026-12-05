import SwiftUI

/// Two photos taken one after the other, shown to a person so similarity thresholds and the
/// best-shot rule can be calibrated on their own library. Labels stay on the device in
/// `calibration-labels.json`; they hold opaque photo IDs and numbers, never images.
struct LabelPair: Identifiable, Sendable {
    let id: String
    let first: Shot
    let second: Shot
    let distance: Double
    let gap: TimeInterval
}

struct PairLabel: Codable, Sendable, Equatable {
    enum Likeness: String, Codable, Sendable, CaseIterable {
        case nearCopies, verySimilar, sameMoment, sameScene, different
    }
    enum Better: String, Codable, Sendable {
        case first, second, equal
    }
    let pairID: String
    let firstID: String
    let secondID: String
    let distance: Double
    let gap: TimeInterval
    let likeness: Likeness
    let better: Better?
    let labeledAt: Date
}

enum Calibration {
    /// How many pairs to ask about in each distance band. Most go to the bands around the
    /// current "Very similar" and "Same moment" stops, where the thresholds are least certain.
    /// The last two bands hold the pairs most likely to be different photos, so a round can
    /// show whether the looser levels would merge things a person wants to keep apart.
    static let bands: [(range: Range<Double>, count: Int)] = [
        (0..<0.03, 6), (0.03..<0.08, 8), (0.08..<0.2, 12), (0.2..<0.35, 12), (0.35..<0.6, 12),
        (0.6..<Double.infinity, 10),
    ]
    /// Pairs further apart in time than the loosest level's window are never grouped, so they are not asked about.
    static let maxGap: TimeInterval = 900

    /// Pairs of photos taken within 15 minutes of each other, not only direct neighbours,
    /// sampled across distance bands. Pairs asked in an earlier round are skipped. The same
    /// scan always gives the same pairs in the same order, so labelling can stop and resume.
    static func pairs(from shots: [Shot], excluding asked: Set<String> = []) -> [LabelPair] {
        let usable = shots.filter { $0.features?.vector != nil && $0.created != nil && $0.demoImage == nil }
            .sorted { $0.created! == $1.created! ? $0.id < $1.id : $0.created! < $1.created! }
        var candidates: [LabelPair] = []
        for (i, a) in usable.enumerated() {
            for b in usable[(i + 1)...] {
                let gap = b.created!.timeIntervalSince(a.created!)
                guard gap <= maxGap else { break }
                let id = stableID(a.id + ":" + b.id)
                guard !asked.contains(id) else { continue }
                candidates.append(
                    LabelPair(id: id, first: a, second: b, distance: SimilarityEngine.distance(a, b), gap: gap))
            }
        }
        var chosen: [LabelPair] = []
        for band in bands {
            chosen += candidates.filter { band.range.contains($0.distance) }.sorted { $0.id < $1.id }
                .prefix(band.count)
        }
        // Mixed order, so a person does not see all the easy pairs first.
        return chosen.sorted { $0.id < $1.id }
    }
}

@MainActor final class CalibrationStore: ObservableObject {
    @Published private(set) var labels: [PairLabel] = []
    /// Pairs answered in earlier rounds, which a new round does not ask again.
    @Published private(set) var earlier: Set<String> = []
    @Published var failed = false
    private let directory: URL
    private var url: URL { directory.appendingPathComponent("calibration-labels.json") }

    init(directory: URL) {
        self.directory = directory
        labels = Self.read(url)
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("calibration-labels-round") {
            earlier.formUnion(Self.read(file).map(\.pairID))
        }
    }

    private static func read(_ url: URL) -> [PairLabel] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([PairLabel].self, from: data)) ?? []
    }

    /// Keeps the current answers in a numbered file and starts an empty round.
    func startNewRound() {
        guard !labels.isEmpty else { return }
        var round = 1
        while FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("calibration-labels-round\(round).json").path)
        {
            round += 1
        }
        do {
            try FileManager.default.moveItem(
                at: url, to: directory.appendingPathComponent("calibration-labels-round\(round).json"))
            earlier.formUnion(labels.map(\.pairID))
            labels = []
        } catch { failed = true }
    }

    /// Answers from this round and every earlier one.
    func allLabels() -> [PairLabel] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return labels + files.filter { $0.lastPathComponent.hasPrefix("calibration-labels-round") }.flatMap(Self.read)
    }

    func isLabeled(_ pair: LabelPair) -> Bool { labels.contains { $0.pairID == pair.id } }

    func record(_ pair: LabelPair, likeness: PairLabel.Likeness, better: PairLabel.Better?) {
        labels.removeAll { $0.pairID == pair.id }
        labels.append(
            PairLabel(
                pairID: pair.id, firstID: pair.first.id, secondID: pair.second.id, distance: pair.distance,
                gap: pair.gap, likeness: likeness, better: better, labeledAt: Date()))
        do {
            try JSONEncoder().encode(labels).write(
                to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { failed = true }
    }

    func undoLast() -> String? {
        guard let last = labels.popLast() else { return nil }
        try? JSONEncoder().encode(labels).write(
            to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return last.pairID
    }
}

extension PairLabel.Likeness {
    var title: String {
        switch self {
        case .nearCopies: "Near copies"
        case .verySimilar: "Very similar"
        case .sameMoment: "Same moment"
        case .sameScene: "Same scene"
        case .different: "Different"
        }
    }
    var hint: String {
        switch self {
        case .nearCopies: "Almost identical, like a burst"
        case .verySimilar: "Same shot, small movement"
        case .sameMoment: "Turned head, new expression, slightly different angle"
        case .sameScene: "Same place, different angle or zoom"
        case .different: "Not the same picture, I would keep both"
        }
    }
}

/// Asks how alike two neighbouring photos are, and which one the person would keep.
struct CalibrationView: View {
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var store: CalibrationStore
    @Environment(\.dismiss) private var dismiss
    @State private var pairs: [LabelPair] = []
    @State private var likeness: PairLabel.Likeness?

    init(directory: URL) {
        _store = StateObject(wrappedValue: CalibrationStore(directory: directory))
    }

    private var current: LabelPair? { pairs.first { !store.isLabeled($0) } }

    var body: some View {
        NavigationStack {
            Group {
                if pairs.isEmpty {
                    StudioState(
                        symbol: "photo.on.rectangle", title: "No pairs to label",
                        detail: "Scan Photos first. Pairs come from photos taken within 15 minutes of each other."
                    ).padding(.horizontal, 20)
                } else if let pair = current {
                    ScrollView { question(for: pair) }
                } else {
                    ScrollView {
                        StudioState(
                            symbol: "checkmark", title: "All \(pairs.count) pairs labelled",
                            detail: "Thank you. Connect your iPhone to the Mac so the labels can be analysed."
                        )
                        Button("Start a new round") {
                            store.startNewRound()
                            reload()
                        }.buttonStyle(PrimaryButton()).padding(.horizontal)
                        Text("Your answers so far are kept. A new round asks only about pairs you have not seen.")
                            .font(.caption).foregroundStyle(Color.muted).multilineTextAlignment(.center).padding(
                                .horizontal)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.paper.ignoresSafeArea())
            .toolbarBackground(Color.paper, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle(pairs.isEmpty ? "Calibration" : "\(min(answered + 1, pairs.count)) of \(pairs.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .secondaryAction) {
                    Button("Start a new round") {
                        likeness = nil
                        store.startNewRound()
                        reload()
                    }.disabled(store.labels.isEmpty)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Undo") {
                        if likeness != nil { likeness = nil } else { _ = store.undoLast() }
                    }.disabled(likeness == nil && store.labels.isEmpty)
                }
            }
            .alert("Your answer could not be saved.", isPresented: $store.failed) { Button("OK") {} }
        }
        .task { reload() }
    }

    private var answered: Int { pairs.filter { store.isLabeled($0) }.count }

    private func reload() {
        pairs = Calibration.pairs(from: library.scanned, excluding: store.earlier)
    }

    @ViewBuilder private func question(for pair: LabelPair) -> some View {
        VStack(spacing: 12) {
            photo(pair.first, label: "Top", highlighted: false)
            photo(pair.second, label: "Bottom", highlighted: false)
            if let likeness {
                StudioHeading("Which one would you keep?", size: 25)
                Text(likeness.title).font(.caption).foregroundStyle(Color.muted)
                AdaptiveStack(spacing: 8) {
                    Button("Top") { finish(pair, likeness, .first) }.buttonStyle(PrimaryButton())
                    Button("Bottom") { finish(pair, likeness, .second) }.buttonStyle(PrimaryButton())
                }
                Button("Both are equally good") { finish(pair, likeness, .equal) }
                    .buttonStyle(StudioPillButton())
            } else {
                StudioHeading("How alike are these two?", size: 25)
                VStack(spacing: 6) {
                    ForEach(PairLabel.Likeness.allCases, id: \.self) { option in
                        Button {
                            if option == .different { finish(pair, option, nil) } else { likeness = option }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.title).font(.subheadline.weight(.semibold))
                                Text(option.hint).font(.caption).foregroundStyle(Color.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.padding(10).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .background(Color.soft, in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain).accessibilityIdentifier("likeness-\(option.rawValue)")
                    }
                }
            }
        }
        .padding()
        .id(pair.id)
    }

    private func photo(_ shot: Shot, label: String, highlighted: Bool) -> some View {
        StudioCover(height: likeness == nil ? 116 : 145, radius: 12) { PreviewImage(shot: shot) }
            .accessibilityLabel("\(label) photo")
    }

    private func finish(_ pair: LabelPair, _ likeness: PairLabel.Likeness, _ better: PairLabel.Better?) {
        store.record(pair, likeness: likeness, better: better)
        self.likeness = nil
    }
}
