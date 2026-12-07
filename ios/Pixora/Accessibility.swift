import SwiftUI

/// A font of a fixed design size that still grows and shrinks with the person's text size.
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

extension View {
    func scaledFont(
        _ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default,
        relativeTo style: Font.TextStyle = .largeTitle
    ) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design, relativeTo: style))
    }

    /// At least 44 points to tap, as Apple recommends, however short the label is.
    func tapTarget(width: CGFloat = 0) -> some View {
        frame(minWidth: width, minHeight: 44).contentShape(Rectangle())
    }
}

/// Side by side normally; one under the other at the largest accessibility text sizes, where a
/// row would squeeze its text.
struct AdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    var spacing: CGFloat? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        if size.isAccessibilitySize {
            VStack(alignment: .leading, spacing: spacing, content: content)
        } else {
            HStack(spacing: spacing, content: content)
        }
    }
}

/// Keeps a short label on one line in side-by-side buttons, shrinking it a little before it
/// would wrap. At accessibility sizes the buttons stack, so the label may wrap there.
private struct OneLine: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View {
        content.lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(size.isAccessibilitySize ? 1 : 0.8)
    }
}

extension View {
    func oneLine() -> some View { modifier(OneLine()) }
}
