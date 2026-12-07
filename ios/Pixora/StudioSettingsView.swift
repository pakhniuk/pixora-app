import SwiftUI

struct StudioSettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Binding var level: SimilarityLevel
    @Binding var developerTools: Bool
    @Binding var backend: String

    @State private var selectingSimilarity = false
    @State private var clearConfirmation = false
    @State private var demoConfirmation = false
    @State private var feedbackUnavailable = false
    @State private var calibrating = false
    @State private var choosingBest = false
    @State private var serverToken = ""

    init(
        level: Binding<SimilarityLevel>, developerTools: Binding<Bool>, backend: Binding<String>,
        startAtSimilarity: Bool = false
    ) {
        _level = level
        _developerTools = developerTools
        _backend = backend
        _selectingSimilarity = State(initialValue: startAtSimilarity)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header(actionLabel: "Done", action: close)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        heading("Settings", id: "studio-settings-title")
                        library
                        notifications
                        usage
                        preview
                        if developerTools { calibration }
                        if Features.ai { server }
                        version
                    }
                    .padding(.horizontal, 20).padding(.bottom, 22)
                }
            }
            .background(Color.paper.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $selectingSimilarity) { similarityPage }
        }
        .background(Color.paper.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .tint(.ink)
        .preferredColorScheme(.light)
        .onChange(of: level) { _, value in store.regroup(level: value) }
        .onAppear { if Features.ai { serverToken = ServerCredential.read() } }
        .fullScreenCover(isPresented: $calibrating) {
            CalibrationView(directory: store.dataDirectory).environmentObject(store)
        }
        .fullScreenCover(isPresented: $choosingBest) {
            BestShotView(directory: store.dataDirectory).environmentObject(store)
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
            Button("Replace", role: .destructive) { startDemo() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your groups, picks and review progress in Pixora will be replaced. Your photos are not changed.")
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Library")
            StudioSettingsRow("Similarity", detail: level.title, symbol: "slider.horizontal.3") {
                selectingSimilarity = true
            }
            .accessibilityIdentifier("similarity-level")
            Divider()
            StudioSettingsRow("Open iPhone Settings", detail: "Photos access", symbol: "gearshape") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Divider()
            StudioSettingsRow("Clear scanned photos", symbol: "arrow.counterclockwise", isDestructive: true) {
                clearConfirmation = true
            }
            .disabled(
                store.scanning || store.deleting || !store.pending.isEmpty
                    || (store.scanned.isEmpty && store.groups.isEmpty)
            )
            .accessibilityIdentifier("clear-scan")
            Divider()
            DisclosureGroup("Storage and privacy") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "Scans cover every image you allow Pixora to access. Later scans reuse prior analysis and read new or edited photos. iCloud photos may need downloading."
                    )
                    Text(
                        "Pixora caches resized previews and review choices on this iPhone. Apple Photos asks you to confirm deletion. Deleted photos can be recovered in Recently Deleted."
                    )
                }
                .font(.subheadline)
                .foregroundStyle(Color.muted)
                .padding(.bottom, 8)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
            .accessibilityIdentifier("studio-storage-and-privacy")
        }
    }

    private var notifications: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Notifications")
            NewPhotoAlertsSetting()
        }
    }

    /// Every tester can send feedback; usage numbers only when the build can send them.
    private var usage: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Beta")
            StudioSettingsRow(
                "Send feedback", detail: "Take a screenshot, then tap Share Beta Feedback", symbol: "bubble.left"
            ) {
                // TestFlight keeps the feedback with the build and the tester's device, with nothing
                // for Pixora to store. Outside TestFlight there is nowhere to send it yet.
                if let url = URL(string: "itms-beta://") {
                    openURL(url) { opened in
                        if !opened { feedbackUnavailable = true }
                    }
                }
            }
            .accessibilityIdentifier("send-feedback")
            .alert("Feedback goes through TestFlight", isPresented: $feedbackUnavailable) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Install Pixora from TestFlight to send feedback with a screenshot.")
            }
            if UsageStats.available || ProcessInfo.processInfo.arguments.contains("--ui-test-usage-offer") {
                UsageSharingSetting()
            }
            if let url = PrivacyPolicy.url {
                Divider()
                StudioSettingsRow(
                    "Privacy Policy", detail: "What Pixora does with your photos and data", symbol: "hand.raised"
                ) { openURL(url) }
                .accessibilityIdentifier("privacy-policy")
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Demo")
            if store.showingDemo {
                // The way out of the demo, as on Home: scanning the person's own photos replaces it.
                StudioSettingsRow("Leave demo", detail: "Use my photos instead", symbol: "photo.badge.plus") {
                    store.scan(automatic: false, backend: backend, level: level)
                    dismiss()
                }
                .disabled(store.scanning || store.deleting)
                .accessibilityIdentifier("studio-settings-leave-demo")
            } else {
                StudioSettingsRow("Use demo photos", detail: "Try a sample library", symbol: "photo.on.rectangle") {
                    if store.hasRealProgress {
                        demoConfirmation = true
                    } else {
                        startDemo()
                    }
                }
                .disabled(store.scanning || store.deleting || !store.pending.isEmpty)
                .accessibilityIdentifier("studio-settings-demo")
            }
            if !store.pending.isEmpty {
                Text("A previous deletion needs verification. Scan Photos again before using demo photos.")
                    .font(.caption).foregroundStyle(Color.muted)
            }
        }
    }

    private var calibration: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Calibration")
            StudioSettingsRow("Label photo pairs", symbol: "square.on.square") { calibrating = true }
                .disabled(store.scanned.isEmpty)
            Divider()
            StudioSettingsRow("Choose the better photo", symbol: "checkmark.circle") { choosingBest = true }
                .disabled(store.groups.isEmpty)
            Divider()
            // Runs the background check now, so it can be tried on a device without waiting for iOS.
            StudioSettingsRow("Check for new photos now", symbol: "bell") {
                Task {
                    let found = await NewPhotoCheck.run(store: store, force: true)
                    store.message =
                        found.map { "The check found \($0) new similar photos." }
                        ?? "The check could not run. Scan first and finish any deletion."
                }
            }
            .disabled(!store.canCheckNewPhotos)
            Text("Your calibration answers stay on this iPhone.")
                .font(.caption).foregroundStyle(Color.muted)
        }
    }

    private var server: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("AI server")
            TextField("https://your-ai-server.example", text: $backend)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            SecureField("Server access token (not an OpenAI key)", text: $serverToken)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Text("Use a server running Pixora’s /api/ai endpoints. Your OpenAI secret belongs on that server.")
                .font(.caption).foregroundStyle(Color.muted)
        }
    }

    private var version: some View {
        let number = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return Text("Pixora \(number) beta" + (developerTools ? " · developer tools on" : ""))
            .font(.caption).foregroundStyle(Color.muted)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture(count: 7) { developerTools.toggle() }
            .accessibilityIdentifier("app-version")
    }

    private var similarityPage: some View {
        VStack(spacing: 0) {
            header("Settings", actionLabel: "Back") { selectingSimilarity = false }
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    heading("Similarity", id: "studio-similarity-title")
                    Text("Choose how closely photos should match to appear in the same group.")
                        .font(.subheadline).foregroundStyle(Color.muted)
                    VStack(spacing: 0) {
                        ForEach(SimilarityLevel.allCases) { option in
                            Divider()
                            Button {
                                level = option
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Text(option.title).font(.body.weight(.semibold))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    if option == level {
                                        Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                                    }
                                }
                                .padding(.vertical, 8).tapTarget()
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(option == level ? .isSelected : [])
                            .accessibilityIdentifier("studio-similarity-\(option.rawValue)")
                        }
                        Divider()
                    }
                    Text(level.detail).font(.subheadline).foregroundStyle(Color.muted)
                }
                .padding(.horizontal, 20).padding(.bottom, 22)
            }
        }
        .background(Color.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func header(_ title: String? = nil, actionLabel: String, action: @escaping () -> Void) -> some View {
        HStack {
            if let title {
                Text(title).font(.subheadline.weight(.semibold))
            } else {
                StudioWordmark()
            }
            Spacer(minLength: 8)
            Button(action: action) {
                Text(actionLabel)
            }
            .buttonStyle(StudioPillButton()).accessibilityIdentifier("studio-settings-\(actionLabel.lowercased())")
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
    }

    private func heading(_ title: String, id: String) -> some View {
        StudioHeading(title, size: 44).accessibilityIdentifier(id)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
    }

    private func close() {
        do {
            if Features.ai { try ServerCredential.save(serverToken) }
            dismiss()
        } catch {
            store.message = error.localizedDescription
        }
    }

    private func startDemo() {
        store.demo()
        dismiss()
    }
}

private struct StudioSettingsRow: View {
    let title: String
    var detail: String?
    let symbol: String
    var isDestructive: Bool
    let action: () -> Void

    init(
        _ title: String, detail: String? = nil, symbol: String, isDestructive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.isDestructive = isDestructive
        self.action = action
    }

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol)
                    .font(.subheadline)
                    .frame(width: 38, height: 38)
                    .background(Color.studioChip, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    if let detail {
                        Text(detail).font(.caption).foregroundStyle(Color.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !isDestructive {
                    Image(systemName: "chevron.right").studioChevron()
                }
            }
            .foregroundStyle(isDestructive ? Color.danger : .ink)
            .padding(.vertical, 7).tapTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(detail ?? "")
    }
}

/// The published privacy policy, from the `PRIVACY_POLICY_URL` build setting. App Review and
/// TestFlight need it in the app too, not only in App Store Connect. Nil hides the row.
enum PrivacyPolicy {
    static var url: URL? {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-privacy-policy") {
                return URL(string: "https://example.com/privacy")
            }
        #endif
        return parse(Bundle.main.object(forInfoDictionaryKey: "PixoraPrivacyPolicyURL") as? String)
    }

    /// Only a full https address counts, so an unset or mistyped setting shows nothing.
    static func parse(_ value: String?) -> URL? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty,
            let url = URL(string: value), url.scheme == "https", url.host?.isEmpty == false
        else { return nil }
        return url
    }
}
