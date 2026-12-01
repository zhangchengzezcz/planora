import SwiftUI

enum EntranceLandingID: Hashable {
    case today, week, focus, upcoming, calendar

    static func forStrip(_ index: Int) -> Self {
        switch index {
        case 0: .today
        case 1: .week
        case 2, 3: .focus
        case 4, 5: .upcoming
        default: .calendar
        }
    }
}

struct EntranceLandingPreference: PreferenceKey {
    static var defaultValue: [EntranceLandingID: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [EntranceLandingID: Anchor<CGRect>], nextValue: () -> [EntranceLandingID: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

extension View {
    func entranceLanding(_ id: EntranceLandingID) -> some View {
        anchorPreference(key: EntranceLandingPreference.self, value: .bounds) { [id: $0] }
    }
}

struct EntranceLogoFormation: View {
    let time: Double
    var canvasSize = CGSize(width: 1200, height: 800)
    var homeIsDark = false

    var body: some View {
        let reveal = EntranceTimeline.smooth(time, 13.8, 14.45)
        let unfold = EntranceTimeline.smooth(time, 14.55, 15.15)
        let width = EntranceTimeline.mix(500, max(1200, canvasSize.width), unfold)
        let height = EntranceTimeline.mix(500, max(800, canvasSize.height), unfold)
        let radius = EntranceTimeline.mix(122, 0, unfold)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [
                    Color(red: 0.04 + reveal * 0.17, green: 0.07 + reveal * 0.24, blue: 0.1 + reveal * 0.38),
                    Color(red: 0.025, green: 0.065 + reveal * 0.38, blue: 0.09 + reveal * 0.38)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
            // A broad reflection crosses the surface, not a stroke travelling around its edge.
            LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .white.opacity(0.02), location: 0.3),
                .init(color: .white.opacity(0.5), location: 0.48),
                .init(color: .cyan.opacity(0.12), location: 0.68), .init(color: .clear, location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            .scaleEffect(x: 0.8, y: 1.8)
            .rotationEffect(.degrees(-25))
            .offset(x: -580 + 1160 * EntranceTimeline.smooth(time, 13.95, 14.52))
            .blur(radius: 14)
            .opacity(1 - unfold)
            LinearGradient(colors: [.clear, .cyan.opacity(0.18 * reveal)], startPoint: .top, endPoint: .bottom)
            Color(white: homeIsDark ? 0.09 : 0.96).opacity(unfold)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.25 * reveal * (1 - unfold)), radius: 32, y: 18)
        .position(x: 600, y: 400)
        .opacity(EntranceTimeline.smooth(time, 10.2, 10.55))
    }
}
