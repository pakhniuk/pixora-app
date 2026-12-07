import SwiftUI

/// What is shared, in the words the card and Settings both use, so the promise is the same everywhere.
private let usageExplanation =
    "Share a few numbers with the Pixora team: the days you use Pixora, how many scans finish, how many groups you decide, how many photos you delete, and how long the first clean-up took. Never photos, names or places."

/// Asked once on Home in builds that can send usage numbers. Declining changes nothing else.
struct UsageSharingCard: View {
    let close: () -> Void

    var body: some View {
        StudioOfferCard(
            symbol: "chart.bar", title: "Help the beta",
            text: "Share a few usage numbers with the Pixora team. Never photos, names or places.",
            accept: "Share numbers", acceptID: "usage-share", background: .lilac, ink: .lilacInk,
            onAccept: {
                UsageStats.setSharing(true)
                close()
            },
            onDecline: {
                UsageStats.setSharing(false)
                close()
            }, declineID: "usage-not-now"
        )
        .accessibilityIdentifier("usage-offer")
    }
}

struct UsageSharingSetting: View {
    @AppStorage(UsageStats.sharingKey) private var sharing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { sharing }, set: { UsageStats.setSharing($0) })) {
                Text("Share usage numbers").font(.body.weight(.semibold))
            }
            .tint(.ink)
            .frame(minHeight: 44)
            .accessibilityIdentifier("usage-toggle")
            Text(usageExplanation)
                .font(.caption).foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
