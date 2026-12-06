#if os(macOS)
import AppKit
import SwiftUI

@MainActor
enum PlanoraSiriGlassMetrics {
    static let floatingCornerRadius: CGFloat = 28
    static let workspaceCornerRadius: CGFloat = 0

    /// Glossy obsidian black top opening smoothly into a thick lower Liquid Glass lens.
    static let veilStops: [Gradient.Stop] = [
        .init(color: .black.opacity(0.975), location: 0.00),
        .init(color: .black.opacity(0.992), location: 0.08),
        .init(color: .black.opacity(0.992), location: 0.36),
        .init(color: .black.opacity(0.96), location: 0.44),
        .init(color: .black.opacity(0.84), location: 0.52),
        .init(color: .black.opacity(0.62), location: 0.60),
        .init(color: .black.opacity(0.35), location: 0.68),
        .init(color: .black.opacity(0.13), location: 0.75),
        .init(color: .black.opacity(0.02), location: 0.80),
        .init(color: .clear, location: 0.85),
        .init(color: .clear, location: 1.00)
    ]

    static func makeGlassView(cornerRadius: CGFloat) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.style = .clear
        glass.cornerRadius = cornerRadius
        glass.tintColor = nil
        glass.appearance = NSAppearance(named: .darkAqua)
        return glass
    }
}

struct PlanoraSiriObsidianVeil: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency {
                Color.black
            } else {
                GeometryReader { proxy in
                    let size = proxy.size
                    let lowerHeight = max(size.height * 0.34, 96)
                    let bloomRadius = max(size.width * 0.68, 180)
                    let cornerRadius = max(min(size.width * 0.28, 110), 56)

                    ZStack(alignment: .bottom) {
                        LinearGradient(
                            stops: PlanoraSiriGlassMetrics.veilStops,
                            startPoint: .top,
                            endPoint: .bottom
                        )

                        // Heavier lower glass atmospheric body without any top glare.
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.00),
                                .init(color: .clear, location: 0.58),
                                .init(color: .white.opacity(0.045), location: 0.76),
                                .init(color: .white.opacity(0.11), location: 0.93),
                                .init(color: .white.opacity(0.18), location: 1.00)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .blendMode(.plusLighter)

                        // Primary bottom-center optical light bloom (underlit Siri lens effect).
                        RadialGradient(
                            stops: [
                                .init(color: .white.opacity(0.38), location: 0.00),
                                .init(color: .white.opacity(0.18), location: 0.32),
                                .init(color: .white.opacity(0.05), location: 0.62),
                                .init(color: .clear, location: 1.00)
                            ],
                            center: UnitPoint(x: 0.5, y: 1.04),
                            startRadius: 0,
                            endRadius: bloomRadius
                        )
                        .frame(height: lowerHeight)
                        .blur(radius: 12)
                        .blendMode(.plusLighter)

                        // Subtle lower-corner optical light catches + soft bottom refractive ribbon.
                        ZStack(alignment: .bottom) {
                            RadialGradient(
                                stops: [
                                    .init(color: .white.opacity(0.22), location: 0.00),
                                    .init(color: .clear, location: 1.00)
                                ],
                                center: UnitPoint(x: 0.04, y: 1.00),
                                startRadius: 0,
                                endRadius: cornerRadius
                            )
                            .blur(radius: 8)

                            RadialGradient(
                                stops: [
                                    .init(color: .white.opacity(0.22), location: 0.00),
                                    .init(color: .clear, location: 1.00)
                                ],
                                center: UnitPoint(x: 0.96, y: 1.00),
                                startRadius: 0,
                                endRadius: cornerRadius
                            )
                            .blur(radius: 8)

                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.00),
                                    .init(color: .white.opacity(0.42), location: 0.24),
                                    .init(color: .white.opacity(0.68), location: 0.50),
                                    .init(color: .white.opacity(0.42), location: 0.76),
                                    .init(color: .clear, location: 1.00)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(height: 10)
                            .blur(radius: 4.5)
                        }
                        .frame(height: 64)
                        .blendMode(.plusLighter)
                    }
                    .frame(width: size.width, height: size.height)
                }
                .clipped()
            }
        }
        .allowsHitTesting(false)
    }
}

struct PlanoraSiriGlassBackdrop: NSViewRepresentable {
    var cornerRadius: CGFloat = PlanoraSiriGlassMetrics.workspaceCornerRadius

    func makeNSView(context: Context) -> NSGlassEffectView {
        PlanoraSiriGlassMetrics.makeGlassView(cornerRadius: cornerRadius)
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        if nsView.style != .clear { nsView.style = .clear }
        if nsView.cornerRadius != cornerRadius { nsView.cornerRadius = cornerRadius }
        if nsView.tintColor != nil { nsView.tintColor = nil }
        nsView.appearance = NSAppearance(named: .darkAqua)
    }
}

/// Pure glossy obsidian surface for the main-window AI workspace without bottom white wash.
struct PlanoraSiriWorkspaceBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.planoraAppearance) private var appearance

    var body: some View {
        if appearance.rainyGlass.isActiveToday {
            Color.clear.ignoresSafeArea()
        } else if colorScheme == .dark {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.015, green: 0.016, blue: 0.022),
                        Color(red: 0.032, green: 0.036, blue: 0.048),
                        Color(red: 0.055, green: 0.062, blue: 0.082)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Whisper-subtle glossy studio sheen near the top edge, keeping text area deep black.
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.06),
                        Color.white.opacity(0.015),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.28)
                )
                .allowsHitTesting(false)
            }
            .ignoresSafeArea()
        } else {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
        }
    }
}
#endif
