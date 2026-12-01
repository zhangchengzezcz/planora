import SwiftUI

struct EntranceSharedObjects: View {
    let time: Double
    private var t: Double { time }
    private var dark: Double { EntranceTimeline.smooth(t, 1.8, 2.65) * (1 - EntranceTimeline.smooth(t, 7.25, 7.95)) }
    private var heroVisibility: Double {
        EntranceTimeline.visibility(t, 0.95, 3.8) + EntranceTimeline.visibility(t, 4.02, 6.68)
            + EntranceTimeline.visibility(t, 8.05, 8.94)
    }

    static func heroRect(at t: Double) -> CGRect {
        EntranceTimeline.rect(t, [
            (0, CGRect(x: 425, y: 251, width: 350, height: 82)),
            (1.7, CGRect(x: 425, y: 251, width: 350, height: 82)),
            (2.65, CGRect(x: 280, y: 186, width: 810, height: 86)),
            (3.08, CGRect(x: 280, y: 186, width: 810, height: 86)),
            (3.32, CGRect(x: 302, y: 180, width: 770, height: 224)),
            (3.8, CGRect(x: 370, y: 190, width: 660, height: 200)),
            (4.05, CGRect(x: 633, y: 303, width: 112, height: 130)),
            (4.55, CGRect(x: 633, y: 303, width: 112, height: 130)),
            (4.95, CGRect(x: 265, y: 242, width: 490, height: 60)),
            (5.65, CGRect(x: 265, y: 242, width: 490, height: 60)),
            (6.25, CGRect(x: 360, y: 300, width: 670, height: 100)),
            (6.7, CGRect(x: 365, y: 220, width: 540, height: 380)),
            (7.95, CGRect(x: 568, y: 410, width: 64, height: 50)),
            (8.35, CGRect(x: 425, y: 225, width: 350, height: 145)),
            (8.55, CGRect(x: 425, y: 180, width: 350, height: 145)),
            (8.95, CGRect(x: 425, y: -60, width: 350, height: 145))
        ])
    }

    var body: some View {
        let rect = Self.heroRect(at: t)
        ZStack {
            EntranceSurface(darkness: dark, radius: EntranceTimeline.track(t, [(0, 22), (2.65, 12), (3.35, 24), (4.15, 12), (4.95, 8), (6.35, 26), (8.4, 24)]),
                selected: EntranceTimeline.visibility(t, 2.9, 3.3) + EntranceTimeline.visibility(t, 4.92, 5.65))
                .entranceRect(rect)
                .scaleEffect(EntranceTimeline.press(t, 1.34, 1.62) * EntranceTimeline.press(t, 2.88, 3.02)
                    * (1 + 0.025 * sin(.pi * EntranceTimeline.unit(t, 4.15, 4.52))))
                .opacity(min(1, heroVisibility))
            heroLabel(rect: rect).opacity(min(1, heroVisibility))
            messageBody.opacity(EntranceTimeline.visibility(t, 3.2, 3.75))
            deadlineAnchor
            syncAnchor
            newTaskAnchor
        }
    }

    private func heroLabel(rect: CGRect) -> some View {
        let calendar = EntranceTimeline.visibility(t, 3.93, 4.7, ramp: 0.2)
        let word = EntranceTimeline.smooth(t, 5.75, 6.28)
        let comparing = EntranceTimeline.smooth(t, 1.75, 2.5) * (1 - word)
            + EntranceTimeline.smooth(t, 8, 8.3)
        let size = EntranceTimeline.track(t, [(0, 17), (2.65, 19), (3.35, 24), (4.15, 13),
            (4.95, 16), (5.65, 16), (6.22, 32), (8.25, 21)])
        let x = rect.minX + 62 * (1 - calendar) + 12 * calendar
        let y = rect.minY + 24
        return ZStack(alignment: .topLeading) {
            EntranceSymbol(name: "books.vertical.fill", side: 38)
                .position(x: rect.minX + 30, y: rect.minY + 37)
                .scaleEffect(1 - calendar, anchor: .center)
            // The shared word is a single Text node for the entire word-level match cut.
            ZStack(alignment: .trailing) {
                Text(verbatim: "Global ").fixedSize().offset(x: -size * 6 * min(1, comparing * 2))
                Text(verbatim: "Comparing ").fixedSize().offset(x: size * 6 * (1 - max(0, min(1, comparing * 2 - 1))))
            }
            .font(.system(size: size, weight: .semibold))
            .frame(width: size * 5.7, height: size * 1.4, alignment: .trailing).clipped()
            .position(x: x + size * 2.85, y: y)
            Text(verbatim: "Perspectives")
                .font(.system(size: size, weight: .semibold)).fixedSize()
                .frame(width: size * 7, alignment: .leading)
                .position(x: x + size * 3.5 + size * 5.7 * (1 - calendar), y: y + size * 1.5 * calendar)
            Text(t < 1.75 ? "Marce Steyn" : "Global Perspectives")
                .font(.system(size: 12 - 2 * calendar)).opacity(0.55).lineLimit(2)
                .frame(width: max(20, rect.width - 80 + calendar * 56), alignment: .leading)
                .position(x: x + max(20, rect.width - 80 + calendar * 56) / 2, y: y + 25 + calendar * 32)
                .opacity(1 - word * (1 - EntranceTimeline.smooth(t, 8, 8.3)))
            Text(verbatim: "7:30 AM").font(.system(size: 11, weight: .medium)).foregroundStyle(.blue)
                .position(x: rect.minX + 40, y: rect.maxY - 18).opacity(calendar)
            Circle().fill(.red).frame(width: 7, height: 7)
                .position(x: rect.minX + min(rect.width - 24, 350), y: rect.minY + 25)
                .opacity(EntranceTimeline.visibility(t, 2.45, 3.17))
            Text("New Task").font(.system(size: 10, weight: .medium)).foregroundStyle(.blue)
                .position(x: rect.minX + min(rect.width - 64, 340), y: rect.minY + 57)
                .opacity(EntranceTimeline.visibility(t, 2.5, 3.14))
        }
        .foregroundStyle(EntrancePalette.text(dark))
    }

    private var messageBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Marce Steyn").font(.system(size: 12, weight: .semibold)).opacity(0.65)
            Text("Compare two sources and decide\nwhich perspective is more reliable.")
                .font(.system(size: 19)).lineSpacing(4)
        }.frame(width: 650, alignment: .leading).position(x: 690, y: 299)
            .foregroundStyle(.white)
    }

    private var deadlineAnchor: some View {
        let r = EntranceTimeline.rect(t, [(0, CGRect(x: 354, y: 346, width: 190, height: 35)),
            (3.45, CGRect(x: 354, y: 346, width: 190, height: 35)),
            (3.78, CGRect(x: 480, y: 285, width: 240, height: 180)),
            (4.15, CGRect(x: 633, y: 254, width: 66, height: 35)),
            (4.75, CGRect(x: 633, y: 254, width: 66, height: 35))])
        let zoom = EntranceTimeline.track(t, [(3.45, 14), (3.78, 112), (4.15, 28)])
        return ZStack {
            RoundedRectangle(cornerRadius: 12).fill(.blue.opacity(0.15)).entranceRect(r)
            Text("24").font(.system(size: zoom, weight: .semibold, design: .rounded)).foregroundStyle(.blue)
                .position(x: r.midX, y: r.midY)
            HStack { Text("Sep"); Spacer(); Text("7:30 AM") }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.blue)
                .frame(width: max(1, r.width - 18))
                .position(x: r.midX, y: r.midY)
                .opacity(1 - EntranceTimeline.smooth(t, 3.45, 3.7))
        }.opacity(EntranceTimeline.visibility(t, 3.1, 4.9))
    }

    private var syncAnchor: some View {
        let p = EntranceTimeline.smooth(t, 7.25, 7.95)
        let progress = EntranceTimeline.track(t, [(6.5, 1.0 / 9), (6.65, 1.0 / 9), (6.78, 3.0 / 9),
            (6.9, 6.0 / 9), (7.2, 1)])
        let width = 440 - p * 138
        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int((progress * 9).rounded()))").font(.system(size: 38, weight: .bold, design: .rounded))
                Text("/ 9").font(.system(size: 22)).opacity(0.5)
                Spacer()
                Image(systemName: t >= 7.2 ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                    .foregroundStyle(.teal).rotationEffect(.degrees(t >= 7.2 ? 0 : (t - 6.5) * 720))
            }
            ZStack(alignment: .leading) {
                Capsule().fill(.teal.opacity(0.15))
                Capsule().fill(LinearGradient(colors: [.planoraBlue, .planoraGreen], startPoint: .leading, endPoint: .trailing))
                    .frame(width: width * progress)
            }.frame(height: 7)
        }.frame(width: width).position(x: 635 - p * 35, y: 359 - p * 97)
            .foregroundStyle(EntrancePalette.text(dark))
            .opacity(EntranceTimeline.visibility(t, 6.5, 8.32))
    }

    private var newTaskAnchor: some View {
        let p = EntranceTimeline.smooth(t, 7.95, 8.32)
        return Text("1").font(.system(size: 21 + p * 13, weight: .bold, design: .rounded))
            .foregroundStyle(EntrancePalette.blue)
            .position(x: 744 - p * 276, y: 432 - p * 170)
            .scaleEffect(x: 1 - EntranceTimeline.smooth(t, 8.32, 8.5), y: 1, anchor: .leading)
            .opacity(EntranceTimeline.visibility(t, 7.5, 8.55))
    }
}
