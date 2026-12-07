import SwiftUI

/// The choices made for one group in the list review preview: photos set aside straight from
/// the list, and photos marked to keep in Compare. Nothing here touches Photos; saving only
/// moves the unmarked photos to Ready to clear.
struct CompareDraft: Equatable {
    /// Photos the person dismissed in the list without opening them. Favorites and edited
    /// photos are never set aside.
    var setAside: Set<String> = []
    var marked: Set<String> = []
    /// The photo last shown in Compare, so leaving and coming back returns to it.
    var inspected: String?
    /// Set when the person cleared every mark in Compare themselves, so coming back keeps that
    /// choice instead of marking the suggestion again. Setting a photo aside in the list resets it.
    var emptiedInCompare = false

    /// The photos Compare walks through: everything not set aside. When every photo was set
    /// aside, Compare still shows them all, so the person can change their mind.
    static func candidates(_ group: PhotoGroup, setAside: Set<String>) -> [Shot] {
        // Suggested first, as on the card, so Compare opens on the first photo of the strip.
        let left = group.suggestedFirst.filter { !setAside.contains($0.id) }
        return left.isEmpty ? group.suggestedFirst : left
    }

    /// Compare reopens on the photo the person last looked at. A new draft opens on the suggested
    /// photo when it is marked, even if a Favorite comes before it in the group; otherwise on the
    /// first marked photo.
    static func openingIndex(shots: [Shot], bestID: String, marked: Set<String>, inspected: String? = nil) -> Int {
        if let inspected, let last = shots.firstIndex(where: { $0.id == inspected }) { return last }
        if marked.contains(bestID), let best = shots.firstIndex(where: { $0.id == bestID }) { return best }
        return shots.firstIndex { marked.contains($0.id) } ?? 0
    }

    /// Compare starts with the suggested photo marked, unless it was set aside; then with the
    /// first photo still in play. Protected photos are always marked.
    static func start(_ group: PhotoGroup, setAside: Set<String>) -> CompareDraft {
        let shots = candidates(group, setAside: setAside)
        let first = shots.contains { $0.id == group.bestID } ? group.bestID : shots.first?.id
        return CompareDraft(setAside: setAside, marked: Set([first].compactMap { $0 }).union(group.protectedIDs))
    }

    /// What Save keeps: the marked photos and the protected ones. Set-aside photos are never
    /// kept, even if they were marked before being set aside.
    func kept(in group: PhotoGroup) -> Set<String> {
        marked.subtracting(setAside).union(group.protectedIDs).intersection(group.shots.map(\.id))
    }

    /// How many photos Save sends to Ready to clear.
    func clearing(in group: PhotoGroup) -> Int { group.shots.count - kept(in: group).count }

    /// Before Compare opens: if setting photos aside left nothing marked, mark the suggestion
    /// again, or the first photo still in play.
    mutating func prepare(for group: PhotoGroup) {
        if !emptiedInCompare && marked.subtracting(setAside).subtracting(group.protectedIDs).isEmpty {
            self = CompareDraft.start(group, setAside: setAside)
        }
    }

    /// Sets a photo aside from the list, or brings it back.
    mutating func toggleAside(_ shot: Shot) {
        guard !shot.protected else { return }
        if setAside.remove(shot.id) == nil { setAside.insert(shot.id) }
        emptiedInCompare = false
    }

    /// Marks a photo Keep in Compare or Zoom, or clears the mark. Protected photos stay kept.
    mutating func toggleMark(_ shot: Shot, in group: PhotoGroup) {
        guard !shot.protected else { return }
        if marked.remove(shot.id) == nil { marked.insert(shot.id) }
        emptiedInCompare = marked.subtracting(setAside).subtracting(group.protectedIDs).isEmpty
    }

    /// What the label on the large photo says, so a mark is never only a checkmark.
    static func status(of shot: Shot, kept: Bool) -> String {
        if let protection = shot.protection { return "\(protection) · always kept" }
        return kept ? "Kept" : "To clear"
    }
}

/// Compare in the list review preview: one large photo, a strip of the group's photos to drag
/// across, and a Keep mark on the photo itself. Only the Save button saves: a swipe up used to,
/// and it could queue a group by accident.
struct GroupCompareView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let group: PhotoGroup
    @Binding var draft: CompareDraft
    let openQueue: () -> Void

    @State private var index = 0
    @State private var drag: CGSize = .zero
    @State private var zooming = false
    /// The photo Zoom showed last, so Compare is on it when Zoom closes.
    @State private var zoomedID: String?
    @State private var clearingAll = false
    /// The thumbnail held in the centre of the strip; follows `index` both ways.
    @State private var centred: Int?

    private var shots: [Shot] { CompareDraft.candidates(group, setAside: draft.setAside) }
    private var shot: Shot { shots[min(index, shots.count - 1)] }
    private var kept: Set<String> { draft.kept(in: group) }
    private var clearing: Int { draft.clearing(in: group) }
    private var asideCount: Int { group.shots.count - shots.count }
    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.2) }

    var body: some View {
        VStack(spacing: 14) {
            header.layoutPriority(1)
            photo
            if shots.count > 1 { scrubber }
            footer
        }
        .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 10)
        .foregroundStyle(Color.paper)
        .background(Color.studioDark.ignoresSafeArea())
        .onAppear {
            Timing.mark("Compare shown")
            // A group reached from the previous one may have photos set aside in the list.
            draft.prepare(for: group)
            index = CompareDraft.openingIndex(
                shots: shots, bestID: group.bestID, marked: draft.marked, inspected: draft.inspected)
            // The strip starts on that photo at once, rather than sliding to it as Compare opens.
            centred = index
        }
        .fullScreenCover(
            isPresented: $zooming,
            onDismiss: {
                if let zoomedID, let position = shots.firstIndex(where: { $0.id == zoomedID }) { index = position }
                zoomedID = nil
            }
        ) {
            GroupZoomView(
                groupID: group.id, startAt: group.suggestedFirst.firstIndex { $0.id == shot.id } ?? 0,
                isKept: { kept.contains($0.id) },
                toggle: { item in
                    // A photo kept in zoom comes back into Compare if it was set aside.
                    draft.setAside.remove(item.id)
                    draft.toggleMark(item, in: group)
                },
                onShow: { zoomedID = $0 }
            )
            .environmentObject(store)
        }
        .confirmationDialog(
            "Send all \(group.clearable.count) photos to Ready to clear?", isPresented: $clearingAll,
            titleVisibility: .visible
        ) {
            Button("Send all \(group.clearable.count)", role: .destructive) { save() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("No photo in this group is marked Keep. Nothing is deleted until you confirm in Ready to clear.")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                store.currentID = nil
            } label: {
                Image(systemName: "chevron.left").tapTarget(width: 44)
                    .background(Color.studioPanel, in: Circle())
            }
            .accessibilityLabel("Groups")
            VStack(spacing: 2) {
                Text(group.name).font(.headline).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("review-title")
                Text(shots.count > 1 ? "\(index + 1) of \(shots.count)" : "1 photo")
                    .font(.caption.monospacedDigit()).foregroundStyle(Color.studioMuted)
                    .accessibilityIdentifier("compare-position")
            }
            .frame(maxWidth: .infinity)
            StudioQueueButton(
                count: store.queuedGroups.reduce(0) { $0 + $1.extras.count },
                onDark: true, identifier: "review-open-queue", open: openQueue
            )
        }
        .buttonStyle(.plain)
    }

    private var photo: some View {
        Color.studioPanel
            // The photo fills the whole frame, so the buttons sit on the photo, not on a band beside it.
            // Zoom shows it uncropped.
            .overlay {
                // A filled photo spills past the frame before it is clipped; it must not take
                // taps meant for the header or the strip.
                PreviewImage(shot: shot, contentMode: .fill).id(shot.id)
                    .transition(reduceMotion ? .identity : .opacity)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .contentShape(RoundedRectangle(cornerRadius: 28))
            .overlay(alignment: .topLeading) {
                if shot.id == group.bestID {
                    Label(group.isDemo ? "Demo pick" : "Suggested", systemImage: "sparkles")
                        .studioPhotoTag()
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomLeading) {
                // Words beside the circle, so Suggested, Kept, always kept and To clear never
                // share one checkmark.
                Label(
                    CompareDraft.status(of: shot, kept: kept.contains(shot.id)),
                    systemImage: shot.protected
                        ? shot.protectionIcon : kept.contains(shot.id) ? "checkmark" : "tray.and.arrow.down"
                )
                .studioPhotoTag()
                // VoiceOver hears the same state as the Keep button's value.
                .accessibilityHidden(true)
            }
            .overlay(alignment: .topTrailing) {
                Button {
                    zooming = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").tapTarget(width: 44)
                        .background(Color.studioDark.opacity(0.85), in: Circle())
                }
                .buttonStyle(.plain).padding(8)
                .accessibilityLabel("Zoom in").accessibilityIdentifier("zoom-open")
            }
            .overlay(alignment: .bottomTrailing) { keepButton.padding(8) }
            .offset(x: drag.width)
            .onTapGesture(perform: toggleKeep)
            .gesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { if !reduceMotion { drag = $0.translation } }
                    .onEnded(swiped)
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel(shot.id == group.bestID ? "Suggested photo, \(shot.label)" : shot.label)
            .accessibilityIdentifier("compare-photo")
    }

    /// The photo itself is the switch: tapping it marks it Keep or clears the mark. The circle
    /// in the corner only shows the state, as selection does in Photos; VoiceOver reaches it as
    /// the Keep button.
    private var keepButton: some View {
        let isKept = kept.contains(shot.id)
        return Button(action: toggleKeep) {
            let symbol = shot.protected ? shot.protectionIcon : isKept ? "checkmark" : nil
            ZStack {
                Circle().fill(symbol != nil ? Color.paper : Color.studioDark.opacity(0.35))
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(Color.ink)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 30, height: 30)
            .overlay { Circle().strokeBorder(Color.paper, lineWidth: 2) }
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .tapTarget(width: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(shot.protected)
        .accessibilityLabel(shot.protection.map { "\($0), always kept" } ?? "Keep")
        .accessibilityValue(isKept ? "Kept" : "Will be cleared")
        .accessibilityIdentifier("compare-keep")
        .sensoryFeedback(.selection, trigger: draft.marked)
    }

    private func toggleKeep() {
        guard !shot.protected else { return }
        withAnimation(motion) { draft.toggleMark(shot, in: group) }
    }

    /// Like the strip in Photos: equal square thumbnails, the current one held in the centre.
    /// Sliding the strip snaps from photo to photo and switches the large photo; tapping a
    /// thumbnail brings it to the centre.
    private var scrubber: some View {
        GeometryReader { proxy in
            let inset = max((proxy.size.width - Self.thumb) / 2, 0)
            ScrollView(.horizontal) {
                HStack(spacing: Self.thumbSpacing) {
                    ForEach(Array(shots.enumerated()), id: \.offset) { offset, item in
                        thumbnail(item, current: offset == index)
                            .onTapGesture { withAnimation(motion) { index = offset } }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, inset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $centred, anchor: .center)
            .scrollIndicators(.hidden)
        }
        .frame(height: Self.thumb)
        // Runs edge to edge, past the screen's side margins, as the strip in Photos does.
        .padding(.horizontal, -20)
        .onChange(of: centred) { _, value in
            if let value, value != index { withAnimation(motion) { index = value } }
        }
        .onChange(of: index) { _, value in
            draft.inspected = shots[min(value, shots.count - 1)].id
            if centred != value { withAnimation(motion) { centred = value } }
        }
        .sensoryFeedback(.selection, trigger: index)
        // VoiceOver reads the strip as one adjustable control. It lives on a clear overlay so its
        // frame is the visible strip, not the whole scrolling row.
        .accessibilityHidden(true)
        .overlay { scrubberAccessibility }
    }

    private var scrubberAccessibility: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Photo position")
            .accessibilityValue("\(index + 1) of \(shots.count)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: index = min(index + 1, shots.count - 1)
                case .decrement: index = max(index - 1, 0)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("compare-scrubber")
    }

    static let thumb: CGFloat = 52
    static let thumbSpacing: CGFloat = 4

    private func thumbnail(_ item: Shot, current: Bool) -> some View {
        Color.studioPanel
            .overlay { PreviewImage(shot: item, contentMode: .fill) }
            .frame(width: Self.thumb, height: Self.thumb)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(current ? Color.paper : .clear, lineWidth: 2)
            }
            .overlay(alignment: .bottomTrailing) {
                if kept.contains(item.id) {
                    Image(systemName: item.protected ? item.protectionIcon : "checkmark").studioBadge(onDark: true)
                }
            }
            .opacity(current || kept.contains(item.id) ? 1 : 0.55)
            .contentShape(Rectangle())
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Button {
                if kept.isEmpty { clearingAll = true } else { save() }
            } label: {
                Text(clearing > 0 ? "Save · \(clearing) to clear" : "Save · Keep all")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(PrimaryButton(onDark: true))
            .disabled(store.deleting || !store.pending.isEmpty)
            .accessibilityIdentifier("finish-group")
            .accessibilityHint("Unmarked photos go to Ready to clear and the next group opens. Nothing is deleted yet.")
            Text(footnote).font(.caption).foregroundStyle(Color.studioMuted)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("compare-footnote")
        }
        // The photo gives up space first, so the buttons never clip at large text sizes.
        .layoutPriority(1)
    }

    private var footnote: String {
        let swipe = "Tap the photo to keep or clear it. Swipe sideways to compare."
        guard asideCount > 0 else { return swipe }
        let aside = asideCount == 1 ? "1 photo set aside in the list" : "\(asideCount) photos set aside in the list"
        return "\(swipe) \(aside) also go to Ready to clear."
    }

    private func swiped(_ value: DragGesture.Value) {
        let move = value.translation
        withAnimation(motion) { drag = .zero }
        if move.width < -60 {
            withAnimation(motion) { index = min(index + 1, shots.count - 1) }
        } else if move.width > 60 {
            withAnimation(motion) { index = max(index - 1, 0) }
        }
    }

    private func save() {
        guard !store.deleting, store.pending.isEmpty else { return }
        let decision = kept
        // A fresh draft afterwards, so a group put back from Ready to clear starts anew.
        draft = CompareDraft()
        // Saving opens the next group still to review; after the last one, Home's list returns.
        store.queue(groupID: group.id, kept: decision)
    }
}
