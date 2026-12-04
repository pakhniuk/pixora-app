import SwiftUI

/// Three short pages on first launch: what Pixora does, why it is safe, and Photos access.
struct OnboardingView: View {
    enum Finish { case scan, demo, later }

    let offersDemo: Bool
    let finish: (Finish) -> Void
    @State private var page = 0

    private struct Page {
        let symbol: String
        let title: String
        let text: String
        let points: [(String, String)]
    }

    private let pages = [
        Page(
            symbol: "square.stack.3d.up",
            title: "Keep the best.\nLet the rest go.",
            text:
                "Pixora finds photos that are almost the same, such as bursts and the shots you take a second apart, and suggests the one to keep.",
            points: [
                ("hand.tap", "Keep the suggestion in one tap, or compare the photos up close."),
                ("trash", "Delete the extras of many groups at once."),
            ]),
        Page(
            symbol: "lock.shield",
            title: "Nothing leaves\nyour iPhone.",
            text:
                "Pixora looks at your photos on this iPhone. They are never uploaded, and nothing is deleted until you say so.",
            points: [
                ("heart", "Favorites and edited photos are always kept."),
                ("checkmark.circle", "Photos asks you to confirm every deletion."),
                ("arrow.uturn.backward", "Deleted photos stay in Recently Deleted for 30 days."),
            ]),
        Page(
            symbol: "photo.on.rectangle.angled",
            title: "Choose the photos\nto sort.",
            text:
                "Pixora needs access to your photos to find similar ones. You can allow all of them, or only the ones you pick.",
            points: [
                ("bolt", "A few thousand photos take about two minutes."),
                ("pause.circle", "Keep Pixora open while it sorts. If you leave, it continues where it stopped."),
            ]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < pages.count - 1 {
                    Button {
                        withAnimation { page = pages.count - 1 }
                    } label: {
                        Text("Skip").tapTarget(width: 44)
                    }
                    .accessibilityIdentifier("onboarding-skip")
                }
            }.frame(height: 44).padding(.horizontal, 24)
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    pageView(pages[index]).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 8) {
                ForEach(pages.indices, id: \.self) { index in
                    Capsule().fill(index == page ? Color.ink : Color.ink.opacity(0.2))
                        .frame(width: index == page ? 22 : 8, height: 8)
                }
            }
            .animation(.easeInOut, value: page)
            .accessibilityHidden(true)
            .padding(.bottom, 20)
            VStack(spacing: 10) {
                if page < pages.count - 1 {
                    Button("Continue") { withAnimation { page += 1 } }.buttonStyle(PrimaryButton())
                        .accessibilityIdentifier("onboarding-continue")
                } else {
                    Button("Choose Photos") { finish(.scan) }.buttonStyle(PrimaryButton())
                        .accessibilityIdentifier("onboarding-scan")
                    HStack {
                        if offersDemo {
                            Button {
                                finish(.demo)
                            } label: {
                                Text("Try the demo first").tapTarget()
                            }
                        }
                        Spacer()
                        Button {
                            finish(.later)
                        } label: {
                            Text("Not now").tapTarget(width: 44)
                        }
                        .accessibilityIdentifier("onboarding-later")
                    }.font(.subheadline)
                }
            }
            .frame(minHeight: 104, alignment: .top)
            .padding(.horizontal, 24).padding(.bottom, 12)
        }
        .foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea())
    }

    private func pageView(_ page: Page) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: page.symbol).scaledFont(34, weight: .medium).frame(width: 76, height: 76)
                    .background(Color.sage, in: RoundedRectangle(cornerRadius: 22)).accessibilityHidden(true)
                Text(page.title).scaledFont(36, weight: .medium).tracking(-1.2).lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(page.text).font(.body).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(page.points, id: \.1) { symbol, text in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 24)
                                .accessibilityHidden(true)
                            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.soft, in: RoundedRectangle(cornerRadius: 20))
            }
            .padding(.horizontal, 24).padding(.top, 12)
        }
    }
}
