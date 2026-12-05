import Photos
import PhotosUI
import SwiftUI

extension Color {
    static let paper = Color(red: 0.975, green: 0.976, blue: 0.951)
    static let ink = Color(red: 0.17, green: 0.24, blue: 0.19)
    static let sage = Color(red: 0.87, green: 0.93, blue: 0.72)
    static let soft = Color(red: 0.93, green: 0.95, blue: 0.89)
    /// Secondary text. Darker than the system's secondary grey, so it stays readable (4.5:1) on
    /// paper, soft and sage.
    static let muted = Color(red: 0.29, green: 0.34, blue: 0.30)
    static let danger = Color(red: 0.64, green: 0.29, blue: 0.23)
}
struct PrimaryButton: ButtonStyle {
    var destructive = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
            .background(destructive ? Color.danger : .sage)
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
                .onChange(of: phase) { _, value in
                    if value == .active { store.refreshAccess() } else { store.pause() }
                }
                .task { store.recover() }
        }
    }
}
struct RootView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.openURL) private var openURL
    // Off until the person agrees: photos must not reach a third-party AI without consent
    // (App Store guideline 5.1.2(i)). A new key, so devices that saved the old default start off too.
    @AppStorage("automaticAIConsented") private var automatic = false
    @AppStorage("similarityLevel") private var level = SimilarityLevel.standard
    @AppStorage("backendURL") private var backend = RootView.defaultBackend
    @State private var settings = false
    @State private var serverToken = ""
    @State private var demoConfirmation = false
    @State private var calibrating = false
    /// Calibration and scan timings. Hidden from testers; tapping the version seven times shows them.
    @AppStorage("developerTools") private var developerTools = false
    @State private var choosingBest = false
    @State private var clearConfirmation = false
    @State private var keepingAll = false
    @State private var swiping = false
    @State private var homeList = HomeList.review
    @AppStorage("onboarded") private var onboarded = false
    @State private var onboardingClosed = false
    /// Shown once. UI tests start on Home unless they ask for the onboarding.
    private var showsOnboarding: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if onboardingClosed { return false }
        if arguments.contains("--onboarding") { return true }
        return !onboarded && !arguments.contains("--demo") && !arguments.contains("--ui-test-seed")
    }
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
        .sheet(item: $store.lastDeletion) { DeletionSummaryView(summary: $0) }
        .fullScreenCover(
            isPresented: Binding(
                get: { showsOnboarding },
                set: {
                    if !$0 {
                        onboardingClosed = true
                        onboarded = true
                    }
                })
        ) {
            // The demo replaces the groups, so it is offered only before the first scan.
            OnboardingView(offersDemo: !store.hasRealProgress) { choice in
                onboardingClosed = true
                onboarded = true
                switch choice {
                case .scan: store.scan(automatic: false, backend: backend, level: level)
                case .demo: store.demo()
                case .later: break
                }
            }
        }
        .sheet(isPresented: $settings) {
            settingsView.onAppear { if Features.ai { serverToken = ServerCredential.read() } }
        }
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
                    Text("pixora✦").scaledFont(31, weight: .semibold, design: .rounded, relativeTo: .title)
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
                    ).foregroundStyle(Color.muted)
                    Button {
                        store.scan(automatic: Features.ai && automatic, backend: backend, level: level)
                    } label: {
                        if store.unscanned > 0 {
                            Label("Continue scan · \(store.unscanned.formatted()) left", systemImage: "play.fill")
                        } else {
                            Label(
                                store.groups.isEmpty ? "Choose Photos" : "Scan Photos again",
                                systemImage: "photo.badge.plus")
                        }
                    }.buttonStyle(PrimaryButton()).disabled(store.scanning).accessibilityIdentifier("scan-photos")
                    if store.unscanned > 0 && !store.scanning {
                        Text(
                            "Pixora has not read these photos yet; the ones already read are sorted below. Photos only in iCloud download as they are read, so continue on Wi-Fi, ideally with the iPhone charging."
                        )
                        .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("scan-paused")
                    }
                    if Features.ai {
                        Toggle("Automatically analyze with AI", isOn: $automatic).font(.subheadline)
                        Text(
                            automatic
                                ? "Resized photos in similar groups are sent to OpenAI through your AI server. API usage may incur charges. Originals stay on your iPhone."
                                : "Local grouping only. You can run AI analysis later."
                        ).font(.caption).foregroundStyle(Color.muted)
                    } else {
                        Text("Everything happens on this iPhone. Your photos are never uploaded.")
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                    if store.limited {
                        Button("Manage selected photos") {
                            // Present from the screen on top: from a covered controller iOS may show the
                            // picker but never report the new selection.
                            let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                                .flatMap(\.windows).first { $0.isKeyWindow }
                            var controller = window?.rootViewController
                            while let presented = controller?.presentedViewController { controller = presented }
                            guard let controller else { return }
                            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller) { added in
                                Task { @MainActor in
                                    if added.isEmpty {
                                        store.message =
                                            "No photos were added. Select photos in the list, then tap Done."
                                    } else {
                                        // Scan straight away, and say what came of the new photos.
                                        store.scan(
                                            automatic: Features.ai && automatic, backend: backend, level: level,
                                            added: added.count)
                                    }
                                }
                            }
                        }.font(.subheadline).accessibilityIdentifier("manage-selection")
                        // iOS asks only once, so full access is granted in Settings.
                        Button("Allow access to all photos") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }.font(.subheadline).accessibilityIdentifier("full-access")
                        Text(
                            "Pixora sees only the photos you chose. In Settings, choose Photos › Full Access to sort your whole library."
                        ).font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(20).background(Color.soft, in: RoundedRectangle(cornerRadius: 22))
                if let summary = store.lastScan, !store.scanning {
                    Text(developerTools ? summary.text : summary.shortText).font(.caption).foregroundStyle(Color.muted)
                        .accessibilityIdentifier("last-scan")
                }
                if let bytes = store.libraryBytes, !store.scanning {
                    VStack(alignment: .leading, spacing: 2) {
                        let videos = store.scanned.filter(\.isVideo).count
                        let photos = store.scanned.count - videos
                        Text(
                            videos > 0
                                ? "Your \(photos) photos and \(videos) videos take \(PhotoSizes.text(bytes))"
                                : "Your \(photos) photos take \(PhotoSizes.text(bytes))"
                        ).font(.subheadline.weight(.medium))
                        Text("Original size. With Optimize iPhone Storage on, part of it is in iCloud.")
                            .font(.caption).foregroundStyle(Color.muted)
                    }.accessibilityElement(children: .combine).accessibilityIdentifier("library-size")
                }
                if let activity = store.activity {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            ProgressView()
                            Text(activity).font(.caption)
                            Spacer()
                            Button("Pause") {
                                if store.scanning { store.pauseScan() } else { store.pause() }
                            }.disabled(store.pausing).accessibilityIdentifier("pause-scan")
                                .accessibilityHint(
                                    store.scanning
                                        ? "Sorts the photos read so far now. Continue reads the rest later." : "")
                        }
                        if store.scanning && activity.hasPrefix("Downloading from iCloud") {
                            Text(
                                "Photos on this iPhone are already read. Downloading the rest from iCloud can take long and warm the iPhone; tap Pause to sort what is read now and continue later."
                            )
                            .font(.caption2).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                        } else if store.scanning {
                            Text(
                                "A large library takes a while, best with the iPhone charging. Keep Pixora open; if it closes, the next scan continues where this one stopped."
                            )
                            .font(.caption2).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding().background(Color.soft, in: RoundedRectangle(cornerRadius: 16))
                }
                if !store.scanning {
                    if !store.queuedGroups.isEmpty { QueuedCard() }
                    CleanupSection()
                    if !store.groups.isEmpty {
                        Picker("Groups", selection: $homeList) {
                            Text("To review \(store.pendingGroups.count)").tag(HomeList.review)
                            Text("Decided \(store.queuedGroups.count)").tag(HomeList.decided)
                            Text("Done \(store.doneGroups.count)").tag(HomeList.done)
                        }.pickerStyle(.segmented).accessibilityIdentifier("home-list")
                    }
                    if homeList != .review && !store.groups.isEmpty {
                        GroupStatusList(list: homeList)
                    } else if store.groups.isEmpty && !store.scanned.isEmpty {
                        ScannedPhotosView(shots: store.scanned.filter(\.groupable), level: level)
                    } else if store.groups.isEmpty {
                        Text("Keep the best.\nLet the rest go.").scaledFont(40, weight: .medium).fixedSize(
                            horizontal: false, vertical: true
                        ).tracking(-0.5)
                        Text("One moment. A few similar shots.\nKeep your favorites and clear the extras.")
                            .foregroundStyle(Color.muted)
                        Button("Try the demo") { store.demo() }.buttonStyle(PrimaryButton())
                    } else if store.pendingGroups.isEmpty && !store.queuedGroups.isEmpty {
                        Text("Every group is decided. Delete the extras above when you are ready.")
                            .foregroundStyle(Color.muted).accessibilityIdentifier("all-decided")
                    } else if store.pendingGroups.isEmpty {
                        Image(systemName: "sparkles").font(.largeTitle).padding().background(
                            Color.sage, in: RoundedRectangle(cornerRadius: 20))
                        Text("All caught up.").font(.largeTitle).accessibilityIdentifier("all-caught-up")
                        Text("Your favorites stayed. Go make some new memories.").foregroundStyle(Color.muted)
                        if store.groups.first?.isDemo == true {
                            Button("Try the demo again") { store.demo() }.buttonStyle(PrimaryButton())
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Keep the best.\nLet the rest go.").scaledFont(40, weight: .medium).fixedSize(
                                horizontal: false, vertical: true
                            ).tracking(
                                -1.5)
                            Text("\(store.pendingGroups.count) groups ready for review").font(.subheadline)
                                .foregroundStyle(Color.muted)
                            if store.suggestedBytes > 0 {
                                Text("Keeping one photo in each frees about \(PhotoSizes.text(store.suggestedBytes))")
                                    .font(.subheadline.weight(.medium)).accessibilityIdentifier("can-free")
                            }
                            Button {
                                keepingAll = true
                            } label: {
                                Label("Keep all suggestions", systemImage: "checkmark.circle")
                            }
                            .buttonStyle(PrimaryButton()).disabled(store.deleting).padding(.top, 6)
                            .accessibilityIdentifier("keep-all-suggestions")
                            Button {
                                swiping = true
                            } label: {
                                Label("Swipe through groups", systemImage: "rectangle.stack")
                                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Color.soft, in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain).disabled(store.deleting).accessibilityIdentifier("open-swipe")
                            .fullScreenCover(isPresented: $swiping) { SwipeReviewView().environmentObject(store) }
                            .confirmationDialog(
                                "Keep the suggested photo in all \(store.pendingGroups.count) groups?",
                                isPresented: $keepingAll, titleVisibility: .visible
                            ) {
                                Button("Keep all suggestions") { store.queueAllSuggestions() }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                let extras = store.pendingGroups.map {
                                    $0.clearable.filter { [best = $0.bestID] in $0.id != best }.count
                                }.reduce(0, +)
                                Text(
                                    "The other \(extras) photos move to Ready to clear. Nothing is deleted until you tap Delete there, and you can put any group back first."
                                )
                            }
                        }
                        if Features.ai && store.failureCount > 0 {
                            Text(
                                "AI could not compare \(store.failureCount) \(store.failureCount == 1 ? "group" : "groups"). Their picks have not changed."
                            )
                            .font(.caption).foregroundStyle(Color.muted).accessibilityIdentifier("ai-failure-count")
                        }
                        if Features.ai && !store.analyzing
                            && store.pendingGroups.contains(where: { !$0.isDemo && $0.shots.count > 1 && $0.ai == nil })
                        {
                            Button("Find Best shots with AI") { store.analyze(backend: backend) }.buttonStyle(
                                PrimaryButton())
                        }
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(Array(store.pendingGroups.prefix(30))) { group in
                                VStack(alignment: .leading, spacing: 12) {
                                    Button {
                                        store.currentID = group.id
                                    } label: {
                                        VStack(alignment: .leading, spacing: 12) {
                                            PreviewImage(
                                                shot: group.shots.first { $0.id == group.bestID } ?? group.shots[0],
                                                contentMode: .fill
                                            )
                                            .frame(height: 195).clipped().clipShape(RoundedRectangle(cornerRadius: 18))
                                            AdaptiveStack {
                                                Text(group.title).font(.title3.weight(.medium))
                                                    .fixedSize(horizontal: false, vertical: true)
                                                Spacer()
                                                Text(
                                                    group.shots.bytes > 0
                                                        ? "\(group.shots.count) photos · \(PhotoSizes.text(group.shots.bytes))"
                                                        : "\(group.shots.count) photos"
                                                ).font(.caption).foregroundStyle(Color.muted)
                                                if !group.protectedIDs.isEmpty {
                                                    Label(
                                                        "\(group.protectedIDs.count)",
                                                        systemImage: group.shots.contains { $0.favorite == true }
                                                            ? "heart.fill" : "pencil"
                                                    )
                                                    .font(.caption).foregroundStyle(Color.muted)
                                                    .accessibilityLabel("\(group.protectedIDs.count) always kept")
                                                }
                                            }
                                            HStack(spacing: 6) {
                                                ForEach(group.shots.filter { $0.id != group.bestID }.prefix(5)) {
                                                    shot in
                                                    PreviewImage(shot: shot, contentMode: .fill).frame(
                                                        width: 44, height: 54
                                                    )
                                                    .clipped().clipShape(RoundedRectangle(cornerRadius: 8)).opacity(0.6)
                                                }
                                                if group.shots.count > 6 {
                                                    Text("+\(group.shots.count - 6)").font(.caption).foregroundStyle(
                                                        Color.muted)
                                                }
                                            }.accessibilityHidden(true)
                                        }.contentShape(Rectangle())
                                    }.buttonStyle(.plain).accessibilityIdentifier("group-\(group.id)")
                                    HStack(spacing: 10) {
                                        // One tap when any of the photos would do: keep the suggested one and
                                        // clear the rest later, together with the other decided groups.
                                        Button {
                                            store.queue(groupID: group.id, kept: [group.bestID])
                                        } label: {
                                            Label("Keep this one", systemImage: "checkmark")
                                                .font(.subheadline.weight(.semibold)).frame(
                                                    maxWidth: .infinity, minHeight: 50
                                                )
                                                .background(Color.sage, in: RoundedRectangle(cornerRadius: 14))
                                        }.buttonStyle(.plain).accessibilityIdentifier("keep-suggested-\(group.id)")
                                            .accessibilityHint(
                                                "Keeps the large photo and any favorites or edited photos, and clears the others later"
                                            )
                                        Button {
                                            store.currentID = group.id
                                        } label: {
                                            Text("Compare").font(.subheadline.weight(.semibold))
                                                .frame(maxWidth: .infinity, minHeight: 50)
                                                .background(Color.paper, in: RoundedRectangle(cornerRadius: 14))
                                        }.buttonStyle(.plain).accessibilityIdentifier("review-\(group.id)")
                                    }
                                }.padding(16).background(Color.soft, in: RoundedRectangle(cornerRadius: 24))
                            }
                        }
                        if store.pendingGroups.count > 30 {
                            Text("The next groups appear as you finish reviewing.").font(.caption).foregroundStyle(
                                Color.muted)
                        }
                    }
                }
                Label("You’re always in control of what stays.", systemImage: "checkmark.shield").font(.caption)
                    .foregroundStyle(Color.muted).frame(maxWidth: .infinity)
            }.padding(24)
        }
    }
    private var settingsView: some View {
        NavigationStack {
            Form {
                if Features.ai {
                    Section("AI server") {
                        TextField("https://your-ai-server.example", text: $backend).textInputAutocapitalization(.never)
                            .autocorrectionDisabled().keyboardType(.URL)
                        SecureField("Server access token (not an OpenAI key)", text: $serverToken)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Text(
                            "Use a server running Pixora’s /api/ai endpoints. Your OpenAI secret belongs on that server, never in the iPhone app. The simulator can use http://localhost:5173."
                        ).font(.caption)
                    }
                }
                Section("Group photos that are") {
                    Picker("Similarity", selection: $level) {
                        ForEach(SimilarityLevel.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.inline).labelsHidden().accessibilityIdentifier("similarity-level")
                    Text(level.detail).font(.caption)
                }
                .onChange(of: level) { _, value in store.regroup(level: value) }
                if developerTools {
                    Section("Calibration") {
                        Button("Label photo pairs") { calibrating = true }.disabled(store.scanned.isEmpty)
                        Button("Choose the better photo") { choosingBest = true }.disabled(store.groups.isEmpty)
                        Text(
                            "Tell Pixora how alike some neighbouring photos are and which one you would keep. Your answers stay on this iPhone and are used to tune the similarity levels."
                        ).font(.caption)
                    }
                }
                Section("Your library") {
                    Text(
                        "Scans cover every image you allow Pixora to access. Photos analysed before are reused, so later scans only read new or edited ones. iCloud photos may need downloading."
                    )
                    Text(
                        "Only resized previews and review choices are cached on your device. Removing extras uses Apple Photos and its system confirmation. Deleted photos can be recovered in Recently Deleted."
                    )
                    Button(role: .destructive) {
                        clearConfirmation = true
                    } label: {
                        Text("Clear scanned photos").foregroundStyle(Color.danger)
                    }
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
                    }.disabled(store.scanning || store.deleting || !store.pending.isEmpty)
                    if !store.pending.isEmpty {
                        Text("A previous deletion needs verification. Scan Photos again before using demo photos.")
                            .font(.caption)
                    }
                }
                Section {
                } footer: {
                    Text(
                        "Pixora \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") beta"
                            + (developerTools ? " · developer tools on" : "")
                    )
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                    .onTapGesture(count: 7) { developerTools.toggle() }
                    .accessibilityIdentifier("app-version")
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
                            if Features.ai { try ServerCredential.save(serverToken) }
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
            ).font(.subheadline).foregroundStyle(Color.muted)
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
