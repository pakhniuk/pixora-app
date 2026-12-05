import Photos
import SwiftUI

/// A test of which photo a person keeps from two very similar ones, used to measure the
/// on-device pick and AI against the person's own choices. The same pairs are shown in several
/// passes, in a new order and sometimes swapped, so the person's own consistency can be measured
/// too. Answers stay on the device in `best-shot-labels.json`; they hold opaque IDs, never images.
struct ChoiceLabel: Codable, Sendable, Equatable {
    enum Choice: String, Codable, Sendable { case top, bottom, equal }
    let pairID: String
    let pass: Int
    let topID: String
    let bottomID: String
    let choice: Choice
    let labeledAt: Date
}

struct ChoicePair: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let firstID: String
    let secondID: String
}

enum BestShotRound {
    static let size = 40

    /// One pair from each of up to `size` groups: the group's current pick and one other photo,
    /// which is the decision Pixora asks a person to make.
    static func pairs(from groups: [PhotoGroup]) -> [ChoicePair] {
        let usable = groups.filter {
            !$0.isDemo && $0.shots.count >= 2 && $0.shots.allSatisfy { $0.assetIdentifier != nil }
        }
        .sorted { stableID($0.id) < stableID($1.id) }
        .prefix(size)
        return usable.compactMap { group -> ChoicePair? in
            let best = group.shots.first { $0.id == group.bestID } ?? group.shots[0]
            guard
                let other = group.shots.filter({ $0.id != best.id })
                    .min(by: { stableID(group.id + $0.id) < stableID(group.id + $1.id) })
            else { return nil }
            let ids = [best.id, other.id].sorted()
            return ChoicePair(id: stableID(ids[0] + ":" + ids[1]), firstID: ids[0], secondID: ids[1])
        }
    }

    /// Pairs in the order a pass shows them, each with the photo shown on top.
    static func order(_ pairs: [ChoicePair], pass: Int) -> [(pair: ChoicePair, topID: String, bottomID: String)] {
        pairs.sorted { stableID("\(pass):" + $0.id) < stableID("\(pass):" + $1.id) }.map { pair in
            // Alternates from pass to pass, so a pair is seen both ways round.
            let flip = (Int(pair.id.prefix(1), radix: 16) ?? 0) % 2 == pass % 2
            return flip ? (pair, pair.secondID, pair.firstID) : (pair, pair.firstID, pair.secondID)
        }
    }
}

@MainActor final class BestShotStore: ObservableObject {
    struct Saved: Codable {
        var pairs: [ChoicePair]
        var labels: [ChoiceLabel]
    }
    @Published private(set) var saved: Saved?
    @Published var failed = false
    private let directory: URL
    private var url: URL { directory.appendingPathComponent("best-shot-labels.json") }

    init(directory: URL) {
        self.directory = directory
        if let data = try? Data(contentsOf: url) { saved = try? JSONDecoder().decode(Saved.self, from: data) }
    }

    var pairs: [ChoicePair] { saved?.pairs ?? [] }
    var labels: [ChoiceLabel] { saved?.labels ?? [] }
    /// The pass in progress, counting from 1. A pass is finished when every pair has an answer.
    var pass: Int { pairs.isEmpty ? 1 : labels.count / pairs.count + 1 }
    var position: Int { pairs.isEmpty ? 0 : labels.count % pairs.count }

    var current: (pair: ChoicePair, topID: String, bottomID: String)? {
        guard !pairs.isEmpty else { return nil }
        return BestShotRound.order(pairs, pass: pass)[position]
    }

    /// Forgets every answer and starts with new pairs.
    func start(_ pairs: [ChoicePair]) {
        saved = Saved(pairs: pairs, labels: [])
        write()
    }

    func record(_ choice: ChoiceLabel.Choice) {
        guard let current, var saved else { return }
        saved.labels.append(
            ChoiceLabel(
                pairID: current.pair.id, pass: pass, topID: current.topID, bottomID: current.bottomID, choice: choice,
                labeledAt: Date()))
        self.saved = saved
        write()
    }

    func undo() {
        guard var saved, !saved.labels.isEmpty else { return }
        saved.labels.removeLast()
        self.saved = saved
        write()
    }

    private func write() {
        do {
            try JSONEncoder().encode(saved).write(
                to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { failed = true }
    }
}

/// Shows two photos from the same group and asks which one to keep.
struct BestShotView: View {
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var store: BestShotStore
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: ZoomRequest?
    @State private var restarting = false
    /// Set after a pass ends, so the next pass starts only when the person is ready.
    @State private var resting = false

    struct ZoomRequest: Identifiable {
        let top: Shot
        let bottom: Shot
        let showTop: Bool
        var id: String { top.id + bottom.id }
    }

    init(directory: URL) {
        _store = StateObject(wrappedValue: BestShotStore(directory: directory))
    }

    private var shots: [String: Shot] {
        Dictionary(library.scanned.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.pairs.isEmpty {
                    StudioState(
                        symbol: "photo.on.rectangle", title: "No groups to compare",
                        detail: "Scan Photos first. Pairs come from your groups of similar photos."
                    ).padding(.horizontal, 20)
                } else if resting {
                    ScrollView {
                        StudioState(
                            symbol: "checkmark", title: "Pass \(store.pass - 1) done",
                            detail: "The next pass shows the same pairs in a new order, some swapped top to bottom."
                        ).padding(.horizontal, 20)
                        Button("Start pass \(store.pass)") { resting = false }.buttonStyle(PrimaryButton())
                            .padding(.horizontal)
                    }
                } else if let current = store.current, let top = shots[current.topID],
                    let bottom = shots[current.bottomID]
                {
                    ScrollView { question(top: top, bottom: bottom) }
                } else {
                    StudioState(
                        symbol: "exclamationmark.triangle", title: "A photo in this test is gone",
                        detail: "Start over to pick new pairs."
                    ).padding(.horizontal, 20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.paper.ignoresSafeArea())
            .toolbarBackground(Color.paper, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle(
                store.pairs.isEmpty
                    ? "Best photo" : "Pass \(store.pass) · \(store.position + 1) of \(store.pairs.count)"
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Undo") {
                        resting = false
                        store.undo()
                    }.disabled(store.labels.isEmpty)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button("Start over with new pairs", role: .destructive) { restarting = true }
                }
            }
            .alert("Start over?", isPresented: $restarting) {
                Button("Start over", role: .destructive) {
                    resting = false
                    store.start(BestShotRound.pairs(from: library.groups))
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your answers in this test are deleted and new pairs are chosen. Your photos are not changed.")
            }
            .alert("Your answer could not be saved.", isPresented: $store.failed) { Button("OK") {} }
            .fullScreenCover(item: $zoom) { request in
                CompareZoomView(top: request.top, bottom: request.bottom, showTop: request.showTop) { choice in
                    choose(choice)
                }
            }
        }
        .task {
            if store.saved == nil { store.start(BestShotRound.pairs(from: library.groups)) }
        }
    }

    @ViewBuilder private func question(top: Shot, bottom: Shot) -> some View {
        VStack(spacing: 12) {
            StudioHeading("Choose the better photo", size: 28)
            Text("Which photo would you keep? Look at sharpness, eyes and expression. Tap a photo to zoom.")
                .font(.footnote).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            photo(top, label: "Top") { zoom = ZoomRequest(top: top, bottom: bottom, showTop: true) }
            photo(bottom, label: "Bottom") { zoom = ZoomRequest(top: top, bottom: bottom, showTop: false) }
            AdaptiveStack(spacing: 8) {
                Button("Top") { choose(.top) }.buttonStyle(PrimaryButton())
                Button("Bottom") { choose(.bottom) }.buttonStyle(PrimaryButton())
            }
            Button("Can't decide, they are equally good") { choose(.equal) }
                .buttonStyle(StudioPillButton())
        }
        .padding()
        .id(top.id + bottom.id)
    }

    private func photo(_ shot: Shot, label: String, open: @escaping () -> Void) -> some View {
        PreviewImage(shot: shot).frame(maxWidth: .infinity).frame(maxHeight: 250)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            .accessibilityLabel("\(label) photo")
            .accessibilityHint("Opens it full screen to zoom")
            .accessibilityAddTraits(.isButton)
    }

    private func choose(_ choice: ChoiceLabel.Choice) {
        store.record(choice)
        if store.position == 0 { resting = true }
    }
}

/// Both photos full screen at a higher resolution. Pinch or double-tap to zoom; switching between
/// Top and Bottom keeps the zoom and position, so the same detail can be compared directly.
struct CompareZoomView: View {
    let top: Shot
    let bottom: Shot
    let onChoose: (ChoiceLabel.Choice) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showTop: Bool
    @State private var images: [String: UIImage] = [:]
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    init(top: Shot, bottom: Shot, showTop: Bool, onChoose: @escaping (ChoiceLabel.Choice) -> Void) {
        self.top = top
        self.bottom = bottom
        self.onChoose = onChoose
        _showTop = State(initialValue: showTop)
    }

    private var shown: Shot { showTop ? top : bottom }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.studioDark.ignoresSafeArea()
                if let image = images[shown.id] {
                    Image(uiImage: image).resizable().scaledToFit()
                        .scaleEffect(scale).offset(offset)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                MagnifyGesture()
                    .onChanged { value in scale = min(8, max(1, baseScale * value.magnification)) }
                    .onEnded { _ in
                        baseScale = scale
                        if scale == 1 { resetPosition() }
                    }
                    .simultaneously(
                        with: DragGesture()
                            .onChanged { value in
                                guard scale > 1 else { return }
                                offset = CGSize(
                                    width: baseOffset.width + value.translation.width,
                                    height: baseOffset.height + value.translation.height)
                            }
                            .onEnded { _ in baseOffset = offset })
            )
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if scale > 1 {
                        scale = 1
                        baseScale = 1
                        resetPosition()
                    } else {
                        scale = 3
                        baseScale = 3
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Photo", selection: $showTop) {
                        Text("Top").tag(true)
                        Text("Bottom").tag(false)
                    }.pickerStyle(.segmented).frame(width: 180)
                }
                ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() } }
                ToolbarItem(placement: .bottomBar) {
                    Button("Keep \(showTop ? "Top" : "Bottom")") {
                        onChoose(showTop ? .top : .bottom)
                        dismiss()
                    }.buttonStyle(PrimaryButton(onDark: true))
                }
            }
            .toolbarBackground(Color.studioDark, for: .navigationBar, .bottomBar)
            .toolbarBackground(.visible, for: .navigationBar, .bottomBar)
            .toolbarColorScheme(.dark, for: .navigationBar, .bottomBar)
        }
        .task {
            for shot in [shown, showTop ? bottom : top] { images[shot.id] = await Self.load(shot) }
        }
    }

    private func resetPosition() {
        offset = .zero
        baseOffset = .zero
    }

    /// A 2,048-pixel image from Photos, sharp enough to judge eyes and focus when zoomed.
    private static func load(_ shot: Shot) async -> UIImage? {
        guard let identifier = shot.assetIdentifier,
            let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
        else { return nil }
        return try? await PhotoLibrary.preview(asset, side: 2048)
    }
}
