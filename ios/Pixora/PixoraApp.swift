import Photos
import PhotosUI
import SwiftUI

@main struct PixoraApp: App {
    @StateObject private var store: LibraryStore
    @Environment(\.scenePhase) private var phase
    init() {
        let store = LibraryStore()
        _store = StateObject(wrappedValue: store)
        // iOS needs the background check registered before launch ends, with the same store the
        // screens use, so a check that runs while Pixora is open updates Home too.
        NewPhotoCheck.register(store: store)
        UsageStats.start()
    }
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).tint(.ink).labelStyle(StudioLabelStyle())
                .onChange(of: phase) { _, value in
                    if value == .active {
                        store.refreshAccess()
                        NewPhotoCheck.opened()
                        UsageStats.flush()
                    } else {
                        store.pause()
                        // Queued before the SDK saves its queue on entering the background.
                        UsageStats.flush()
                        if value == .background { NewPhotoCheck.schedule(store: store) }
                    }
                }
                .task { store.recover() }
        }
    }
}
struct RootView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var deck = FlightDeck()
    /// While the Ready to clear line is on screen, the tray in the header drops its number.
    @Environment(\.openURL) private var openURL
    @State private var showingQueue = false
    @State private var showingCleanup = false
    /// Choices made in the list and in Compare, per group, until the group is saved.
    @State private var drafts: [String: CompareDraft] = [:]
    // Off until the person agrees: photos must not reach a third-party AI without consent
    // (App Store guideline 5.1.2(i)). A new key, so devices that saved the old default start off too.
    @AppStorage("automaticAIConsented") private var automatic = false
    @AppStorage("similarityLevel") private var level = SimilarityLevel.standard
    @AppStorage("backendURL") private var backend = RootView.defaultBackend
    @State private var settings = false
    @State private var settingsStartsAtSimilarity = false
    /// Calibration and scan timings. Hidden from testers; tapping the version seven times shows them.
    @AppStorage("developerTools") private var developerTools = false
    @State private var keepingAll = false
    @AppStorage(NewPhotoCheck.answeredKey) private var alertsAnswered = false
    @State private var alertsOfferClosed = false
    @AppStorage(UsageStats.answeredKey) private var usageAnswered = false
    @State private var usageOfferClosed = false
    /// Asked once, on Home, when the build can send usage numbers at all.
    private var showsUsageOffer: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if usageOfferClosed { return false }
        if arguments.contains("--ui-test-usage-offer") { return true }
        if arguments.contains("--demo") || arguments.contains("--ui-test-seed")
            || arguments.contains("--ui-test-scanning")
        {
            return false
        }
        return !usageAnswered && UsageStats.available
    }
    /// After the first Delete, once. UI tests ask for it, since it depends on earlier deletions.
    private var showsAlertsOffer: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if alertsOfferClosed { return false }
        if arguments.contains("--ui-test-alerts-offer") { return true }
        if arguments.contains("--demo") || arguments.contains("--ui-test-seed")
            || arguments.contains("--ui-test-scanning")
        {
            return false
        }
        return !alertsAnswered && store.cleared.photos > 0 && !NewPhotoCheck.enabled
    }
    @State private var homeList = HomeList.review
    @AppStorage("onboarded") private var onboarded = false
    @State private var onboardingClosed = false
    /// Shown once. UI tests start on Home unless they ask for the onboarding.
    private var showsOnboarding: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if onboardingClosed { return false }
        if arguments.contains("--onboarding") { return true }
        return !onboarded && !arguments.contains("--demo") && !arguments.contains("--ui-test-seed")
            && !arguments.contains("--ui-test-scanning")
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
            if let group = store.current {
                GroupCompareView(group: group, draft: draft(for: group)) { showingQueue = true }
                    .id(group.id)
            } else {
                home
            }
            FlightLayer()
        }
        .environmentObject(deck)
        .foregroundStyle(Color.ink)
        .preferredColorScheme(store.current == nil ? .light : .dark)
        // A light tap when photos move to Ready to clear, from a card, Compare or Clean up.
        .sensoryFeedback(.success, trigger: store.queuedGroups.reduce(0) { $0 + $1.extras.count }) { old, new in
            new > old
        }
        .sheet(isPresented: $showingCleanup) {
            StudioCleanupLibrary().preferredColorScheme(.light)
        }
        .sheet(isPresented: $showingQueue) {
            QueuedListView().tint(.ink).preferredColorScheme(.light)
        }
        .sheet(
            item: Binding(
                get: { showingQueue ? nil : store.lastDeletion },
                set: { store.lastDeletion = $0 }
            )
        ) { DeletionSummaryView(summary: $0).preferredColorScheme(.light) }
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
            StudioSettingsView(
                level: $level, developerTools: $developerTools, backend: $backend,
                startAtSimilarity: settingsStartsAtSimilarity
            )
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
    @ViewBuilder private var home: some View {
        let scroll = ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if store.scanning {
                    StudioScanCard(
                        activity: store.activity ?? "Preparing your library",
                        progress: store.scanProgress,
                        isPausing: store.pausing,
                        pause: store.pauseScan
                    )
                } else {
                    // Scanning and Clean up stay at the top, so nobody has to scroll past every group.
                    if store.photosAccessDenied { scanControls } else { listActions }
                }
                homeResults
                // Limited access needs its own options; the scan button is already at the top.
                if store.limited && !store.photosAccessDenied && !store.scanning { scanControls }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 40)
        }
        VStack(spacing: 0) {
            studioHomeHeader
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(Color.paper.ignoresSafeArea(edges: .top))
            if #available(iOS 26.0, *) {
                scroll.scrollEdgeEffectHidden()
            } else {
                scroll
            }
        }
    }

    /// Compare starts from what was set aside in the list; a new draft starts with the suggestion.
    private func draft(for group: PhotoGroup) -> Binding<CompareDraft> {
        Binding(
            get: { drafts[group.id] ?? CompareDraft.start(group, setAside: []) },
            set: { drafts[group.id] = $0 }
        )
    }

    private var studioHomeHeader: some View {
        HStack(spacing: 8) {
            StudioWordmark(identifier: "home-title")
            Spacer()
            StudioQueueButton(
                count: store.queuedGroups.reduce(0) { $0 + $1.extras.count },
                identifier: "studio-open-queue"
            ) {
                showingQueue = true
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                deck.tray = $0
            }
            Button {
                settingsStartsAtSimilarity = false
                settings = true
            } label: {
                Image(systemName: "gearshape").tapTarget(width: 44).background(Color.studioChip, in: Circle())
            }.accessibilityLabel("Settings")
        }.buttonStyle(.plain)
    }

    /// Home's top row: scan (or continue a paused scan) and Clean up.
    @ViewBuilder private var listActions: some View {
        if store.showingDemo {
            VStack(spacing: 8) {
                demoBanner
                cleanupButton
            }
        } else {
            libraryActions
        }
    }

    /// In the demo, Home says so first, and its one main button leads to the person's own photos,
    /// in place of the scan button.
    private var demoBanner: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Demo photos", systemImage: "photo.on.rectangle").font(.headline)
                    .accessibilityIdentifier("demo-banner")
                Text("Try every step here. Nothing touches your photo library.")
                    .font(.subheadline).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                store.scan(automatic: Features.ai && automatic, backend: backend, level: level)
            } label: {
                Text("Use my photos")
            }
            .buttonStyle(PrimaryButton())
            .disabled(store.scanning || store.deleting)
            .accessibilityIdentifier("demo-use-my-photos")
            .accessibilityHint("Asks for access to your photos and replaces the demo with your own groups.")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 18))
    }

    private var libraryActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack(spacing: 8) {
                // One main button per screen: scanning leads only before there is anything to review.
                if store.groups.isEmpty && store.scanned.isEmpty {
                    scanButton.buttonStyle(PrimaryButton())
                } else if store.unscanned > 0 {
                    // A paused scan is the next step, so it stands out beside Clean up at the same height.
                    scanButton.buttonStyle(StudioPillButton(prominent: true))
                } else {
                    scanButton.buttonStyle(StudioPillButton())
                }
                cleanupButton
            }
            if store.unscanned > 0 {
                Text(
                    "\(store.unscanned.formatted()) \(store.unscanned == 1 ? "photo" : "photos") left. Best on Wi-Fi, while charging."
                )
                // Larger and darker than a caption: how much is left decides whether to continue now.
                .font(.footnote.weight(.medium)).foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("scan-paused")
            }
        }
    }

    private var cleanupButton: some View {
        Button {
            showingCleanup = true
        } label: {
            Label("Clean up", systemImage: "square.3.layers.3d").oneLine().frame(maxWidth: .infinity)
        }
        .buttonStyle(StudioPillButton())
        .accessibilityIdentifier("studio-open-cleanup")
    }

    private var scanButton: some View {
        Button {
            store.scan(automatic: Features.ai && automatic, backend: backend, level: level)
        } label: {
            Group {
                if store.unscanned > 0 {
                    Label("Continue scan", systemImage: "play")
                } else {
                    // After the first scan this only reads photos that are new or edited since.
                    if store.groups.isEmpty {
                        Label("Choose Photos", systemImage: "photo.badge.plus")
                    } else {
                        // The shorter name only when large text leaves no room for the full one.
                        ViewThatFits(in: .horizontal) {
                            Label("Check new photos", systemImage: "arrow.clockwise").lineLimit(1)
                            Label("New photos", systemImage: "arrow.clockwise")
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Check new photos")
                    }
                }
            }
            .oneLine().frame(maxWidth: .infinity)
        }
        .disabled(store.scanning || store.deleting)
        .accessibilityIdentifier("scan-photos")
    }

    private var scanControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.photosAccessDenied {
                StudioState(
                    symbol: "photo.badge.exclamationmark",
                    title: "Photos access is off",
                    detail:
                        "Allow access in iPhone Settings to scan your library. You can share selected photos or grant full access.",
                    titleID: "studio-photos-access-off"
                )
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(PrimaryButton())
                .accessibilityIdentifier("studio-open-photos-settings")
            } else {
                scanOptions
            }
        }
        .padding(16).background(Color.soft, in: RoundedRectangle(cornerRadius: 18))
    }

    private var scanOptions: some View {
        Group {
            Label("Your photos, your space", systemImage: "photo.on.rectangle").font(.headline)
            Text("Sort all the photos you let Pixora see. Limited Photos access is supported.").font(
                .subheadline
            ).foregroundStyle(Color.muted)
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
        }
    }

    private var homeResults: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let summary = store.lastScan, !store.scanning, developerTools {
                Text(summary.text).font(.caption).foregroundStyle(Color.muted).accessibilityIdentifier("last-scan")
            }
            if let activity = store.activity, !store.scanning {
                AdaptiveStack(spacing: 8) {
                    ProgressView().accessibilityHidden(true)
                    Text(activity).font(.subheadline)
                    Spacer(minLength: 0)
                    Button {
                        store.pause()
                    } label: {
                        Text("Pause").tapTarget(width: 44)
                    }.disabled(store.pausing).accessibilityIdentifier("pause-scan")
                }
                .padding(12).background(Color.soft, in: RoundedRectangle(cornerRadius: 16))
            }
            if !store.scanning {
                if !store.queuedGroups.isEmpty {
                    QueuedRow { showingQueue = true }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if showsUsageOffer { UsageSharingCard { usageOfferClosed = true } }
                if showsAlertsOffer { NewPhotoAlertsCard { alertsOfferClosed = true } }
                if !store.groups.isEmpty {
                    // Decided groups live in Ready to clear, so Home lists only what to review and what is done.
                    StudioTabs(
                        tabs: [
                            (HomeList.review, "To review", store.pendingGroups.count, "home-list-review"),
                            (HomeList.done, "Done", store.doneGroups.count, "home-list-done"),
                        ], selection: $homeList)
                }
                if homeList != .review && !store.groups.isEmpty {
                    GroupStatusList()
                } else if store.groups.isEmpty && !store.scanned.isEmpty {
                    ScannedPhotosView(shots: store.scanned.filter(\.groupable), level: level) {
                        settingsStartsAtSimilarity = true
                        settings = true
                    }
                } else if store.groups.isEmpty {
                    Button("Try the demo") { store.demo() }.buttonStyle(StudioPillButton())
                } else if store.pendingGroups.isEmpty && !store.queuedGroups.isEmpty {
                    Text("Every group is decided. Delete the photos in Ready to clear when you are ready.")
                        .foregroundStyle(Color.muted).accessibilityIdentifier("all-decided")
                } else if store.pendingGroups.isEmpty {
                    StudioState(
                        symbol: "checkmark", title: "All caught up",
                        detail: "Your favorites stayed. Go make some new memories.", titleID: "all-caught-up")
                    if store.groups.first?.isDemo == true {
                        Button("Try the demo again") { store.demo() }.buttonStyle(StudioPillButton())
                    }
                } else {
                    groupsHeader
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
                    // A plain stack: at most 30 cards, and every card stays measurable when larger
                    // text pushes it below the screen edge.
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Array(store.pendingGroups.prefix(30))) { group in
                            StudioPendingGroupCard(group: group, draft: draft(for: group)) {
                                store.currentID = group.id
                            }
                            // A decided card folds up while its photos fly to the tray.
                            .transition(
                                .asymmetric(
                                    insertion: .opacity,
                                    removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .top))))
                        }
                    }
                    if store.pendingGroups.count > 30 {
                        Text("The next groups appear as you finish reviewing.").font(.caption).foregroundStyle(
                            Color.muted)
                    }
                    if store.pendingGroups.count > 1 { keepAllButton }
                }
            }
        }
        // The Ready to clear line arrives with a spring when the first photos reach it.
        .animation(reduceMotion ? nil : .studioSpring, value: store.queuedGroups.isEmpty)
    }

    /// What the groups free, and, until the first decision, how to move through them. The count
    /// is already on the To review tab, so it is not repeated here.
    @ViewBuilder private var groupsHeader: some View {
        let total = store.groups.count
        let decided = total - store.pendingGroups.count
        let firstTime = store.queuedGroups.isEmpty && store.doneGroups.isEmpty && store.cleared.photos == 0
        VStack(alignment: .leading, spacing: 6) {
            if decided > 0 {
                // How far the review has come, so finishing the list feels within reach.
                StudioProgress(fraction: Double(decided) / Double(max(total, 1)))
                Text(
                    "\(decided) of \(total) groups"
                        + (store.suggestedBytes > 0
                            ? " · frees about \(PhotoSizes.text(store.suggestedBytes)) more" : "")
                )
                .font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                .contentTransition(.numericText(value: Double(decided)))
                .accessibilityIdentifier("home-progress")
            } else if store.suggestedBytes > 0 {
                Text("Frees about \(PhotoSizes.text(store.suggestedBytes))")
                    .font(.subheadline.weight(.medium)).accessibilityIdentifier("can-free")
            }
            if firstTime {
                Text("Tap a group's photos to compare them up close, or keep the suggestion in one tap.")
                    .font(.subheadline).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("list-review-hint")
            }
        }
    }

    /// Keeps every suggestion at once. It sits after the groups, so it does not look like the
    /// next step for a single group.
    private var keepAllButton: some View {
        Button {
            keepingAll = true
        } label: {
            Label("Keep all suggestions", systemImage: "checkmark.circle").frame(maxWidth: .infinity)
        }
        .buttonStyle(StudioPillButton()).disabled(store.deleting)
        .accessibilityIdentifier("keep-all-suggestions")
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

}

/// Shown when a scan found no similar photos, so it is clear which photos were checked.
struct ScannedPhotosView: View {
    let shots: [Shot]
    let level: SimilarityLevel
    let openSimilarity: () -> Void
    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioHeading("No similar photos yet", size: 30)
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
            Button("Adjust similarity", action: openSimilarity)
                .buttonStyle(StudioPillButton())
                .accessibilityIdentifier("studio-adjust-similarity")
        }
    }
}
