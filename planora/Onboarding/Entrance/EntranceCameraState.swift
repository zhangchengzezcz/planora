import SwiftUI

struct EntranceCameraState {
    var x = 0.0
    var y = 0.0
    var z = 0.0
    var focalLength = 1100.0
    var roll = -11.0

    func project(x worldX: Double, y worldY: Double, z worldZ: Double) -> (point: CGPoint, scale: Double) {
        let depth = max(450, focalLength + worldZ - z)
        let scale = focalLength / depth
        let angle = roll * .pi / 180
        let px = (worldX - x) * scale
        let py = (worldY - y) * scale
        return (CGPoint(x: 600 + px * cos(angle) - py * sin(angle),
                        y: 400 + px * sin(angle) + py * cos(angle)), scale)
    }

    static func highway(at time: Double) -> Self {
        let t = max(0, time - 10.2)
        let lock = EntranceTimeline.smooth(time, 13.25, 14)
        return Self(x: 35 * t * (1 - lock), y: -14 * t * (1 - lock),
                    z: 60 * t * (1 - lock), focalLength: 1100, roll: -11 - lock)
    }
}

struct EntranceViewport {
    let size: CGSize
    let time: Double

    var scale: Double {
        if size.width < 600 {
            let wide = EntranceTimeline.smooth(time, 9.8, 10.55)
                * (1 - EntranceTimeline.smooth(time, 13.8, 14.3))
            return min(size.width / 430, size.height / 780) * (1 - 0.3 * wide)
        }
        return min(size.width / 1200, size.height / 800)
    }

    var focus: CGPoint {
        guard size.width < 600 else { return CGPoint(x: 600, y: 400) }
        return CGPoint(x: EntranceTimeline.track(time, [(0, 600), (1.7, 600), (2.65, 510),
            (3.45, 550), (3.8, 600), (4.15, 690), (4.95, 510), (5.55, 928),
            (6.3, 690), (6.7, 635), (7.95, 600), (15.3, 600)]),
            y: EntranceTimeline.track(time, [(0, 400), (2.65, 335), (4.15, 370), (5.55, 385), (7.95, 400)]))
    }

    func stageRect(_ rect: CGRect) -> CGRect {
        CGRect(x: (rect.minX - size.width / 2) / scale + focus.x,
               y: (rect.minY - size.height / 2) / scale + focus.y,
               width: rect.width / scale, height: rect.height / scale)
    }
}
