import SwiftUI

/// Groups one at a time as cards. Swipe left to keep the suggested photo and clear the rest,
/// swipe right to keep every photo. Nothing is deleted here: cleared photos wait on Home.
struct SwipeReviewView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var skipped: Set<String> = []
    @State private var undo: [Step] = []
    @State private var drag: CGSize = .zero
    @State private var leaving: Decision?
    @State private var comparing: String?

    enum Decision { case clear, keepAll, skip }

    private struct Step {
        let groupID: String
        let decision: Decision
        let kept: Set<String>
    }

    /// Groups still to decide, leaving out those where a left swipe would clear nothing because
    /// every other photo is a favorite or edited. Those stay in the list on Home.
    private var waiting: [PhotoGroup] {
        store.pendingGroups.filter { group in
            !skipped.contains(group.id) && group.clearable.contains { $0.id != group.bestID }
        }
    }
    private let threshold: CGFloat = 110

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let group = waiting.first {
                    Text("\(waiting.count) \(waiting.count == 1 ? "group" : "groups") left")
                        .font(.subheadline).foregroundStyle(Color.muted).accessibilityIdentifier("swipe-left-count")
                    ZStack {
                        if waiting.count > 1 {
                            card(waiting[1]).scaleEffect(0.95).offset(y: 14).opacity(0.6).allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        card(group)
                            .overlay(alignment: .top) { stamp(for: group) }
                            .offset(x: drag.width, y: drag.height * 0.2)
                            .rotationEffect(.degrees(Double(drag.width / 22)))
                            .gesture(
                                DragGesture()
                                    .onChanged { drag = $0.translation }
                                    .onEnded { value in
                                        if value.translation.width < -threshold {
                                            decide(.clear, group)
                                        } else if value.translation.width > threshold {
                                            decide(.keepAll, group)
                                        } else {
                                            withAnimation(.spring) { drag = .zero }
                                        }
                                    }
                            )
                            .onTapGesture { comparing = group.id }
                            .accessibilityElement(children: .combine)
                            .accessibilityHint("Double-tap to compare the photos")
                            .accessibilityAction { comparing = group.id }
                            .accessibilityAction(named: clearTitle(group)) { decide(.clear, group) }
                            .accessibilityAction(named: "Keep all photos") { decide(.keepAll, group) }
                            .accessibilityAction(named: "Skip") { decide(.skip, group) }
                            .accessibilityIdentifier("swipe-card")
                            .id(group.id)
                            .transition(.identity)
                    }
                    .frame(maxHeight: .infinity)
                    buttons(group)
                } else {
                    Spacer()
                    Image(systemName: "checkmark").font(.title.weight(.semibold)).frame(width: 64, height: 64)
                        .background(Color.sage, in: RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true)
                    Text(skipped.isEmpty ? "Every group is decided." : "You went through every group.")
                        .font(.title2.weight(.medium)).multilineTextAlignment(.center)
                        .accessibilityIdentifier("swipe-done")
                    Text(
                        store.queuedGroups.isEmpty
                            ? "Nothing waits to be cleared."
                            : "Cleared photos wait on Home. Delete them there when you are ready."
                    ).font(.subheadline).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    if !skipped.isEmpty {
                        Button {
                            skipped = []
                        } label: {
                            Text("Show the \(skipped.count) skipped again").tapTarget()
                        }
                    }
                    Spacer()
                    Button("Back to Home") { dismiss() }.buttonStyle(PrimaryButton())
                }
            }
            .padding(20)
            .foregroundStyle(Color.ink)
            .background(Color.paper.ignoresSafeArea())
            .navigationTitle("Swipe").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Undo") { undoLast() }.disabled(undo.isEmpty || store.deleting)
                        .accessibilityIdentifier("swipe-undo")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("swipe-close")
                }
            }
            .tint(Color.ink)
        }
        .fullScreenCover(item: Binding(get: { comparing.map(Comparing.init) }, set: { comparing = $0?.id })) { item in
            let group = store.groups.first { $0.id == item.id }
            GroupZoomView(groupID: item.id, startAt: group?.shots.firstIndex { $0.id == group?.bestID } ?? 0)
                .environmentObject(store)
        }
    }

    private struct Comparing: Identifiable { let id: String }

    private func clearTitle(_ group: PhotoGroup) -> String {
        let count = group.clearable.filter { $0.id != group.bestID }.count
        return "Keep 1 · Clear \(count)"
    }

    /// Every photo of the group at once, so the card reads as a group rather than one photo.
    /// The suggested photo is first and marked; the others are the ones a left swipe clears.
    private func card(_ group: PhotoGroup) -> some View {
        let best = group.shots.first { $0.id == group.bestID } ?? group.shots[0]
        let ordered = [best] + group.shots.filter { $0.id != best.id }
        let shown = Array(ordered.prefix(6))
        let hidden = ordered.count - shown.count
        let columns = shown.count <= 2 ? shown.count : 2
        let rows = Int((Double(shown.count) / Double(columns)).rounded(.up))
        return VStack(alignment: .leading, spacing: 12) {
            GeometryReader { space in
                let spacing: CGFloat = 6
                let width = (space.size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
                let height = (space.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)
                VStack(spacing: spacing) {
                    ForEach(0..<rows, id: \.self) { row in
                        HStack(spacing: spacing) {
                            ForEach(row * columns..<min(row * columns + columns, shown.count), id: \.self) { position in
                                let shot = shown[position]
                                tile(shot, isBest: shot.id == best.id, more: position == shown.count - 1 ? hidden : 0)
                                    .frame(width: width, height: height)
                            }
                            if row == rows - 1 && shown.count % columns != 0 { Spacer(minLength: 0) }
                        }
                    }
                }
            }
            HStack {
                Text(group.title).font(.headline)
                Spacer()
                let bytes = group.clearable.filter { $0.id != best.id }.bytes
                Text(
                    bytes > 0
                        ? "\(group.shots.count) photos · frees \(PhotoSizes.text(bytes))"
                        : "\(group.shots.count) photos"
                )
                .font(.caption).foregroundStyle(Color.muted)
            }
        }
        .padding(14)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.ink.opacity(0.06)))
    }

    private func tile(_ shot: Shot, isBest: Bool, more: Int) -> some View {
        // The photo fills a cell of fixed size and is cut to it, whatever its shape.
        Color.soft
            .overlay { PreviewImage(shot: shot, contentMode: .fill) }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(isBest ? Color.ink : .clear, lineWidth: 3))
            .overlay(alignment: .topLeading) {
                if isBest {
                    Label("Keep", systemImage: "checkmark").font(.caption.weight(.semibold)).padding(.horizontal, 8)
                        .padding(.vertical, 5).background(Color.sage, in: Capsule()).padding(8)
                } else if let protection = shot.protection {
                    Label(protection, systemImage: shot.protectionIcon).font(.caption2.weight(.semibold))
                        .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4)
                        .background(.black.opacity(0.5), in: Capsule()).padding(8)
                }
            }
            .overlay {
                if more > 0 {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.45))
                        Text("+\(more)").font(.title2.weight(.semibold)).foregroundStyle(.white)
                    }
                }
            }
    }

    /// The label that appears while a card is dragged, so the outcome is clear before letting go.
    @ViewBuilder private func stamp(for group: PhotoGroup) -> some View {
        let progress = min(1, abs(drag.width) / threshold)
        if drag.width < -12 {
            Text(clearTitle(group)).font(.headline).foregroundStyle(.white).padding(.horizontal, 14).padding(
                .vertical, 8
            )
            .background(Color.danger, in: Capsule()).opacity(progress).padding(.top, 24)
        } else if drag.width > 12 {
            Text("Keep all").font(.headline).padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color.sage, in: Capsule()).opacity(progress).padding(.top, 24)
        }
    }

    private func buttons(_ group: PhotoGroup) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    decide(.clear, group)
                } label: {
                    Label(clearTitle(group), systemImage: "arrow.left").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButton(destructive: true)).accessibilityIdentifier("swipe-clear")
                Button {
                    decide(.keepAll, group)
                } label: {
                    Label("Keep all", systemImage: "arrow.right").labelStyle(TrailingIcon()).frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButton()).accessibilityIdentifier("swipe-keep-all")
            }
            .disabled(store.deleting)
            Button {
                decide(.skip, group)
            } label: {
                Text("Skip for now").tapTarget()
            }.font(.subheadline).accessibilityIdentifier("swipe-skip")
        }
    }

    private func decide(_ decision: Decision, _ group: PhotoGroup) {
        undo.append(Step(groupID: group.id, decision: decision, kept: group.kept))
        let direction: CGFloat = decision == .keepAll ? 1 : -1
        withAnimation(.easeIn(duration: 0.18)) { drag = CGSize(width: direction * 600, height: 40) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            switch decision {
            case .clear: store.queue(groupID: group.id, kept: [group.bestID])
            case .keepAll: store.queue(groupID: group.id, kept: Set(group.shots.map(\.id)))
            case .skip: skipped.insert(group.id)
            }
            drag = .zero
        }
    }

    private func undoLast() {
        guard let step = undo.popLast() else { return }
        if step.decision == .skip {
            skipped.remove(step.groupID)
        } else {
            store.reopen(groupID: step.groupID, kept: step.kept, open: false)
        }
        // Every group before the current card is decided or skipped, so the undone one comes back on top.
    }
}

private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon
        }
    }
}
