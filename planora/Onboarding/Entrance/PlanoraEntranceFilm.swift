import SwiftUI

struct PlanoraEntranceFilm: View {
    var landing: [EntranceLandingID: CGRect] = [:]
    let onComplete: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var playback = EntrancePlayback()
    @State private var hasCompleted = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if reduceMotion {
                EntranceReducedMotion(time: playback.elapsed)
            } else {
                EntranceFilmFrame(time: playback.elapsed, landing: landing, homeIsDark: colorScheme == .dark)
            }
            if !reduceMotion {
                Button(action: finish) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                        .frame(width: 44, height: 44).background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.plain).padding(20)
                .accessibilityLabel(String(localized: "Skip"))
                .keyboardShortcut(.cancelAction)
            }
        }
        .accessibilityElement(children: .contain)
        .task(id: scenePhase) {
            guard scenePhase == .active, !hasCompleted else { return }
            playback.setActive(true)
            while !Task.isCancelled && !hasCompleted {
                playback.tick(ProcessInfo.processInfo.systemUptime)
                let end = reduceMotion ? EntranceTimeline.reducedDuration : EntranceTimeline.duration
                if playback.elapsed >= end { finish(); return }
                do { try await Task.sleep(for: .milliseconds(16)) }
                catch { return }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            playback.setActive(phase == .active)
        }
        .onChange(of: reduceMotion) { _, enabled in
            if enabled { finish() }
        }
        .onDisappear { playback.finish() }
    }

    private func finish() {
        guard !hasCompleted else { return }
        hasCompleted = true
        playback.finish()
        onComplete()
    }
}

struct EntranceFilmFrame: View {
    let time: Double
    var landing: [EntranceLandingID: CGRect] = [:]
    var grayscale = false
    var homeIsDark = false

    var body: some View {
        GeometryReader { proxy in
            let viewport = EntranceViewport(size: proxy.size, time: time)
            let targets = landing.mapValues { viewport.stageRect($0) }
            let end = EntranceTimeline.smooth(time, 15.15, 15.3)
            ZStack {
                background
                stage(landing: targets, canvasSize: CGSize(width: proxy.size.width / viewport.scale, height: proxy.size.height / viewport.scale))
                    .frame(width: 1200, height: 800)
                    .scaleEffect(viewport.scale)
                    .position(x: proxy.size.width / 2 - (viewport.focus.x - 600) * viewport.scale,
                              y: proxy.size.height / 2 - (viewport.focus.y - 400) * viewport.scale)
            }
            .saturation(grayscale ? 0 : 1)
            .frame(width: proxy.size.width, height: proxy.size.height).clipped()
            .opacity(1 - end)
        }
        .accessibilityHidden(true)
    }

    private var darkness: Double {
        EntranceTimeline.smooth(time, 1.7, 2.65) * (1 - EntranceTimeline.smooth(time, 7.25, 7.95))
            + EntranceTimeline.smooth(time, 10.2, 10.8)
    }

    private var background: some View {
        ZStack {
            EntrancePalette.paper
            EntrancePalette.night.opacity(min(1, darkness))
        }
    }

    private func stage(landing: [EntranceLandingID: CGRect], canvasSize: CGSize) -> some View {
        let phoneRect = EntranceTimeline.rect(time, [
            (0, CGRect(x: 400, y: 20, width: 400, height: 760)),
            (1.7, CGRect(x: 400, y: 20, width: 400, height: 760)),
            (2.65, CGRect(x: 64, y: 55, width: 1072, height: 705)),
            (7.25, CGRect(x: 64, y: 55, width: 1072, height: 705)),
            (7.95, CGRect(x: 400, y: 20, width: 400, height: 760)),
            (9.25, CGRect(x: 400, y: 20, width: 400, height: 760)),
            (9.8, CGRect(x: 190, y: 90, width: 820, height: 630))])
        return ZStack {
            EntranceSurface(darkness: min(1, darkness), radius: 38)
                .entranceRect(phoneRect)
                .opacity(1 - EntranceTimeline.smooth(time, 9.85, 10.4))
            EntranceLogoFormation(time: time, canvasSize: canvasSize, homeIsDark: homeIsDark)
            EntranceInterfaceScenes(time: time)
            if time < 8.95 { EntranceSharedObjects(time: time) }
            if time >= 8.94 { EntranceHighway(time: time, landing: landing, homeIsDark: homeIsDark) }
            EntranceBottomBar(time: time).position(x: 600, y: 733)
                .opacity((1 - EntranceTimeline.smooth(time, 1.75, 2.2))
                    + EntranceTimeline.visibility(time, 8.08, 8.7))
        }
        .frame(width: 1200, height: 800)
        .scaleEffect(EntranceTimeline.track(time, [(0, 1.3), (0.15, 1.3), (0.95, 1), (3.45, 1), (3.78, 1.12), (4.15, 1), (5.65, 1), (6.25, 1.06), (6.5, 1), (15.3, 1)]))
        .offset(y: EntranceTimeline.track(time, [(0, -115), (0.15, -115), (0.95, 0)]))
    }
}

private struct EntranceReducedMotion: View {
    let time: Double
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                EntrancePalette.paper
                ZStack {
                    EntranceLogoFormation(time: 14.45)
                    ForEach(0..<8) { index in
                        let r = EntranceMarkGeometry.rect(index)
                        RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.65))
                            .entranceRect(r).rotationEffect(.degrees(-12))
                    }
                }.frame(width: 1200, height: 800).scaleEffect(0.28 + 0.008 * EntranceTimeline.smooth(time, 0, 0.4))
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }.opacity(1 - EntranceTimeline.smooth(time, 0.12, 0.4))
        }.accessibilityHidden(true)
    }
}
