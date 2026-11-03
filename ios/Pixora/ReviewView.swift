import SwiftUI

struct ReviewView: View {
    @EnvironmentObject private var store: LibraryStore
    let group: PhotoGroup
    @State private var previewID: String?
    @State private var compare = false
    @State private var confirmation = false
    @State private var frozenKept = Set<String>()
    @State private var error: String?
    private var shot: Shot { group.shots.first { $0.id == (previewID ?? group.bestID) } ?? group.shots[0] }
    private var best: Shot { group.shots.first { $0.id == group.bestID } ?? group.shots[0] }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Button {
                        store.currentID = nil
                    } label: {
                        Label("Groups", systemImage: "arrow.left").frame(minHeight: 44)
                    }
                    Spacer()
                    Text("\(group.shots.count) photos").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Skip") {
                        let ids = store.pendingGroups.map(\.id)
                        if let index = ids.firstIndex(of: group.id), index + 1 < ids.count {
                            store.currentID = ids[index + 1]
                        } else {
                            store.currentID = nil
                        }
                    }.frame(minHeight: 44)
                }.font(.subheadline)
                Text("A MOMENT WORTH KEEPING").font(.caption2.weight(.semibold)).tracking(1.5).foregroundStyle(
                    .secondary)
                Text(group.title).font(.largeTitle.weight(.medium)).tracking(-1).accessibilityIdentifier("review-title")
                if let ai = group.ai {
                    VStack(alignment: .leading, spacing: 7) {
                        Label("Compared by AI", systemImage: "sparkles").font(.subheadline.weight(.semibold))
                        Text(ai.reason).font(.caption).foregroundStyle(.secondary)
                        Text(
                            ai.confidence == "low"
                                ? "Similar quality · AI is unsure" : "\(ai.confidence.capitalized) confidence · OpenAI"
                        ).font(.caption2).foregroundStyle(.secondary)
                    }.padding(16).background(Color.soft, in: RoundedRectangle(cornerRadius: 18))
                }
                if compare {
                    HStack(alignment: .top) {
                        photo(best, label: "Best shot")
                        photo(shot, label: "Preview")
                    }
                } else {
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: store.image(shot)).resizable().scaledToFit().frame(maxWidth: .infinity).frame(
                            height: 280
                        ).background(Color.soft)
                        if shot.id == group.bestID && group.shots.count > 1 {
                            Label(group.ai != nil || group.isDemo ? "Best shot" : "Suggested", systemImage: "sparkles")
                                .font(.caption.weight(.semibold)).padding(10).background(
                                    .regularMaterial, in: Capsule()
                                ).padding(12)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 22))
                }
                HStack {
                    Button {
                        store.toggle(shot, in: group.id)
                    } label: {
                        Label(
                            "Keep this photo",
                            systemImage: group.kept.contains(shot.id) ? "checkmark.circle.fill" : "circle"
                        ).frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .background(
                        group.kept.contains(shot.id) ? Color.sage : Color.soft, in: RoundedRectangle(cornerRadius: 14)
                    ).accessibilityIdentifier("keep-photo")
                    Button {
                        if !compare && shot.id == best.id, let other = group.shots.first(where: { $0.id != best.id }) {
                            previewID = other.id
                        }
                        compare.toggle()
                    } label: {
                        Image(systemName: compare ? "photo" : "rectangle.split.2x1").frame(width: 48, height: 48)
                    }.background(Color.soft, in: RoundedRectangle(cornerRadius: 14)).disabled(group.shots.count < 2)
                        .accessibilityLabel("Compare")
                }.font(.caption.weight(.medium))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(group.shots.enumerated()), id: \.element.id) { index, item in
                            Button {
                                previewID = item.id
                                compare = false
                            } label: {
                                ZStack(alignment: .bottomTrailing) {
                                    Image(uiImage: store.image(item)).resizable().scaledToFill().frame(
                                        width: 72, height: 88
                                    ).clipped()
                                    Image(systemName: group.kept.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(group.kept.contains(item.id) ? Color.ink : .white).padding(5)
                                        .background(.ultraThinMaterial, in: Circle()).padding(3)
                                }.clipShape(RoundedRectangle(cornerRadius: 12)).overlay(
                                    RoundedRectangle(cornerRadius: 12).stroke(
                                        item.id == shot.id ? Color.ink : .clear, lineWidth: 2))
                            }.accessibilityLabel("Preview photo \(index + 1)").accessibilityIdentifier(
                                "preview-\(index + 1)")
                        }
                    }.padding(3)
                }
                Text(shot.label).font(.caption2).foregroundStyle(.secondary)
                if group.isDemo {
                    Text("Demo pick · No real photos will be deleted.").font(.caption).foregroundStyle(.secondary)
                } else if group.ai == nil {
                    Text("Local sharpness suggestion. AI has not compared this group yet.").font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("You can keep more than one favorite.").font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                HStack {
                    Text("Keep \(group.kept.count)")
                    Spacer()
                    Text("Remove \(group.shots.count - group.kept.count)").foregroundStyle(.secondary)
                }.font(.caption)
                Button {
                    store.pause()
                    frozenKept = group.kept
                    if group.kept.count == group.shots.count { Task { await finish() } } else { confirmation = true }
                } label: {
                    Text(
                        group.kept.count == group.shots.count
                            ? "Keep all photos"
                            : "Keep \(group.kept.count) · Delete \(group.shots.count - group.kept.count)")
                }
                .buttonStyle(PrimaryButton()).disabled(group.kept.isEmpty || store.deleting).accessibilityIdentifier(
                    "finish-group")
                Text(
                    group.kept.isEmpty
                        ? "Choose at least one photo to keep." : "You’ll confirm before anything is deleted."
                ).font(.caption2).foregroundStyle(.secondary)
            }.padding(.horizontal, 24).padding(.vertical, 14).background(Color.paper)
        }
        .sheet(isPresented: $confirmation) { confirmationView.interactiveDismissDisabled(store.deleting) }
        .alert(
            "Could not finish this group", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
        ) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
        .onChange(of: group.bestID) { _, id in previewID = id }
    }
    private func photo(_ shot: Shot, label: String) -> some View {
        VStack {
            Image(uiImage: store.image(shot)).resizable().scaledToFit().frame(height: 240)
            Text(label).font(.caption)
        }.frame(maxWidth: .infinity)
    }
    private var confirmationView: some View {
        NavigationStack {
            VStack(spacing: 20) {
                List {
                    Section("Keep \(frozenKept.count)") {
                        ForEach(group.shots.filter { frozenKept.contains($0.id) }) { Text($0.label) }
                    }
                    Section("Delete \(group.shots.count - frozenKept.count)") {
                        ForEach(group.shots.filter { !frozenKept.contains($0.id) }) { Text($0.label) }
                    }
                    Section {
                        Text(
                            group.isDemo
                                ? "Demo only. Your photo library stays untouched."
                                : "Apple Photos will ask you to confirm deletion. Removed photos can be restored in Recently Deleted. Selected photos stay in your library."
                        ).font(.caption)
                    }
                }.scrollContentBackground(.hidden)
                if store.deleting { ProgressView("Waiting for Photos confirmation…") }
                Button {
                    Task { await finish() }
                } label: {
                    Text(
                        "Delete \(group.shots.count - frozenKept.count) \(group.shots.count - frozenKept.count == 1 ? "photo" : "photos")"
                    )
                }.buttonStyle(PrimaryButton(destructive: true)).disabled(store.deleting).padding(.horizontal, 24)
                    .accessibilityIdentifier("confirm-delete")
                Button("Back to your picks") { confirmation = false }.frame(minHeight: 44).disabled(store.deleting)
            }.padding(.bottom, 20).background(Color.paper).navigationTitle("Just the extras?")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
    private func finish() async {
        do {
            try await store.finish(groupID: group.id, kept: frozenKept)
            confirmation = false
        } catch {
            confirmation = false
            self.error = error.localizedDescription
        }
    }
}
