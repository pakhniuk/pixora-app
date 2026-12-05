import SwiftUI

/// Offered on Home once the person has deleted their first extras, when they have seen what
/// Pixora does. Never at launch, so the iOS permission request comes with a reason.
struct NewPhotoAlertsCard: View {
    @EnvironmentObject private var store: LibraryStore
    let close: () -> Void
    @State private var blocked = false

    var body: some View {
        StudioOfferCard(
            symbol: "bell", title: "New similar photos",
            text: "Get a note when new photos have similar ones to sort. Checked on this iPhone while it charges.",
            accept: "Turn on", acceptID: "alerts-turn-on", background: .sky, ink: .skyInk,
            note: blocked ? "Notifications are off. Turn them on in iPhone Settings › Notifications." : nil,
            onAccept: {
                Task { if await NewPhotoCheck.turnOn(store: store) { close() } else { blocked = true } }
            },
            onDecline: {
                UserDefaults.standard.set(true, forKey: NewPhotoCheck.answeredKey)
                close()
            }, declineID: "alerts-not-now"
        )
        .accessibilityIdentifier("new-photo-alerts")
    }
}

struct NewPhotoAlertsSetting: View {
    @EnvironmentObject private var store: LibraryStore
    @AppStorage(NewPhotoCheck.enabledKey) private var enabled = false
    @State private var blocked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(
                isOn: Binding(
                    get: { enabled },
                    set: { on in
                        if on {
                            Task { blocked = !(await NewPhotoCheck.turnOn(store: store)) }
                        } else {
                            NewPhotoCheck.turnOff(store: store)
                        }
                    })
            ) {
                Text("New similar photos").font(.body.weight(.semibold))
            }
            .tint(.ink)
            .frame(minHeight: 44)
            .accessibilityIdentifier("alerts-toggle")
            Text(
                blocked
                    ? "Notifications for Pixora are off. Turn them on in iPhone Settings › Notifications."
                    : "Checks new photos while your iPhone charges, at most one note a day. Nothing is deleted."
            )
            .font(.caption).foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
