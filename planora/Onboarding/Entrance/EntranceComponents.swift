import SwiftUI

enum EntrancePalette {
    static let ink = Color(red: 0.09, green: 0.12, blue: 0.17)
    static let paper = Color(red: 0.955, green: 0.967, blue: 0.98)
    static let night = Color(red: 0.025, green: 0.04, blue: 0.058)
    static let blue = Color.planoraBlue
    static let teal = Color.planoraGreen
    static func text(_ darkness: Double) -> Color {
        Color(red: 0.09 + 0.84 * darkness, green: 0.12 + 0.83 * darkness, blue: 0.17 + 0.81 * darkness)
    }
}

struct EntranceSurface: View {
    var darkness = 0.0
    var radius = 24.0
    var selected = 0.0
    var illumination = 0.0

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [
                Color(white: 1 - 0.87 * darkness),
                Color(red: 0.965 - 0.87 * darkness, green: 0.98 - 0.86 * darkness, blue: 1 - 0.83 * darkness)
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(EntrancePalette.blue.opacity(selected * 0.15))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.2 + illumination * 0.2), lineWidth: 0.7)
            }
            .shadow(color: .black.opacity(0.08 + 0.12 * darkness), radius: 16, y: 7)
    }
}

struct EntranceSymbol: View {
    let name: String
    var tint: Color = .planoraBlue
    var side = 40.0

    var body: some View {
        Image(systemName: name)
            .font(.system(size: side * 0.43, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: side, height: side)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: side * 0.3))
    }
}

struct EntranceCourseRow: View {
    let course: EntranceCourseModel
    var body: some View {
        HStack(spacing: 14) {
            EntranceSymbol(name: "books.vertical.fill")
            VStack(alignment: .leading, spacing: 5) {
                Text(course.title).font(.system(size: 16, weight: .semibold))
                Text(course.teacher).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(EntranceSurface(radius: 18))
    }
}

struct EntranceMessageRow: View {
    let message: EntranceMessageModel
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: "envelope").foregroundStyle(EntrancePalette.blue).font(.system(size: 19))
            VStack(alignment: .leading, spacing: 5) {
                Text(message.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Text(message.sender).font(.system(size: 12)).opacity(0.65)
                Text(message.detail).font(.system(size: 13)).opacity(0.65)
            }
            Spacer()
            Text("Today").font(.system(size: 11)).opacity(0.45)
        }
        .padding(.vertical, 15)
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
    }
}

struct EntranceBottomBar: View {
    let time: Double
    private var selection: Double {
        time < 2 ? 3 * EntranceTimeline.out(time, 0.15, 0.78) : 1
    }
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.92))
            Capsule().fill(EntrancePalette.teal.opacity(0.16))
                .frame(width: 66, height: 54)
                .offset(x: 7 + selection * 70)
                .scaleEffect(1 + 0.018 * sin(time * 28) * (1 - EntranceTimeline.smooth(time, 0.6, 0.95)))
            HStack(spacing: 0) {
                ForEach(Array(zip(["house.fill", "checklist", "plus", "books.vertical.fill", "magnifyingglass"],
                                  ["Home", "Tasks", "New", "Courses", "Search"]).enumerated()), id: \.offset) { index, item in
                    VStack(spacing: 5) {
                        Image(systemName: item.0).font(.system(size: 19, weight: .semibold))
                            .scaleEffect(index == 3 && time < 2 ? 1 + 0.08 * EntranceTimeline.smooth(time, 0.6, 0.78) : 1)
                        Text(item.1).font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(abs(selection - Double(index)) < 0.3 ? EntrancePalette.teal : EntrancePalette.ink.opacity(0.65))
                    .frame(width: 70, height: 56)
                }
            }
            .padding(.horizontal, 7)
        }
        .frame(width: 364, height: 66)
        .overlay(Capsule().strokeBorder(.white, lineWidth: 1))
        .shadow(color: .black.opacity(0.1), radius: 18, y: 8)
    }
}

struct EntranceRollingNumber: View {
    let before: String
    let after: String
    let progress: Double
    var size = 44.0
    var body: some View {
        ZStack {
            Text(before).offset(y: -size * 1.3 * progress)
            Text(after).offset(y: size * 1.3 * (1 - progress))
        }
        .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
        .frame(height: size * 1.3).clipped()
    }
}

extension View {
    func entranceRect(_ rect: CGRect) -> some View {
        frame(width: max(0.01, rect.width), height: max(0.01, rect.height))
            .position(x: rect.midX, y: rect.midY)
    }
}
