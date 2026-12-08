import QuartzCore
import SwiftUI

// A tiny 3D camera for the record bin. Records are flat squares hinged at
// their bottom edge, standing in a row in a bin; the camera looks down into
// the bin from above-front and a little to the side, like standing at a
// record-store bin. Each record's pose becomes one projective transform
// for SwiftUI's `projectionEffect`.
//
// World space: x right, y up, z toward the viewer; one unit = one point at
// recordSize 1 (everything scales with the record size).

/// Where and how one record sits. Animatable as a whole, so a record moves
/// smoothly between standing in the bin, flipped forward, lifted, and held
/// up in front of you.
struct RecordPose: VectorArithmetic {
    /// Hinge (bottom-centre of the sleeve), in record sizes.
    var x: Double = 0
    var y: Double = 0
    var z: Double = 0
    /// Lean back from upright, degrees (negative = tipped toward you).
    var tilt: Double = 0
    /// Turn about the vertical axis, degrees.
    var turn: Double = 0
    /// In-plane rotation, degrees, clockwise on screen.
    var spin: Double = 0
    var scale: Double = 1

    static var zero: RecordPose {
        RecordPose(x: 0, y: 0, z: 0, tilt: 0, turn: 0, spin: 0, scale: 0)
    }

    static func + (a: RecordPose, b: RecordPose) -> RecordPose {
        RecordPose(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z, tilt: a.tilt + b.tilt,
                   turn: a.turn + b.turn, spin: a.spin + b.spin, scale: a.scale + b.scale)
    }

    static func - (a: RecordPose, b: RecordPose) -> RecordPose {
        RecordPose(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z, tilt: a.tilt - b.tilt,
                   turn: a.turn - b.turn, spin: a.spin - b.spin, scale: a.scale - b.scale)
    }

    mutating func scale(by rhs: Double) {
        x *= rhs; y *= rhs; z *= rhs; tilt *= rhs; turn *= rhs; spin *= rhs; scale *= rhs
    }

    var magnitudeSquared: Double {
        x * x + y * y + z * z + tilt * tilt + turn * turn + spin * spin + scale * scale
    }
}

/// Row-major 4×4 matrix (column vectors: p' = M · p).
private struct Mat4 {
    var r: [Double]

    static let identity = Mat4(r: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])

    subscript(row: Int, col: Int) -> Double { r[row * 4 + col] }

    static func * (a: Mat4, b: Mat4) -> Mat4 {
        var out = [Double](repeating: 0, count: 16)
        for i in 0..<4 {
            for j in 0..<4 {
                var sum = 0.0
                for k in 0..<4 { sum += a[i, k] * b[k, j] }
                out[i * 4 + j] = sum
            }
        }
        return Mat4(r: out)
    }

    func apply(_ p: (Double, Double, Double, Double)) -> (Double, Double, Double, Double) {
        let v = [p.0, p.1, p.2, p.3]
        var o = [0.0, 0.0, 0.0, 0.0]
        for i in 0..<4 { for k in 0..<4 { o[i] += self[i, k] * v[k] } }
        return (o[0], o[1], o[2], o[3])
    }

    static func translate(_ x: Double, _ y: Double, _ z: Double) -> Mat4 {
        Mat4(r: [1, 0, 0, x, 0, 1, 0, y, 0, 0, 1, z, 0, 0, 0, 1])
    }

    static func scale(_ s: Double) -> Mat4 {
        Mat4(r: [s, 0, 0, 0, 0, s, 0, 0, 0, 0, s, 0, 0, 0, 0, 1])
    }

    static func rotX(_ degrees: Double) -> Mat4 {
        let a = degrees * .pi / 180, c = cos(a), s = sin(a)
        return Mat4(r: [1, 0, 0, 0, 0, c, -s, 0, 0, s, c, 0, 0, 0, 0, 1])
    }

    static func rotY(_ degrees: Double) -> Mat4 {
        let a = degrees * .pi / 180, c = cos(a), s = sin(a)
        return Mat4(r: [c, 0, s, 0, 0, 1, 0, 0, -s, 0, c, 0, 0, 0, 0, 1])
    }

    static func rotZ(_ degrees: Double) -> Mat4 {
        let a = degrees * .pi / 180, c = cos(a), s = sin(a)
        return Mat4(r: [c, -s, 0, 0, s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
    }
}

struct CrateCamera {
    /// Looking down into the bin, degrees above horizontal.
    static let elevation = 46.0
    /// Standing a little to the left: rows recede up and to the right.
    static let yaw = -12.0
    /// Camera distance, in record sizes (perspective strength).
    static let distance = 5.0

    /// Record size in points.
    var size: CGFloat
    /// Screen position of the world origin (the front record's hinge).
    var center: CGPoint

    private var view: Mat4 { Mat4.rotX(Self.elevation) * Mat4.rotY(Self.yaw) }

    /// Camera space → screen (homogeneous; points).
    private var projection: Mat4 {
        let d = Self.distance * Double(size)
        let cx = Double(center.x), cy = Double(center.y)
        return Mat4(r: [1, 0, -cx / d, cx,
                        0, -1, -cy / d, cy,
                        0, 0, 1, 0,
                        0, 0, -1 / d, 1])
    }

    /// A record's local view coordinates (0…size, y down) → world (points).
    private func model(_ pose: RecordPose) -> Mat4 {
        let s = Double(size)
        let local = Mat4(r: [1, 0, 0, -s / 2,
                             0, -1, 0, s,
                             0, 0, 1, 0,
                             0, 0, 0, 1])
        return Mat4.translate(pose.x * s, pose.y * s, pose.z * s)
            * Mat4.rotY(pose.turn)
            * Mat4.rotX(-pose.tilt)
            * Mat4.rotZ(-pose.spin)
            * Mat4.scale(pose.scale)
            * local
    }

    private func full(_ pose: RecordPose) -> Mat4 { projection * view * model(pose) }

    /// The transform for `projectionEffect` on a size×size view placed at
    /// the container's top-left corner.
    func transform(_ pose: RecordPose) -> ProjectionTransform {
        let t = full(pose)
        var m = CATransform3DIdentity
        // Core Animation multiplies row vectors (p · M): transpose.
        m.m11 = t[0, 0]; m.m12 = t[1, 0]; m.m13 = t[2, 0]; m.m14 = t[3, 0]
        m.m21 = t[0, 1]; m.m22 = t[1, 1]; m.m23 = t[2, 1]; m.m24 = t[3, 1]
        m.m31 = t[0, 2]; m.m32 = t[1, 2]; m.m33 = t[2, 2]; m.m34 = t[3, 2]
        m.m41 = t[0, 3]; m.m42 = t[1, 3]; m.m43 = t[2, 3]; m.m44 = t[3, 3]
        return ProjectionTransform(m)
    }

    /// A point of the record (local view coordinates) on screen.
    func project(_ pose: RecordPose, u: CGFloat, v: CGFloat) -> CGPoint {
        let p = full(pose).apply((Double(u), Double(v), 0, 1))
        return CGPoint(x: p.0 / p.3, y: p.1 / p.3)
    }

    /// A world point (in record sizes) on screen.
    func project(x: Double, y: Double, z: Double) -> CGPoint {
        let s = Double(size)
        let p = (projection * view).apply((x * s, y * s, z * s, 1))
        return CGPoint(x: p.0 / p.3, y: p.1 / p.3)
    }

    /// The record's outline on screen (top-left, top-right, bottom-right,
    /// bottom-left of the sleeve).
    func quad(_ pose: RecordPose) -> [CGPoint] {
        [project(pose, u: 0, v: 0), project(pose, u: size, v: 0),
         project(pose, u: size, v: size), project(pose, u: 0, v: size)]
    }

    /// False when the camera sees the back of the sleeve (tipped far
    /// enough toward you): the projected outline's winding flips.
    func facesFront(_ pose: RecordPose) -> Bool {
        let q = quad(pose)
        let ax = q[1].x - q[0].x, ay = q[1].y - q[0].y
        let bx = q[3].x - q[0].x, by = q[3].y - q[0].y
        return ax * by - ay * bx > 0
    }

    static func contains(_ quad: [CGPoint], _ p: CGPoint) -> Bool {
        var sign: CGFloat = 0
        for i in 0..<quad.count {
            let a = quad[i], b = quad[(i + 1) % quad.count]
            let cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            if cross != 0 {
                if sign == 0 { sign = cross } else if (cross > 0) != (sign > 0) { return false }
            }
        }
        return true
    }
}
