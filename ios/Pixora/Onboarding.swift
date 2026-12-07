import SwiftUI

/// Three short pages on first launch: what Pixora does, why it is safe, and Photos access.
struct OnboardingView: View {
    enum Finish { case scan, demo, later }

    let offersDemo: Bool
    let finish: (Finish) -> Void
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize

    private struct Page {
        let photo: String
        let title: String
        let text: String
        let points: [(String, String)]
    }

    private let pages = [
        Page(
            photo: "studio-cat-1",
            title: "Keep the\nbest shot",
            text:
                "Pixora finds photos that are almost the same, such as bursts and the shots you take a second apart, and suggests the one to keep.",
            points: [
                ("hand.tap", "Keep the suggestion in one tap, or tap the photos to compare them up close."),
                ("tray", "Cleared photos wait in Ready to clear. Delete them all at once."),
            ]),
        Page(
            photo: "studio-cat-2",
            title: "Your photos\nstay here",
            text:
                "Pixora looks at your photos on this iPhone. They are never uploaded, and nothing is deleted until you say so.",
            points: [
                ("heart", "Favorites and edited photos are always kept."),
                ("checkmark.circle", "Photos asks you to confirm every deletion."),
                ("arrow.uturn.backward", "Deleted photos stay in Recently Deleted for 30 days."),
            ]),
        Page(
            photo: "studio-cat-3",
            title: "Choose photos",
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
                StudioWordmark(identifier: "onboarding-wordmark")
                Spacer()
                if page < pages.count - 1 {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut) { page = pages.count - 1 }
                    } label: {
                        Text("Skip").tapTarget(width: 44)
                    }
                    .buttonStyle(StudioPillButton())
                    .accessibilityIdentifier("onboarding-skip")
                }
            }.frame(height: 44).padding(.horizontal, 24)
            // A page taller than its space scrolls above the dots. No fade at its edge: faded
            // text falls below 4.5:1 contrast.
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    pageView(pages[index]).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            bottomBar
        }
        .foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea())
    }

    private var isLast: Bool { page == pages.count - 1 }

    /// The dots ride on top of the buttons. On the last page Continue becomes Choose Photos and
    /// rises, as the demo and Not now links slide in below it; the same button stays on screen, so
    /// nothing jumps.
    private var bottomBar: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                ForEach(pages.indices, id: \.self) { index in
                    Capsule().fill(index == page ? Color.ink : Color.ink.opacity(0.2))
                        .frame(width: index == page ? 22 : 8, height: 8)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                Button {
                    if isLast {
                        finish(.scan)
                    } else {
                        withAnimation(reduceMotion ? nil : .easeInOut) { page += 1 }
                    }
                } label: {
                    Text(isLast ? "Choose Photos" : "Continue").contentTransition(.opacity)
                }
                .buttonStyle(PrimaryButton())
                .accessibilityIdentifier(isLast ? "onboarding-scan" : "onboarding-continue")
                if isLast {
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
                    }
                    .font(.subheadline)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 8)
        .animation(reduceMotion ? nil : .studioSpring, value: page)
    }

    /// The page fits the screen whole where it can: on a shorter screen the photo gets smaller
    /// first, and only text too large for any photo size scrolls.
    private func pageView(_ page: Page) -> some View {
        // The photo gives way to the text: it shrinks on short screens and with larger text, and
        // the page scrolls only when even the smallest photo leaves too little room. Chosen from
        // the height and text size, not by trying layouts, so the audit sees the text grow.
        GeometryReader { proxy in
            ScrollView {
                pageContent(page, photo: Self.photoHeight(available: proxy.size.height, textSize: textSize))
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// Room the text of a page takes at the default size, scaled up for larger text.
    static func photoHeight(available: CGFloat, textSize: DynamicTypeSize) -> CGFloat {
        let scale: CGFloat =
            switch textSize {
            case ...DynamicTypeSize.large: 1
            case .xLarge: 1.1
            case .xxLarge: 1.2
            case .xxxLarge: 1.3
            default: 1.9
            }
        return min(176, max(84, available - 400 * scale))
    }

    private func pageContent(_ page: Page, photo: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(page.title).scaledFont(42, weight: .semibold).lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            StudioCover(height: photo) { StudioSamplePhoto(name: page.photo).saturation(0.3) }
                .accessibilityHidden(true)
            Text(page.text).font(.body).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(page.points, id: \.1) { symbol, text in
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: symbol).font(.body).frame(width: 24)
                            .accessibilityHidden(true)
                        Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.soft, in: RoundedRectangle(cornerRadius: 20))
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 20)
    }
}
