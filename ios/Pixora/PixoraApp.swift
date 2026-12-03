import SwiftUI
import Photos
import PhotosUI

extension Color {
    static let paper = Color(red: 0.975, green: 0.976, blue: 0.951)
    static let ink = Color(red: 0.17, green: 0.24, blue: 0.19)
    static let sage = Color(red: 0.87, green: 0.93, blue: 0.72)
    static let soft = Color(red: 0.93, green: 0.95, blue: 0.89)
}
struct PrimaryButton: ButtonStyle {
    var destructive = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
            .background(destructive ? Color(red: 0.64, green: 0.29, blue: 0.23) : .sage)
            .foregroundStyle(destructive ? .white : .ink).clipShape(RoundedRectangle(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
@main struct PixoraApp: App {
    @StateObject private var store = LibraryStore()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).tint(.ink).preferredColorScheme(.light)
                .onChange(of: phase) { _, value in if value != .active { store.pause() } }
                .task { store.recover() }
        }
    }
}
struct RootView: View {
    @EnvironmentObject private var store: LibraryStore
    // Off until the person agrees: photos must not reach a third-party AI without consent
    // (App Store guideline 5.1.2(i)). A new key, so devices that saved the old default start off too.
    @AppStorage("automaticAIConsented") private var automatic = false
    @AppStorage("similarityLevel") private var level = SimilarityLevel.standard
    @AppStorage("backendURL") private var backend = RootView.defaultBackend
    @State private var settings = false
    @State private var serverToken = ""
    @State private var demoConfirmation = false
    @State private var calibrating = false
    @State private var choosingBest = false
    @State private var clearConfirmation = false
    static var defaultBackend: String {
        #if targetEnvironment(simulator)
            return "http://localhost:5173"
        #else
            return ""
        #endif
    }
    var body: some View {
        ZStack {
            Color.paper.ignoresSafeArea()
            if let group = store.current { ReviewView(group: group).id(group.id) } else { home }
        }
        .foregroundStyle(Color.ink)
        .sheet(isPresented: $settings) { settingsView.onAppear { serverToken = ServerCredential.read() } }
        .alert(
            "A little attention needed",
            isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })
        ) {
            Button("OK") { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
    }
    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("pixora✦").font(.system(size: 31, weight: .semibold, design: .rounded))
                        .accessibilityIdentifier("home-title")
                    Spacer()
                    Button {
                        settings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                    }.accessibilityLabel("Settings")
                }
                VStack(alignment: .leading, spacing: 16) {
                    Label("Your photos, your space", systemImage: "photo.on.rectangle.angled").font(.headline)
                    Text("Sort all the photos you let Pixora see. Limited Photos access is supported.").font(
                        .subheadline
                    ).foregroundStyle(.secondary)
                    Button {
                        store.scan(automatic: automatic, backend: backend, level: level)
                    } label: {
                        Label(
                            store.groups.isEmpty ? "Choose Photos" : "Scan Photos again",
                            systemImage: "photo.badge.plus")
                    }.buttonStyle(PrimaryButton()).disabled(store.scanning)
                    Toggle("Automatically analyze with AI", isOn: $automatic).font(.subheadline)
                    Text(
                        automatic
                            ? "Resized photos in similar groups are sent to OpenAI through your AI server. API usage may incur charges. Originals stay on your iPhone."
                            : "Local grouping only. You can run AI analysis later."
                    ).font(.caption).foregroundStyle(.secondary)
                    if store.limited {
                        Button("Manage selected photos") {
                            if let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                                .first?.windows.first,
                                let controller = window.rootViewController
                            {
                                // Scan again once the selection changes, so new photos show up without
                                // a second tap.
                                PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller) { _ in
                                    Task { @MainActor in
                                        store.scan(automatic: automatic, backend: backend, level: level)
                                    }
                                }
                            }
                        }.font(.subheadline)
                    }
                }.padding(20).background(Color.soft, in: RoundedRectangle(cornerRadius: 22))
                if let summary = store.lastScan, !store.scanning {
                    Text(summary.text).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("last-scan")
                }
                if let activity = store.activity {
                    HStack {
                        ProgressView()
                        Text(activity).font(.caption)
                        Spacer()
                        Button(store.scanning ? "Cancel" : "Pause") {
                            if store.scanning { store.cancelScan() } else { store.pause() }
                        }
                    }.padding().background(Color.soft, in: RoundedRectangle(cornerRadius: 16))
                }
                if !store.scanning {
                    if store.groups.isEmpty && !store.scanned.isEmpty {
                        ScannedPhotosView(shots: store.scanned, level: level)
                    } else if store.groups.isEmpty {
                        Text("Keep the best.\nLet the rest go.").font(.system(size: 40, weight: .medium)).tracking(-1.5)
                        Text("One moment. A few similar shots.\nKeep your favorites and clear the extras.")
                            .foregroundStyle(.secondary)
                        Button("Try the demo") { store.demo() }.buttonStyle(PrimaryButton())
                    } else if store.pendingGroups.isEmpty {
                        Image(systemName: "sparkles").font(.largeTitle).padding().background(
                            Color.sage, in: RoundedRectangle(cornerRadius: 20))
                        Text("All caught up.").font(.largeTitle).accessibilityIdentifier("all-caught-up")
                        Text("Your favorites stayed. Go make some new memories.").foregroundStyle(.secondary)
                        if store.groups.first?.isDemo == true {
                            Button("Try the demo again") { store.demo() }.buttonStyle(PrimaryButton())
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Keep the best.\nLet the rest go.").font(.system(size: 40, weight: .medium)).tracking(
                                -1.5)
                            Text("\(store.pendingGroups.count) groups ready for review").font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if store.failureCount > 0 {
                            Text(
                                "AI could not compare \(store.failureCount) \(store.failureCount == 1 ? "group" : "groups"). Their picks have not changed."
                            )
                            .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("ai-failure-count")
                        }
                        if !store.analyzing
                            && store.pendingGroups.contains(where: { !$0.isDemo && $0.shots.count > 1 && $0.ai == nil })
                        {
                            Button("Find Best shots with AI") { store.analyze(backend: backend) }.buttonStyle(
                                PrimaryButton())
                        }
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(Array(store.pendingGroups.prefix(30))) { group in
                                Button {
                                    store.currentID = group.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 12) {
                                        PreviewImage(
                                            shot: group.shots.first { $0.id == group.bestID } ?? group.shots[0],
                                            contentMode: .fill
                                        )
                                        .frame(height: 195).clipped().clipShape(
                                            RoundedRectangle(cornerRadius: 18))
                                        HStack {
                                            Text(group.title).font(.title3.weight(.medium))
                                            Spacer()
                                            Text("\(group.shots.count) photos").font(.caption).foregroundStyle(
                                                .secondary)
                                        }
                                        HStack {
                                            Text("Review this group").font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Image(systemName: "arrow.right")
                                        }.padding(16).background(Color.sage, in: RoundedRectangle(cornerRadius: 14))
                                    }.padding(16).background(Color.soft, in: RoundedRectangle(cornerRadius: 24))
                                }.buttonStyle(.plain).accessibilityIdentifier("group-\(group.id)")
                            }
                        }
                        if store.pendingGroups.count > 30 {
                            Text("The next groups appear as you finish reviewing.").font(.caption).foregroundStyle(
                                .secondary)
                        }
                    }
                }
                Label("You’re always in control of what stays.", systemImage: "checkmark.shield").font(.caption)
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }.padding(24)
        }
    }
    private var settingsView: some View {
        NavigationStack {
            Form {
                Section("AI server") {
                    TextField("https://your-ai-server.example", text: $backend).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().keyboardType(.URL)
                    SecureField("Server access token (not an OpenAI key)", text: $serverToken)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text(
                        "Use a server running Pixora’s /api/ai endpoints. Your OpenAI secret belongs on that server, never in the iPhone app. The simulator can use http://localhost:5173."
                    ).font(.caption)
                }
                Section("Group photos that are") {
                    Picker("Similarity", selection: $level) {
                        ForEach(SimilarityLevel.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.inline).labelsHidden().accessibilityIdentifier("similarity-level")
                    Text(level.detail).font(.caption)
                }
                .onChange(of: level) { _, value in store.regroup(level: value) }
                Section("Calibration") {
                    Button("Label photo pairs") { calibrating = true }.disabled(store.scanned.isEmpty)
                    Button("Choose the better photo") { choosingBest = true }.disabled(store.groups.isEmpty)
                    Text(
                        "Tell Pixora how alike some neighbouring photos are and which one you would keep. Your answers stay on this iPhone and are used to tune the similarity levels."
                    ).font(.caption)
                }
                Section("Your library") {
                    Text(
                        "Scans cover every image you allow Pixora to access. Photos analysed before are reused, so later scans only read new or edited ones. iCloud photos may need downloading."
                    )
                    Text(
                        "Only resized previews and review choices are cached on your device. Removing extras uses Apple Photos and its system confirmation. Deleted photos can be recovered in Recently Deleted."
                    )
                    Button("Clear scanned photos", role: .destructive) { clearConfirmation = true }
                        .disabled(store.scanning || store.deleting || (store.scanned.isEmpty && store.groups.isEmpty))
                        .accessibilityIdentifier("clear-scan")
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                Section("Preview") {
                    Button("Use demo photos") {
                        if store.hasRealProgress {
                            demoConfirmation = true
                        } else {
                            store.demo()
                            settings = false
                        }
                    }.disabled(store.scanning || store.deleting || store.pending != nil)
                    if store.pending != nil {
                        Text("A previous deletion needs verification. Scan Photos again before using demo photos.")
                            .font(.caption)
                    }
                }
            }
            .fullScreenCover(isPresented: $choosingBest) {
                BestShotView(directory: store.dataDirectory).environmentObject(store)
            }
            .fullScreenCover(isPresented: $calibrating) {
                CalibrationView(directory: store.dataDirectory).environmentObject(store)
            }
            .alert("Clear scanned photos?", isPresented: $clearConfirmation) {
                Button("Clear", role: .destructive) { store.clearScan() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "Pixora forgets its scan and your unfinished groups. Your photos are not changed or deleted. The next scan analyses every photo again."
                )
            }
            .alert("Replace your review with demo photos?", isPresented: $demoConfirmation) {
                Button("Replace", role: .destructive) {
                    store.demo()
                    settings = false
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your groups, picks and review progress in Pixora will be replaced. Your photos are not changed.")
            }
            .navigationTitle("Settings").toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        do {
                            try ServerCredential.save(serverToken)
                            settings = false
                        } catch { store.message = error.localizedDescription }
                    }
                }
            }
        }
    }
}

/// Shown when a scan found no similar photos, so it is clear which photos were checked.
struct ScannedPhotosView: View {
    let shots: [Shot]
    let level: SimilarityLevel
    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("No similar photos yet").font(.title2.weight(.medium))
            Text(
                "Pixora checked these \(shots.count) photos at the “\(level.title)” level and found no two alike. Try a looser level in Settings, or take a few shots of the same moment."
            ).font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(shots.sorted { ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }) { shot in
                    PreviewImage(shot: shot, contentMode: .fill)
                        .frame(minWidth: 0, maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                        .clipped().clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel(
                            shot.created.map { "Photo taken \($0.formatted(date: .abbreviated, time: .shortened))" }
                                ?? "Photo")
                }
            }.accessibilityIdentifier("scanned-photos")
        }
    }
}
