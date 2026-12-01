import SwiftUI

struct EntranceStripPose {
    var rect: CGRect
    var roll: Double
    var yaw: Double
    var depth: Double
}

enum EntranceMarkGeometry {
    // Original Icon Composer geometry, in its 1024-point artboard.
    static let blocks: [CGRect] = [
        CGRect(x: 205, y: 230, width: 190, height: 102), CGRect(x: 435, y: 230, width: 395, height: 102),
        CGRect(x: 140, y: 390, width: 450, height: 102), CGRect(x: 630, y: 390, width: 255, height: 102),
        CGRect(x: 125, y: 550, width: 175, height: 102), CGRect(x: 340, y: 550, width: 510, height: 102),
        CGRect(x: 190, y: 710, width: 315, height: 102), CGRect(x: 545, y: 710, width: 235, height: 102)
    ]

    static func rect(_ index: Int, side: Double = 500) -> CGRect {
        let b = blocks[index]
        let s = side / 1024
        let angle = -12.0 * .pi / 180
        let x = (b.midX - 512) * s, y = (b.midY - 512) * s
        return CGRect(x: 600 + x * cos(angle) - y * sin(angle) - b.width * s / 2,
                      y: 400 + x * sin(angle) + y * cos(angle) - b.height * s / 2,
                      width: b.width * s, height: b.height * s)
    }
}

enum EntranceHighwayGeometry {
    static func worldPose(_ task: EntranceTaskModel, time: Double) -> EntranceStripPose {
        let group = task.id == 8 ? 2 : task.id / 3
        let lane = task.id == 8 ? 1 : task.id % 3
        let speed = 630.0 + Double(group) * 180
        let centerTime = 10.95 + Double(group) * 0.9
        let z = [-190.0, 20, 500][lane]
        // Later groups approach from depth; cap their travel while they are outside the frustum.
        let travel = min(700, (centerTime - time) * speed)
        let x = travel + [-100.0, 80, 0][lane]
        let y = [-175.0, 5, 195][lane] + (task.id == 8 ? 160 : 0)
        var camera = EntranceCameraState.highway(at: time)
        let retreat = EntranceTimeline.smooth(time, 12.65, 13.25)
        camera.x = EntranceTimeline.mix(camera.x, -760, retreat)
        camera.z = EntranceTimeline.mix(camera.z, -1000, retreat)
        let projected = camera.project(x: x, y: y, z: z)
        let width = 270 + EntranceMarkGeometry.blocks[task.markIndex].width * 0.34
        let height = EntranceTimeline.mix(152, 67, EntranceTimeline.smooth(time, 12.55, 13.25))
        return EntranceStripPose(rect: CGRect(x: projected.point.x - width * projected.scale / 2,
            y: projected.point.y - height * projected.scale / 2, width: width * projected.scale,
            height: height * projected.scale), roll: [-8.0, -10, -13][lane], yaw: 12, depth: z)
    }

    static func progressRect(_ task: EntranceTaskModel) -> CGRect {
        let row = [3, 0, 1, 5, 2, 4][task.id % 6]
        return CGRect(x: 300, y: 232 + Double(row) * 61, width: 600 * [0.82, 0.83, 0.7, 0.6, 1, 1, 0.65, 0.6, 0.4][task.id], height: 7)
    }

    static func pose(_ task: EntranceTaskModel, time: Double, landing: [EntranceLandingID: CGRect]) -> EntranceStripPose {
        let progress = progressRect(task)
        let completion = CGRect(x: 432, y: 653, width: 336, height: 54)
        if time < 9.8 {
            let strip = EntranceTimeline.rect(time, [(8.9, completion), (9.25, completion),
                (9.52, CGRect(x: 230, y: 465, width: 740, height: 45)),
                (9.8, progressRect(EntranceContentModel.tasks[0]))])
            return .init(rect: strip, roll: 0, yaw: 0, depth: 0)
        }
        if time < 10.55 {
            let original = progressRect(EntranceContentModel.tasks[0])
            let split = EntranceTimeline.mix(original, progress, EntranceTimeline.smooth(time, 9.8, 10.13))
            let world = worldPose(task, time: time)
            let p = EntranceTimeline.smooth(time, 10.2, 10.55)
            return .init(rect: EntranceTimeline.mix(split, world.rect, p), roll: world.roll * p, yaw: world.yaw * p, depth: world.depth * p)
        }
        if time < 13.25 { return worldPose(task, time: time) }
        let start = worldPose(task, time: 13.25)
        let target = EntranceMarkGeometry.rect(task.markIndex)
        let lock = EntranceTimeline.smooth(time, 13.25, 14)
        var rect = EntranceTimeline.mix(start.rect, target, lock)
        // A common residual drift gives the locked lanes forward momentum through the reveal.
        rect.origin.x += 10 * sin(.pi * EntranceTimeline.unit(time, 13.25, 14))
        let unfold = EntranceTimeline.smooth(time, 14.55, 15.15)
        let homeRect = landing[EntranceLandingID.forStrip(task.markIndex)] ?? landing[.focus]
            ?? landing[.calendar] ?? defaultLanding(task.markIndex)
        rect = EntranceTimeline.mix(rect, homeRect, unfold)
        if task.id == 8 {
            // The two Chinese strips join end-to-end into one continuous mark segment.
            rect.size.width *= 1 - EntranceTimeline.smooth(time, 13.25, 14)
        }
        return .init(rect: rect, roll: EntranceTimeline.mix(start.roll, -12, lock) * (1 - unfold),
                     yaw: 12 * (1 - lock), depth: start.depth * (1 - lock))
    }

    static func defaultLanding(_ index: Int) -> CGRect {
        switch index {
        case 0, 1: CGRect(x: 250 + Double(index) * 430, y: 154, width: 410, height: 110)
        case 2, 3: CGRect(x: 250, y: 286, width: 840, height: 230)
        default: CGRect(x: 250, y: 544 + Double((index - 4) / 2) * 100, width: 840, height: 88)
        }
    }
}

/// Each persistent strip is first a completion/progress bar, then a task, then a logo segment.
struct EntranceHighway: View {
    let time: Double
    var landing: [EntranceLandingID: CGRect] = [:]
    var homeIsDark = false

    var body: some View {
        ZStack {
            ForEach(EntranceContentModel.tasks) { task in
                let pose = EntranceHighwayGeometry.pose(task, time: time, landing: landing)
                let birth = task.id == 0 ? EntranceTimeline.smooth(time, 8.94, 9.03)
                    : EntranceTimeline.smooth(time, task.id < 6 ? 9.8 + Double(task.id) * 0.018 : 10.21,
                                               task.id < 6 ? 10.12 : 10.46)
                EntranceFlowStrip(task: task, time: time, pose: pose, homeIsDark: homeIsDark)
                    .opacity(birth)
                    .zIndex(-pose.depth)
            }
            completionLabel
            progressLabels
        }
    }

    private var completionLabel: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark").scaleEffect(1 + 0.14 * sin(.pi * EntranceTimeline.unit(time, 9.08, 9.22)))
            Text("Mark Complete").font(.system(size: 17, weight: .semibold))
        }.foregroundStyle(.white).position(x: 600, y: 680)
            .scaleEffect(EntranceTimeline.press(time, 9.04, 9.22))
            .opacity(EntranceTimeline.visibility(time, 8.94, 9.4))
    }

    private var progressLabels: some View {
        ZStack {
            HStack(alignment: .center, spacing: 90) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Global Perspectives").font(.system(size: 17, weight: .semibold))
                    EntranceRollingNumber(before: "81%", after: "82%", progress: EntranceTimeline.smooth(time, 9.45, 9.78))
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text("This Week").font(.system(size: 17, weight: .semibold))
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        EntranceRollingNumber(before: "39", after: "40", progress: EntranceTimeline.smooth(time, 9.46, 9.79))
                        Text("/ 45").font(.system(size: 26)).opacity(0.5)
                    }
                }
            }.position(x: 600, y: 364).opacity(EntranceTimeline.visibility(time, 9.35, 9.99))
            VStack(alignment: .leading, spacing: 0) {
                Text("Learning Progress").font(.system(size: 28, weight: .bold)).padding(.bottom, 34)
                ForEach(EntranceContentModel.progressOrder, id: \.self) { index in
                    let c = EntranceContentModel.courses[index]
                    HStack { Text(c.title); Spacer(); Text("\(c.progress)%").monospacedDigit() }
                        .font(.system(size: 16, weight: .medium)).frame(height: 61, alignment: .top)
                }
                Text("This Week     40 / 45 tasks").font(.system(size: 16, weight: .semibold)).padding(.top, 20)
            }.frame(width: 600).position(x: 600, y: 401)
                .offset(x: -180 * EntranceTimeline.smooth(time, 10.2, 10.48))
                .opacity(EntranceTimeline.visibility(time, 9.8, 10.5))
        }.foregroundStyle(EntrancePalette.ink)
    }
}

private struct EntranceFlowStrip: View {
    let task: EntranceTaskModel
    let time: Double
    let pose: EntranceStripPose
    var homeIsDark = false

    private var abstract: Double { EntranceTimeline.smooth(time, 12.5, 13.3) }
    private var expand: Double { EntranceTimeline.smooth(time, 10.2, 10.55) }
    private var lock: Double { EntranceTimeline.smooth(time, 13.25, 14) }
    private var radius: Double { EntranceTimeline.mix(8, min(24, pose.rect.height * 0.34), expand) }

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [
                    stripColor(top: true), stripColor(top: false)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(.white.opacity(expand * 0.3), lineWidth: 0.8)
                }
                .frame(width: max(0.01, pose.rect.width), height: max(0.01, pose.rect.height))
                .overlay(alignment: .leading) {
                    stripContents
                        .frame(width: max(0.01, pose.rect.width), height: max(0.01, pose.rect.height), alignment: .leading)
                        .clipped()
                }
                .background {
                    ForEach(1..<3) { trail in
                        RoundedRectangle(cornerRadius: radius)
                            .fill(task.type.tint.opacity(0.09 / Double(trail)))
                            .offset(x: Double(trail) * 13)
                            .opacity(EntranceTimeline.visibility(time, 11.45, 13.25) * (pose.depth < 0 ? 1 : 0.25))
                    }
                }
                .shadow(color: .black.opacity(0.16 * expand * (1 - lock)), radius: 12, y: 8)
                .rotation3DEffect(.degrees(pose.yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .rotationEffect(.degrees(pose.roll))
                .scaleEffect(task.id == 0 ? EntranceTimeline.press(time, 9.04, 9.22) : 1)
                .position(x: pose.rect.midX, y: pose.rect.midY)
    }

    private var stripContents: some View {
        ZStack(alignment: .leading) {
            content
                .padding(.horizontal, 20)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: max(0, pose.rect.width * (1 - EntranceTimeline.smooth(time, 12.85, 13.26))))
                }
                .opacity(expand)
            // The type tile compresses to a dot, then elongates into the strip's own leading end.
            RoundedRectangle(cornerRadius: 10 + abstract * 16)
                .fill(task.type.tint.opacity(0.22))
                .frame(width: 38 * (1 - abstract) + pose.rect.width * abstract,
                       height: 38 * (1 - abstract) + pose.rect.height * abstract)
                .overlay(alignment: .leading) {
                    Image(systemName: task.type.symbol)
                        .font(.system(size: 18, weight: .semibold)).foregroundStyle(task.type.tint)
                        .frame(width: 38, height: 38)
                        .scaleEffect(x: max(0.001, 1 - abstract), y: max(0.001, 1 - abstract))
                }
                .offset(x: 16 * (1 - abstract))
                .opacity(expand * (1 - lock))
        }
    }

    private func stripColor(top: Bool) -> Color {
        if time < 10.2 { return top ? .planoraBlue : .planoraGreen }
        let unfold = EntranceTimeline.smooth(time, 14.55, 15.15)
        let target = homeIsDark ? 0.15 : 1.0
        return Color(red: EntranceTimeline.mix((top ? 0.93 : 0.78) - lock * 0.3, target, unfold),
                     green: EntranceTimeline.mix((top ? 0.97 : 0.88) - lock * 0.15, target, unfold),
                     blue: EntranceTimeline.mix((top ? 1 : 0.95) - lock * 0.05, target, unfold))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(task.title).font(.system(size: 18, weight: .semibold))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .scaleEffect(x: 1 - 0.75 * EntranceTimeline.smooth(time, 12.84, 13.2), y: 1, anchor: .leading)
            Text(task.course).font(.system(size: 12)).opacity(0.6)
                .mask(alignment: .leading) { Rectangle().scaleEffect(x: 1 - EntranceTimeline.smooth(time, 12.73, 12.94), anchor: .leading) }
            Text(task.deadline).font(.system(size: 12, weight: .medium)).foregroundStyle(task.type.tint)
                .opacity(1 - EntranceTimeline.smooth(time, 12.63, 12.8))
            HStack {
                Text(task.type.title).font(.system(size: 10, weight: .semibold))
                    .opacity(1 - EntranceTimeline.smooth(time, 12.68, 12.85))
                Text("· Medium").font(.system(size: 10))
                    .opacity(1 - EntranceTimeline.smooth(time, 12.56, 12.73))
                Spacer()
                Text("0%").font(.system(size: 10, weight: .semibold))
                    .opacity(1 - EntranceTimeline.smooth(time, 12.48, 12.62))
            }
        }.padding(.leading, 49).foregroundStyle(EntrancePalette.ink)
    }
}
