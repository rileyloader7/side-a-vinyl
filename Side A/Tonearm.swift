import Foundation

/// All dimensions are in the turntable's 1000-unit reference space.
enum Tonearm {
    static let rest = -5.8
    static let pivot = CGPoint(x: 892, y: 212)
    static let record = CGPoint(x: 445, y: 500)

    static func playbackAngle(_ progress: Double) -> Double {
        10.8 + 20.2 * min(1, max(0, progress))
    }

    /// Inverse-rotate the touch into the arm's coordinate system, including
    /// the offset at the cartridge. The hit area stays usable on small phones.
    static func hit(_ point: CGPoint, angle: Double, tolerance: Double) -> Bool {
        let a = angle * .pi/180
        let dx = point.x - pivot.x, dy = point.y - pivot.y
        let x = dx*cos(a) + dy*sin(a)
        let y = -dx*sin(a) + dy*cos(a)
        let bend = max(0, y-400)*0.38
        return (60...610).contains(y) && abs(x + bend) < max(y > 422 ? 67 : 42, tolerance)
    }

    static func drag(from start: CGPoint, to point: CGPoint, angle: Double) -> Double {
        func bearing(_ location: CGPoint) -> Double {
            atan2(pivot.x - location.x, max(1, location.y - pivot.y))*180 / .pi
        }
        return min(32, max(rest, angle + bearing(point) - bearing(start)))
    }

    static func overRecord(_ angle: Double) -> Bool {
        let a = angle * .pi/180
        let x = pivot.x - 64*cos(a) - 548*sin(a)
        let y = pivot.y - 64*sin(a) + 548*cos(a)
        return hypot(x-record.x,y-record.y) <= 414
    }
}
