import SwiftUI

/// Photos that fly from a group card into the Ready to clear tray, so it is clear where a
/// decision went. Only a picture moves: the decision itself is made at once, and nothing is
/// deleted. With Reduce Motion nothing flies.
@MainActor final class FlightDeck: ObservableObject {
    struct Flight: Identifiable {
        let id = UUID()
        let shot: Shot
        let from: CGRect
        let delay: Double
    }

    /// The tray in the header, in global coordinates, where every flight lands.
    @Published var tray: CGRect = .zero
    @Published private(set) var flights: [Flight] = []

    static let duration = 0.55
    static let stagger = 0.07

    func launch(_ items: [(shot: Shot, from: CGRect)]) {
        guard tray != .zero else { return }
        let new = items.filter { $0.from != .zero }.enumerated().map { index, item in
            Flight(shot: item.shot, from: item.from, delay: Double(index) * Self.stagger)
        }
        guard !new.isEmpty else { return }
        flights += new
        let ids = Set(new.map(\.id))
        let total = Self.duration + Double(new.count) * Self.stagger + 0.1
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(total))
            self?.flights.removeAll { ids.contains($0.id) }
        }
    }
}

/// Draws the flights above the whole screen. It never takes taps and VoiceOver skips it.
struct FlightLayer: View {
    @EnvironmentObject private var deck: FlightDeck

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            ForEach(deck.flights) { flight in
                FlyingPhoto(flight: flight, origin: origin, target: deck.tray)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FlyingPhoto: View {
    let flight: FlightDeck.Flight
    let origin: CGPoint
    let target: CGRect
    @State private var landed = false

    var body: some View {
        let start = CGPoint(x: flight.from.midX - origin.x, y: flight.from.midY - origin.y)
        let end = CGPoint(x: target.midX - origin.x, y: target.midY - origin.y)
        PreviewImage(shot: flight.shot, contentMode: .fill)
            .frame(width: flight.from.width, height: flight.from.height)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .scaleEffect(landed ? 0.15 : 1)
            .opacity(landed ? 0.3 : 1)
            .position(landed ? end : start)
            .onAppear {
                withAnimation(.easeIn(duration: FlightDeck.duration).delay(flight.delay)) { landed = true }
            }
    }
}

extension Animation {
    /// The spring used for things that arrive on Home: the Ready to clear line, tabs, set-aside marks.
    static let studioSpring = Animation.spring(duration: 0.45, bounce: 0.3)
}
