import SwiftUI

struct GlassPanel<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.planoraAppearance) private var appearance
    let padding: CGFloat
    let cornerRadius: CGFloat
    let tint: Color
    let interactive: Bool
    let content: Content

    init(
        padding: CGFloat = 20,
        cornerRadius: CGFloat = PlanoraTheme.cardCornerRadius,
        tint: Color = .planoraGlassTint,
        interactive: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.interactive = interactive
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let rainyActive = appearance.rainyGlass.isActiveToday

        if rainyActive {
            content
                .padding(padding)
                .background(.ultraThinMaterial, in: shape)
                .background(
                    (colorScheme == .dark ? Color.white.opacity(0.045) : Color.white.opacity(0.28)),
                    in: shape
                )
                .overlay(
                    shape.stroke(
                        colorScheme == .dark ? Color.white.opacity(0.18) : Color.white.opacity(0.55),
                        lineWidth: 0.75
                    )
                )
        } else {
#if os(iOS)
            content
                .padding(padding)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
#else
            content
                .padding(padding)
                .background(colorScheme == .dark ? Color.white.opacity(0.065) : Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.stroke(colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.09), lineWidth: 0.75))
#endif
        }
    }
}
