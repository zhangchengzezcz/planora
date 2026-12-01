import Foundation
import CoreGraphics

/// Pure presentation time. No scene owns a timer, navigation, or persistence.
enum EntranceScene: String, CaseIterable {
    case tabs, courses, courseToMessage, message, deadline, calendar, task, wordMatch
    case sync, connected, newTask, complete, progress, subjects, lanes
    case highwayOne, highwayTwo, highwayThree, convergence, reveal, home

    var interval: Range<Double> {
        let stops = EntranceTimeline.stops
        let index = Self.allCases.firstIndex(of: self)!
        return stops[index]..<stops[index + 1]
    }
}

enum EntranceTimeline {
    static let duration = 15.3
    static let reducedDuration = 0.4
    static let stops: [Double] = [0, 0.95, 1.7, 2.65, 3.45, 4.15, 4.95, 5.75,
        6.35, 7.25, 7.95, 8.55, 9.25, 9.8, 10.2, 10.55, 11.45, 12.35, 13.25, 14, 14.55, 15.3]
    static let keyframes: [Double] = [0.42, 0.9, 2.12, 2.96, 3.8, 4.32, 5.08, 5.55,
        6.03, 6.55, 7.23, 7.92, 9.13, 9.64, 10.05, 10.4, 10.93, 11.84, 12.53,
        12.91, 13.27, 13.65, 14.32, 14.92, 15.3]

    static func scene(at time: Double) -> EntranceScene {
        EntranceScene.allCases.last(where: { time >= $0.interval.lowerBound }) ?? .tabs
    }

    static func unit(_ time: Double, _ start: Double, _ end: Double) -> Double {
        min(1, max(0, (time - start) / max(0.0001, end - start)))
    }

    static func smooth(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let x = unit(time, start, end)
        return x * x * x * (x * (6 * x - 15) + 10)
    }

    static func out(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let x = unit(time, start, end)
        return 1 - pow(1 - x, 4)
    }

    static func mix(_ a: Double, _ b: Double, _ u: Double) -> Double { a + (b - a) * u }
    static func mix(_ a: CGRect, _ b: CGRect, _ u: Double) -> CGRect {
        CGRect(x: mix(a.minX, b.minX, u), y: mix(a.minY, b.minY, u),
               width: mix(a.width, b.width, u), height: mix(a.height, b.height, u))
    }

    static func track(_ time: Double, _ keys: [(Double, Double)]) -> Double {
        guard let first = keys.first, let last = keys.last else { return 0 }
        if time <= first.0 { return first.1 }
        for index in 1..<keys.count where time < keys[index].0 {
            let a = keys[index - 1], b = keys[index]
            return mix(a.1, b.1, smooth(time, a.0, b.0))
        }
        return last.1
    }

    static func rect(_ time: Double, _ keys: [(Double, CGRect)]) -> CGRect {
        guard let first = keys.first, let last = keys.last else { return .zero }
        if time <= first.0 { return first.1 }
        for index in 1..<keys.count where time < keys[index].0 {
            let a = keys[index - 1], b = keys[index]
            return mix(a.1, b.1, smooth(time, a.0, b.0))
        }
        return last.1
    }

    static func visibility(_ time: Double, _ start: Double, _ end: Double, ramp: Double = 0.12) -> Double {
        smooth(time, start, start + ramp) * (1 - smooth(time, end - ramp, end))
    }

    static func press(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let u = unit(time, start, end)
        return 1 - 0.035 * sin(.pi * u)
    }
}

/// Accumulated active time, not Date-since-launch. Paused time is never counted.
struct EntrancePlayback {
    private(set) var elapsed = 0.0
    private(set) var lastTick: Double?
    private(set) var isFinished = false
    private(set) var isActive = true
    let duration: Double

    init(reducedMotion: Bool = false) {
        duration = reducedMotion ? EntranceTimeline.reducedDuration : EntranceTimeline.duration
    }

    mutating func tick(_ uptime: Double) {
        guard isActive, !isFinished else { return }
        if let lastTick { elapsed = min(duration, elapsed + max(0, uptime - lastTick)) }
        lastTick = uptime
        if elapsed >= duration { finish() }
    }

    mutating func setActive(_ active: Bool) {
        isActive = active
        lastTick = nil
    }

    mutating func finish() {
        elapsed = duration
        isFinished = true
        lastTick = nil
    }
}
