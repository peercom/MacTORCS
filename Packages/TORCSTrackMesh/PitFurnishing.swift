// SPDX-License-Identifier: GPL-2.0-only
import Foundation
import simd

/// What is in a garage: its crew, and what they work with.
///
/// The garages were built and stood empty. A garage in use now has its
/// doors up and, inside, the things a pit garage has: tyres in stacks, some
/// of them in their blankets, a roller cabinet, a run of cabinets along the
/// back with cases and a screen on it, gas bottles, a fuel drum, an
/// extinguisher at each pier, a jack by the door, and the crew, in overalls
/// and helmets, standing in the doorway or at their work.
///
/// Everything is solid: a figure is built limb by limb through its joints,
/// so it is a figure from down the lane as well as from in front of it,
/// which a picture on a card is not. All of it draws from two sheets, one
/// for the crew and one for the kit (`MaterialRecipes.pitCrew`, `pitKit`),
/// and each thing shows its own part of its sheet.
public enum PitFurnishing {
    /// A part of a sheet: its lower left corner and its size, in texture
    /// coordinates with the foot of the sheet at nought.
    public typealias Region = (origin: SIMD2<Float>, size: SIMD2<Float>)

    // MARK: - The sheets

    /// The crew's sheet has a team to a column.
    public static let colourways = 4

    public enum Part: CaseIterable, Sendable { case helmet, suit, sleeve, leg }

    /// Where a part of a figure is on the crew's sheet. A sleeve has its
    /// shoulder at the top and its glove at the foot; a leg its hip at the
    /// top and its boot at the foot.
    public static func crew(_ part: Part, colourway: Int) -> Region {
        let width = 1 / Float(colourways)
        let column = Float(((colourway % colourways) + colourways) % colourways) * width
        switch part {
        case .helmet: return (SIMD2(column, 0.78), SIMD2(width, 0.22))
        case .suit: return (SIMD2(column, 0.40), SIMD2(width, 0.38))
        case .sleeve: return (SIMD2(column, 0), SIMD2(width / 2, 0.40))
        case .leg: return (SIMD2(column + width / 2, 0), SIMD2(width / 2, 0.40))
        }
    }

    /// How far up its strip a glove comes, and a boot.
    public static let glove: Float = 0.24, boot: Float = 0.20

    /// The kit's sheet, four cells by four, from the top left.
    public static let kit = ["drawers", "panel", "mat", "worktop",
                             "bottle", "drum", "drum-top", "extinguisher",
                             "tyre", "tyre-top", "blanket", "jack",
                             "case", "screen", "steel", "lamp"]

    /// Where a thing's cell is on the kit's sheet.
    public static func kitCell(_ name: String) -> Region {
        let index = kit.firstIndex(of: name) ?? kit.count - 2
        return (SIMD2(Float(index % 4) / 4, 1 - Float(index / 4 + 1) / 4), SIMD2(0.25, 0.25))
    }

    /// The parts of a timing stand's sheet, a team to a column as the
    /// crew's is: the top of its roof, the board round the roof's edge,
    /// the panels round its platform and the back of its desk, its row of
    /// screens, the top of its desk, the tread plate of its floor, its
    /// steelwork, and the underside of its roof.
    public enum StandPart: CaseIterable, Sendable { case roof, fascia, skirt, screens, desk, plate, steel, ceiling }

    /// Where a part of a timing stand is on its sheet.
    public static func stand(_ part: StandPart, colourway: Int) -> Region {
        let width = 1 / Float(colourways)
        let column = Float(((colourway % colourways) + colourways) % colourways) * width
        switch part {
        case .roof: return (SIMD2(column, 0.80), SIMD2(width, 0.20))
        case .fascia: return (SIMD2(column, 0.70), SIMD2(width, 0.10))
        case .skirt: return (SIMD2(column, 0.50), SIMD2(width, 0.20))
        case .screens: return (SIMD2(column, 0.30), SIMD2(width, 0.20))
        case .desk: return (SIMD2(column, 0.20), SIMD2(width, 0.10))
        case .plate: return (SIMD2(column, 0.10), SIMD2(width, 0.10))
        case .steel: return (SIMD2(column, 0), SIMD2(width / 2, 0.10))
        case .ceiling: return (SIMD2(column + width / 2, 0), SIMD2(width / 2, 0.10))
        }
    }

    /// A point of a region, a little inside its edge so that a neighbour's
    /// colour is not drawn in from across it.
    static func place(_ region: Region, _ s: Float, _ t: Float) -> SIMD2<Float> {
        let inset = SIMD2<Float>(repeating: 2.5 / 1024)
        return region.origin + inset + (region.size - inset * 2) * SIMD2(min(max(s, 0), 1), min(max(t, 0), 1))
    }

    // MARK: - Shapes

    /// Where a thing stands and which way it faces.
    public struct Frame: Sendable, Equatable {
        public var origin: SIMD3<Float>
        public var right: SIMD3<Float>, front: SIMD3<Float>, up: SIMD3<Float>
        public init(origin: SIMD3<Float>, right: SIMD3<Float>, front: SIMD3<Float>, up: SIMD3<Float> = SIMD3(0, 0, 1)) {
            self.origin = origin; self.right = right; self.front = front; self.up = up
        }
        public func point(_ p: SIMD3<Float>) -> SIMD3<Float> { origin + right * p.x + front * p.y + up * p.z }
        public func direction(_ d: SIMD3<Float>) -> SIMD3<Float> { right * d.x + front * d.y + up * d.z }
        /// The same place turned about its upright, anticlockwise from above.
        public func turned(_ angle: Float) -> Frame {
            let c = cos(angle), s = sin(angle)
            return Frame(origin: origin, right: right * c + front * s, front: front * c - right * s, up: up)
        }
        public func moved(_ by: SIMD3<Float>) -> Frame {
            Frame(origin: point(by), right: right, front: front, up: up)
        }
    }

    static func vertex(_ out: inout GeneratedGeometry, _ position: SIMD3<Float>, _ normal: SIMD3<Float>, _ uv: SIMD2<Float>) -> UInt32 {
        out.positions.append(position)
        let length = simd_length(normal)
        out.normals.append(length > 1e-6 ? normal / length : SIMD3(0, 0, 1))
        out.uv0.append(uv)
        return UInt32(out.positions.count - 1)
    }

    /// A triangle, wound to agree with its corners' normals.
    static func triangle(_ out: inout GeneratedGeometry, _ a: UInt32, _ b: UInt32, _ c: UInt32) {
        let pa = out.positions[Int(a)], pb = out.positions[Int(b)], pc = out.positions[Int(c)]
        let face = simd_cross(pb - pa, pc - pa)
        guard simd_length_squared(face) > 1e-14 else { return }
        let stored = out.normals[Int(a)] + out.normals[Int(b)] + out.normals[Int(c)]
        out.indices += simd_dot(face, stored) < 0 ? [a, c, b] : [a, b, c]
    }

    /// A flat face, its corners in order round it.
    static func quad(_ out: inout GeneratedGeometry, _ corners: [SIMD3<Float>], _ uvs: [SIMD2<Float>], normal: SIMD3<Float>) {
        let i = (0 ..< 4).map { vertex(&out, corners[$0], normal, uvs[$0]) }
        triangle(&out, i[0], i[1], i[2]); triangle(&out, i[0], i[2], i[3])
    }

    /// A box standing in a frame, from `low` to `high`, each face showing
    /// the whole of its region; a face with no region is left out. The
    /// front is the face toward the frame's front.
    static func box(_ out: inout GeneratedGeometry, in frame: Frame, low: SIMD3<Float>, high: SIMD3<Float>,
                    front: Region? = nil, back: Region? = nil, sides: Region? = nil, top: Region? = nil, bottom: Region? = nil) {
        func face(_ region: Region?, _ corners: [SIMD3<Float>], _ normal: SIMD3<Float>) {
            guard let region else { return }
            quad(&out, corners.map(frame.point),
                 [place(region, 0, 0), place(region, 1, 0), place(region, 1, 1), place(region, 0, 1)], normal: frame.direction(normal))
        }
        let l = low, h = high
        face(front, [SIMD3(l.x, h.y, l.z), SIMD3(h.x, h.y, l.z), SIMD3(h.x, h.y, h.z), SIMD3(l.x, h.y, h.z)], SIMD3(0, 1, 0))
        face(back, [SIMD3(h.x, l.y, l.z), SIMD3(l.x, l.y, l.z), SIMD3(l.x, l.y, h.z), SIMD3(h.x, l.y, h.z)], SIMD3(0, -1, 0))
        face(sides, [SIMD3(l.x, l.y, l.z), SIMD3(l.x, h.y, l.z), SIMD3(l.x, h.y, h.z), SIMD3(l.x, l.y, h.z)], SIMD3(-1, 0, 0))
        face(sides, [SIMD3(h.x, h.y, l.z), SIMD3(h.x, l.y, l.z), SIMD3(h.x, l.y, h.z), SIMD3(h.x, h.y, h.z)], SIMD3(1, 0, 0))
        face(top, [SIMD3(l.x, h.y, h.z), SIMD3(h.x, h.y, h.z), SIMD3(h.x, l.y, h.z), SIMD3(l.x, l.y, h.z)], SIMD3(0, 0, 1))
        face(bottom, [SIMD3(l.x, l.y, l.z), SIMD3(h.x, l.y, l.z), SIMD3(h.x, h.y, l.z), SIMD3(l.x, h.y, l.z)], SIMD3(0, 0, -1))
    }

    /// A tube through points, round or oval, mitred where it bends.
    ///
    /// `radii` are across and fore-and-aft at each point; `facing` is the
    /// way the middle of the region looks, so a suit's zip is at its front
    /// and the join in the sheet is behind. `along` is how far up the
    /// region each point is.
    static func tube(_ out: inout GeneratedGeometry, through points: [SIMD3<Float>], radii: [SIMD2<Float>], along: [Float],
                     facing: SIMD3<Float>, sides: Int, region: Region, capStart: Bool = false, capEnd: Bool = false) {
        guard points.count >= 2, radii.count == points.count, along.count == points.count, sides >= 3 else { return }
        var rings: [[UInt32]] = []
        for i in points.indices {
            let before = i > 0 ? simd_normalize(points[i] - points[i - 1]) : simd_normalize(points[1] - points[0])
            let after = i + 1 < points.count ? simd_normalize(points[i + 1] - points[i]) : before
            var axis = before + after
            axis = simd_length(axis) > 1e-4 ? simd_normalize(axis) : before
            var fore = facing - axis * simd_dot(facing, axis)
            if simd_length(fore) < 0.05 { fore = SIMD3(0, 0, 1) - axis * axis.z }
            if simd_length(fore) < 0.05 { fore = SIMD3(1, 0, 0) - axis * axis.x }
            fore = simd_normalize(fore)
            let across = simd_cross(fore, axis)
            // At a bend the ring lies in the plane between the two lengths
            // and is drawn out along the bend, or the tube is pinched there.
            var bend = after - before
            let stretch = min(1 / max(simd_dot(before, axis), 0.6), 1.6) - 1
            bend = simd_length(bend) > 1e-4 ? simd_normalize(bend) : .zero
            var ring: [UInt32] = []
            for k in 0 ... sides {
                let turn = Float(k) / Float(sides)
                let angle = 2 * Float.pi * (turn - 0.5) + .pi / 2
                var offset = across * (cos(angle) * radii[i].x) + fore * (sin(angle) * radii[i].y)
                offset += bend * (simd_dot(offset, bend) * stretch)
                let normal = across * (cos(angle) / max(radii[i].x, 1e-4)) + fore * (sin(angle) / max(radii[i].y, 1e-4))
                ring.append(vertex(&out, points[i] + offset, normal, place(region, turn, along[i])))
            }
            rings.append(ring)
        }
        for i in 0 ..< rings.count - 1 {
            for k in 0 ..< sides {
                triangle(&out, rings[i][k], rings[i][k + 1], rings[i + 1][k + 1])
                triangle(&out, rings[i][k], rings[i + 1][k + 1], rings[i + 1][k])
            }
        }
        func cap(_ ring: [UInt32], at index: Int, toward: SIMD3<Float>) {
            let centre = vertex(&out, points[index], toward, place(region, 0.5, along[index]))
            for k in 0 ..< sides {
                let a = vertex(&out, out.positions[Int(ring[k])], toward, out.uv0[Int(ring[k])])
                let b = vertex(&out, out.positions[Int(ring[k + 1])], toward, out.uv0[Int(ring[k + 1])])
                triangle(&out, centre, a, b)
            }
        }
        if capStart { cap(rings[0], at: 0, toward: simd_normalize(points[0] - points[1])) }
        if capEnd { cap(rings[rings.count - 1], at: points.count - 1, toward: simd_normalize(points[points.count - 1] - points[points.count - 2])) }
    }

    /// A ball, round or not: a helmet. The middle of its region faces the
    /// frame's front, the top of the region is its crown.
    static func ball(_ out: inout GeneratedGeometry, in frame: Frame, radii: SIMD3<Float>, around: Int, up rows: Int, region: Region) {
        var rings: [[UInt32]] = []
        for j in 0 ... rows {
            let v = Float(j) / Float(rows), tilt = (v - 0.5) * Float.pi
            var ring: [UInt32] = []
            for k in 0 ... around {
                let turn = Float(k) / Float(around), angle = 2 * Float.pi * (turn - 0.5) + .pi / 2
                let unit = SIMD3(cos(angle) * cos(tilt), sin(angle) * cos(tilt), sin(tilt))
                ring.append(vertex(&out, frame.point(unit * radii), frame.direction(unit / radii), place(region, turn, v)))
            }
            rings.append(ring)
        }
        for j in 0 ..< rows {
            for k in 0 ..< around {
                triangle(&out, rings[j][k], rings[j][k + 1], rings[j + 1][k + 1])
                triangle(&out, rings[j][k], rings[j + 1][k + 1], rings[j + 1][k])
            }
        }
    }

    /// An upright round thing built in bands: each band is the wall's
    /// region once round and once up, between two radii, and the top is a
    /// disc cut from its own region.
    static func turned(_ out: inout GeneratedGeometry, in frame: Frame, profile: [(height: Float, radius: Float, v: Float)],
                       sides: Int, wall: Region, top: Region?) {
        guard profile.count >= 2 else { return }
        func ring(_ step: (height: Float, radius: Float, v: Float), slope: Float) -> [UInt32] {
            (0 ... sides).map { k in
                let turn = Float(k) / Float(sides), angle = 2 * Float.pi * turn
                let outward = SIMD3(cos(angle), sin(angle), 0)
                return vertex(&out, frame.point(outward * step.radius + SIMD3(0, 0, step.height)),
                              frame.direction(outward + SIMD3(0, 0, slope)), place(wall, turn, step.v))
            }
        }
        for i in 0 ..< profile.count - 1 {
            let a = profile[i], b = profile[i + 1]
            // A band whose v runs backward starts the region again: its
            // two rings are its own.
            // A sliver between two things stacked is not drawn.
            if abs(b.height - a.height) < 0.02, abs(a.radius - b.radius) < 1e-4 { continue }
            let rise = b.height - a.height, slope = abs(rise) > 1e-4 ? (a.radius - b.radius) / rise : (a.radius > b.radius ? 4 : -4)
            let lower = ring(a, slope: slope), upper = ring(b, slope: slope)
            for k in 0 ..< sides {
                triangle(&out, lower[k], lower[k + 1], upper[k + 1])
                triangle(&out, lower[k], upper[k + 1], upper[k])
            }
        }
        guard let top, let last = profile.last, last.radius > 1e-3 else { return }
        let normal = frame.direction(SIMD3(0, 0, 1))
        let centre = vertex(&out, frame.point(SIMD3(0, 0, last.height)), normal, place(top, 0.5, 0.5))
        var rim: [UInt32] = []
        for k in 0 ... sides {
            let angle = 2 * Float.pi * Float(k) / Float(sides)
            rim.append(vertex(&out, frame.point(SIMD3(cos(angle) * last.radius, sin(angle) * last.radius, last.height)), normal,
                              place(top, 0.5 + cos(angle) * 0.5, 0.5 + sin(angle) * 0.5)))
        }
        for k in 0 ..< sides { triangle(&out, centre, rim[k], rim[k + 1]) }
    }

    // MARK: - The crew

    /// How a figure holds itself.
    public enum Pose: CaseIterable, Sendable {
        /// Arms at the sides.
        case standing
        /// Arms folded: watching.
        case folded
        /// Hands on hips.
        case akimbo
        /// Down on the heels, hands out to the work.
        case crouching
        /// Standing with both hands forward on a wheel gun.
        case ready
        /// On a high stool, forearms on the desk in front.
        case seated
    }

    /// A figure's joints, for one a metre eighty tall standing at the
    /// origin and facing +y. Of each pair the first is the side at -x.
    struct Joints {
        var pelvis = SIMD3<Float>(0, 0, 0.95), chest = SIMD3<Float>(0, 0, 1.30), neck = SIMD3<Float>(0, 0, 1.53)
        var head = SIMD3<Float>(0, 0.012, 1.69)
        var elbow = [SIMD3<Float>(-0.250, -0.02, 1.16), SIMD3<Float>(0.250, -0.02, 1.16)]
        var wrist = [SIMD3<Float>(-0.262, 0.05, 0.92), SIMD3<Float>(0.262, 0.05, 0.92)]
        var tip = [SIMD3<Float>(-0.252, 0.085, 0.82), SIMD3<Float>(0.252, 0.085, 0.82)]
        var knee = [SIMD3<Float>(-0.105, 0.015, 0.50), SIMD3<Float>(0.105, 0.015, 0.50)]
        var ankle = [SIMD3<Float>(-0.115, 0, 0.10), SIMD3<Float>(0.115, 0, 0.10)]
        /// How far each foot is turned out.
        var splay: Float = 0.16
    }

    static func joints(_ pose: Pose) -> Joints {
        var j = Joints()
        switch pose {
        case .standing: break
        case .folded:
            j.elbow = [SIMD3(-0.238, 0.05, 1.165), SIMD3(0.238, 0.05, 1.165)]
            j.wrist = [SIMD3(0.05, 0.215, 1.215), SIMD3(-0.03, 0.235, 1.165)]
            j.tip = [SIMD3(0.15, 0.205, 1.235), SIMD3(-0.13, 0.225, 1.185)]
        case .akimbo:
            j.elbow = [SIMD3(-0.365, -0.06, 1.205), SIMD3(0.365, -0.06, 1.205)]
            j.wrist = [SIMD3(-0.215, 0.02, 1.03), SIMD3(0.215, 0.02, 1.03)]
            j.tip = [SIMD3(-0.175, 0.085, 0.985), SIMD3(0.175, 0.085, 0.985)]
            j.ankle = [SIMD3(-0.15, 0, 0.10), SIMD3(0.15, 0, 0.10)]
            j.knee = [SIMD3(-0.125, 0.015, 0.50), SIMD3(0.125, 0.015, 0.50)]
        case .crouching:
            j.pelvis = SIMD3(0, -0.20, 0.42); j.chest = SIMD3(0, 0.0, 0.74); j.neck = SIMD3(0, 0.10, 0.94)
            j.head = SIMD3(0, 0.17, 1.09)
            j.knee = [SIMD3(-0.19, 0.25, 0.50), SIMD3(0.19, 0.25, 0.50)]
            j.ankle = [SIMD3(-0.15, 0.02, 0.10), SIMD3(0.15, 0.02, 0.10)]
            j.elbow = [SIMD3(-0.235, 0.30, 0.67), SIMD3(0.235, 0.30, 0.67)]
            j.wrist = [SIMD3(-0.15, 0.53, 0.60), SIMD3(0.15, 0.53, 0.60)]
            j.tip = [SIMD3(-0.12, 0.62, 0.57), SIMD3(0.12, 0.62, 0.57)]
            j.splay = 0.3
        case .ready:
            j.elbow = [SIMD3(-0.245, 0.03, 1.15), SIMD3(0.245, 0.03, 1.15)]
            j.wrist = [SIMD3(-0.10, 0.27, 1.06), SIMD3(0.10, 0.27, 1.06)]
            j.tip = [SIMD3(-0.055, 0.355, 1.05), SIMD3(0.055, 0.355, 1.05)]
            j.ankle = [SIMD3(-0.14, -0.04, 0.10), SIMD3(0.14, 0.06, 0.10)]
            j.knee = [SIMD3(-0.12, -0.005, 0.50), SIMD3(0.12, 0.055, 0.50)]
        case .seated:
            // The seat is seventy-two centimetres up; the feet are on its rail.
            j.pelvis = SIMD3(0, -0.02, 0.86); j.chest = SIMD3(0, 0.04, 1.20); j.neck = SIMD3(0, 0.08, 1.42)
            j.head = SIMD3(0, 0.105, 1.58)
            j.knee = [SIMD3(-0.14, 0.40, 0.84), SIMD3(0.14, 0.40, 0.84)]
            j.ankle = [SIMD3(-0.13, 0.36, 0.42), SIMD3(0.13, 0.36, 0.42)]
            j.elbow = [SIMD3(-0.25, 0.21, 1.07), SIMD3(0.25, 0.21, 1.07)]
            j.wrist = [SIMD3(-0.15, 0.45, 1.03), SIMD3(0.15, 0.45, 1.03)]
            j.tip = [SIMD3(-0.11, 0.55, 1.03), SIMD3(0.11, 0.55, 1.03)]
            j.splay = 0.05
        }
        return j
    }

    /// One of the crew, feet at the frame's origin, facing its front.
    /// `height` is in metres; `look` turns the helmet, in radians.
    public static func figure(_ out: inout GeneratedGeometry, in frame: Frame, pose: Pose, colourway: Int,
                              height: Float = 1.8, look: Float = 0) {
        let scale = height / 1.8
        let j = joints(pose)
        func world(_ p: SIMD3<Float>) -> SIMD3<Float> { frame.point(p * scale) }
        let fore = frame.front
        // The suit, from the fork to the collar. Overalls are cut loose.
        let spine = simd_normalize(j.chest - j.pelvis), upper = simd_normalize(j.neck - j.chest)
        let shoulders = j.chest + (j.neck - j.chest) * 0.72
        let suit = crew(.suit, colourway: colourway)
        let lean = SIMD3<Float>(0, spine.z, -spine.y)
        tube(&out, through: [j.pelvis - spine * 0.11, j.pelvis, j.pelvis + (j.chest - j.pelvis) * 0.45, j.chest, shoulders,
                             j.neck, j.neck + upper * 0.05].map(world),
             radii: [SIMD2(0.095, 0.090), SIMD2(0.180, 0.130), SIMD2(0.165, 0.120), SIMD2(0.198, 0.135), SIMD2(0.185, 0.110),
                     SIMD2(0.070, 0.070), SIMD2(0.060, 0.062)].map { $0 * scale },
             along: [0.0, 0.14, 0.38, 0.68, 0.90, 0.97, 1.0], facing: frame.direction(lean), sides: 10, region: suit, capStart: true)
        // The helmet.
        let helmet = Frame(origin: world(j.head), right: frame.right, front: fore, up: frame.up).turned(look)
        ball(&out, in: helmet, radii: SIMD3(0.132, 0.152, 0.146) * scale, around: 10, up: 6, region: crew(.helmet, colourway: colourway))
        // Arms and legs, each side.
        let sleeve = crew(.sleeve, colourway: colourway), leg = crew(.leg, colourway: colourway)
        for side in 0 ..< 2 {
            let sign: Float = side == 0 ? -1 : 1
            let shoulder = shoulders + SIMD3(sign * 0.205, 0, -0.01)
            let wrist = j.wrist[side], tip = j.tip[side]
            // The shoulder is rounded over: the sleeve starts small, inside the suit.
            tube(&out, through: [shoulder + SIMD3(-sign * 0.045, 0, 0.035), shoulder, j.elbow[side], wrist, wrist + (tip - wrist) * 0.55, tip].map(world),
                 radii: [0.034, 0.072, 0.058, 0.047, 0.050, 0.034].map { SIMD2(repeating: $0 * scale) },
                 along: [1.0, 0.96, 0.62, glove, glove * 0.45, 0.02], facing: fore, sides: 6, region: sleeve, capEnd: true)
            let hip = j.pelvis + SIMD3(sign * 0.095, 0, -0.04)
            tube(&out, through: [hip, j.knee[side], j.ankle[side]].map(world),
                 radii: [0.102, 0.074, 0.062].map { SIMD2(repeating: $0 * scale) },
                 along: [1.0, 0.60, boot], facing: fore, sides: 6, region: leg)
            // The boot, under the ankle and turned out: on the ground, or
            // wherever a seated figure's foot is.
            let ankle = j.ankle[side]
            let foot = Frame(origin: world(SIMD3(ankle.x, ankle.y, ankle.z - 0.10)), right: frame.right, front: fore, up: frame.up).turned(-sign * j.splay)
            let sole: Region = (leg.origin, SIMD2(leg.size.x, leg.size.y * boot * 0.9))
            box(&out, in: foot, low: SIMD3(-0.052, -0.085, 0) * scale, high: SIMD3(0.052, 0.185, 0.105) * scale,
                front: sole, back: sole, sides: sole, top: sole)
        }
        if pose == .ready {
            // The wheel gun in its hands: a body and a socket.
            let gun = Frame(origin: world(SIMD3(0, 0.36, 1.03)), right: frame.right, front: fore, up: frame.up)
            let steel = kitRegionOnCrewSheet(colourway)
            box(&out, in: gun, low: SIMD3(-0.045, -0.06, -0.10), high: SIMD3(0.045, 0.16, 0.05), front: steel, back: steel, sides: steel, top: steel, bottom: steel)
        }
    }

    /// The dark of a glove, for the gun a figure holds: it is drawn with
    /// the crew, so it is of the crew's sheet.
    static func kitRegionOnCrewSheet(_ colourway: Int) -> Region {
        let sleeve = crew(.sleeve, colourway: colourway)
        return (sleeve.origin + SIMD2(0, sleeve.size.y * 0.03), SIMD2(sleeve.size.x, sleeve.size.y * glove * 0.5))
    }

    // MARK: - The kit

    /// Tyres lying in a stack, bare or in their blankets.
    public static func tyreStack(_ out: inout GeneratedGeometry, in frame: Frame, count: Int, blanketed: Bool,
                                 radius: Float = 0.33, width: Float = 0.31) {
        let wall = kitCell(blanketed ? "blanket" : "tyre")
        var profile: [(height: Float, radius: Float, v: Float)] = []
        for k in 0 ..< max(count, 1) {
            let foot = Float(k) * width
            // A tyre's shoulders are round; a blanket's are rounder.
            let shoulder: Float = blanketed ? 0.90 : 0.87
            profile.append((foot + 0.005, radius * shoulder, 0.0))
            profile.append((foot + width * 0.2, radius, 0.2))
            profile.append((foot + width * 0.8, radius, 0.8))
            profile.append((foot + width - 0.005, radius * shoulder, 1.0))
        }
        turned(&out, in: frame, profile: profile, sides: 10, wall: wall, top: kitCell(blanketed ? "blanket" : "tyre-top"))
    }

    /// A roller cabinet: drawers to the front, a mat on top.
    public static func cabinet(_ out: inout GeneratedGeometry, in frame: Frame, width: Float = 0.76, depth: Float = 0.46, height: Float = 0.98) {
        let panel = kitCell("panel"), steel = kitCell("steel")
        // Its castors are a dark plinth, set in.
        box(&out, in: frame, low: SIMD3(-width / 2 + 0.04, -depth / 2 + 0.04, 0), high: SIMD3(width / 2 - 0.04, depth / 2 - 0.04, 0.10),
            front: steel, back: steel, sides: steel)
        box(&out, in: frame, low: SIMD3(-width / 2, -depth / 2, 0.10), high: SIMD3(width / 2, depth / 2, height),
            front: kitCell("drawers"), back: panel, sides: panel, top: kitCell("mat"))
    }

    /// A run of cabinets under one top, with what stands on it: cases, and
    /// a screen on its stand.
    public static func bench(_ out: inout GeneratedGeometry, in frame: Frame, units: Int, seed: Int,
                             unit: Float = 0.9, depth: Float = 0.6, height: Float = 0.92) {
        let length = Float(max(units, 1)) * unit, panel = kitCell("panel"), top = kitCell("worktop")
        for k in 0 ..< max(units, 1) {
            let x = -length / 2 + Float(k) * unit
            box(&out, in: frame, low: SIMD3(x, -depth / 2, 0.08), high: SIMD3(x + unit, depth / 2, height - 0.04), front: kitCell("drawers"))
        }
        box(&out, in: frame, low: SIMD3(-length / 2, -depth / 2, 0), high: SIMD3(length / 2, depth / 2, height - 0.04), sides: panel)
        let steel = kitCell("steel")
        box(&out, in: frame, low: SIMD3(-length / 2 + 0.03, -depth / 2 + 0.05, 0), high: SIMD3(length / 2 - 0.03, depth / 2 - 0.05, 0.08), front: steel)
        // The top is one region to a unit, so its boards are not drawn out.
        for k in 0 ..< max(units, 1) {
            let x = -length / 2 + Float(k) * unit
            box(&out, in: frame, low: SIMD3(x - (k == 0 ? 0.02 : 0), -depth / 2 - 0.02, height - 0.04),
                high: SIMD3(x + unit + (k == units - 1 ? 0.02 : 0), depth / 2 + 0.02, height),
                front: (top.origin, SIMD2(top.size.x, top.size.y * 0.06)), sides: k == 0 || k == units - 1 ? (top.origin, top.size * 0.06) : nil, top: top)
        }
        // Cases on it, and a screen.
        let cases = kitCell("case"), screen = kitCell("screen")
        var x = -length / 2 + 0.12
        var k = 0
        while x + 0.5 < length / 2 - 0.75 {
            let wide = 0.42 + chance(seed, 31 + k) * 0.18, tall = 0.16 + chance(seed, 37 + k) * 0.16
            box(&out, in: frame.moved(SIMD3(x + wide / 2, -0.03, height)).turned((chance(seed, 41 + k) - 0.5) * 0.3),
                low: SIMD3(-wide / 2, -0.2, 0), high: SIMD3(wide / 2, 0.2, tall), front: cases, back: cases, sides: cases, top: cases)
            x += wide + 0.10 + chance(seed, 43 + k) * 0.25
            k += 1
        }
        let at = frame.moved(SIMD3(length / 2 - 0.42, -0.10, height))
        box(&out, in: at, low: SIMD3(-0.03, -0.03, 0), high: SIMD3(0.03, 0.03, 0.16), front: steel, sides: steel)
        box(&out, in: at, low: SIMD3(-0.30, -0.025, 0.14), high: SIMD3(0.30, 0.025, 0.52), front: screen, back: cases, sides: cases, top: cases)
    }

    /// A gas bottle: the cylinder, its shoulder and the cap over its valve.
    public static func bottle(_ out: inout GeneratedGeometry, in frame: Frame, radius: Float = 0.115, height: Float = 1.45) {
        let body = height - 0.24
        turned(&out, in: frame, profile: [(0, radius, 0), (body, radius, 0.78), (body + 0.10, radius * 0.72, 0.87),
                                          (body + 0.15, radius * 0.42, 0.91), (height, radius * 0.42, 1.0)],
               sides: 8, wall: kitCell("bottle"), top: (kitCell("bottle").origin + SIMD2(0, 0.24), SIMD2(0.02, 0.008)))
    }

    /// A fuel drum, two hundred litres, on end.
    public static func drum(_ out: inout GeneratedGeometry, in frame: Frame, radius: Float = 0.29, height: Float = 0.88) {
        turned(&out, in: frame, profile: [(0, radius, 0), (height, radius, 1)], sides: 12, wall: kitCell("drum"), top: kitCell("drum-top"))
    }

    /// An extinguisher standing on the floor.
    public static func extinguisher(_ out: inout GeneratedGeometry, in frame: Frame, radius: Float = 0.08, height: Float = 0.56) {
        let wall = kitCell("extinguisher")
        turned(&out, in: frame, profile: [(0, radius, 0), (height * 0.74, radius, 0.74), (height * 0.82, radius * 0.45, 0.82),
                                          (height, radius * 0.45, 1.0)],
               sides: 6, wall: wall, top: (wall.origin + SIMD2(0.1, 0.235), SIMD2(0.02, 0.008)))
    }

    /// A lever jack lying ready: its wheels, its beam and its handle.
    public static func jack(_ out: inout GeneratedGeometry, in frame: Frame) {
        let paint = kitCell("jack"), steel = kitCell("steel")
        let strip: Region = (paint.origin, SIMD2(paint.size.x, paint.size.y * 0.5))
        for sign: Float in [-1, 1] {
            // A wheel: a drum on its side.
            let wheel = Frame(origin: frame.point(SIMD3(sign * 0.21, 0, 0.09)), right: frame.front, front: frame.up, up: frame.right * sign)
            turned(&out, in: wheel, profile: [(0, 0.09, 0), (0.05, 0.09, 1)], sides: 8, wall: steel, top: steel)
        }
        box(&out, in: frame, low: SIMD3(-0.20, -0.04, 0.06), high: SIMD3(0.20, 0.04, 0.12), front: strip, back: strip, top: strip)
        // The beam: forward to the lifting pad, back and up to the handle.
        tube(&out, through: [frame.point(SIMD3(0, 0.34, 0.06)), frame.point(SIMD3(0, 0, 0.10)), frame.point(SIMD3(0, -1.05, 0.78))],
             radii: [SIMD2(0.028, 0.028), SIMD2(0.028, 0.028), SIMD2(0.022, 0.022)], along: [0.55, 0.7, 1.0],
             facing: frame.up, sides: 5, region: paint, capStart: true, capEnd: true)
        tube(&out, through: [frame.point(SIMD3(-0.24, -1.05, 0.78)), frame.point(SIMD3(0.24, -1.05, 0.78))],
             radii: [SIMD2(0.02, 0.02), SIMD2(0.02, 0.02)], along: [0.1, 0.9], facing: frame.up, sides: 5, region: steel, capStart: true, capEnd: true)
        box(&out, in: frame, low: SIMD3(-0.16, 0.30, 0.04), high: SIMD3(0.16, 0.40, 0.09), front: steel, back: steel, sides: steel, top: steel)
    }

    // MARK: - The timing stand

    /// How long a timing stand is along the wall, and how much of the wall
    /// it and its roof take up: the fence along the wall leaves that open.
    public static let standLength: Float = 4.0, standWindow: Float = 5.0

    /// A team's stand at the pit wall: a platform against the lane side of
    /// the wall, a desk over the wall's top with a row of screens on it, a
    /// roof on four posts, a rail to the lane, steps at one end, and three
    /// of the crew at the desk.
    ///
    /// The frame is at the foot of the wall's lane face in the middle of
    /// the stand, `right` along the wall and `front` out into the lane.
    /// The platform is high enough that somebody on a stool sees over the
    /// wall; the back of the desk, in the team's colours, faces the track.
    public static func timingStand(structure out: inout GeneratedGeometry, crew: inout GeneratedGeometry, in frame: Frame,
                                   colourway: Int, seed: Int, wallHeight: Float, wallThickness: Float, manned: Bool = true) {
        let half = standLength / 2, depth: Float = 1.5, floor: Float = 0.45
        let desk = floor + 0.98, roof: Float = max(floor + 2.30, wallHeight + 1.6)
        let steel = stand(.steel, colourway: colourway), skirt = stand(.skirt, colourway: colourway)
        let plate = stand(.plate, colourway: colourway), fascia = stand(.fascia, colourway: colourway)
        let back = -max(wallThickness, 0.2)
        // The platform, and the steps up to it at the far end.
        box(&out, in: frame, low: SIMD3(-half, 0, 0), high: SIMD3(half, depth, floor), front: skirt, sides: skirt, top: plate)
        box(&out, in: frame, low: SIMD3(half, 0.25, 0), high: SIMD3(half + 0.32, 1.25, floor * 0.5), front: steel, back: steel, sides: steel, top: plate)
        // The desk stands over the wall's top; its back is a board in the
        // team's colours to the track, its top is the desk, and on it the
        // screens face the crew.
        box(&out, in: frame, low: SIMD3(-half + 0.15, back + 0.02, max(wallHeight, floor)), high: SIMD3(half - 0.15, 0.16, desk),
            front: steel, back: skirt, sides: steel, top: stand(.desk, colourway: colourway))
        // Their backs, to the track, are their dark casings: the frame's
        // own strip of the screens' part.
        let screens = stand(.screens, colourway: colourway)
        let casing: Region = (screens.origin, SIMD2(screens.size.x, screens.size.y * 0.07))
        box(&out, in: frame, low: SIMD3(-half + 0.35, back + 0.06, desk + 0.08), high: SIMD3(half - 0.35, back + 0.16, desk + 0.52),
            front: screens, back: casing, sides: casing, top: casing)
        // Four posts and the roof on them, a board round its edge.
        for x in [-half + 0.05, half - 0.05] {
            box(&out, in: frame, low: SIMD3(x - 0.035, back + 0.03, max(wallHeight, floor)), high: SIMD3(x + 0.035, back + 0.10, roof),
                front: steel, back: steel, sides: steel)
            box(&out, in: frame, low: SIMD3(x - 0.035, depth - 0.10, floor), high: SIMD3(x + 0.035, depth - 0.03, roof),
                front: steel, back: steel, sides: steel)
        }
        box(&out, in: frame, low: SIMD3(-half - 0.25, back - 0.45, roof), high: SIMD3(half + 0.25, depth + 0.35, roof + 0.22),
            front: fascia, back: fascia, sides: fascia, top: stand(.roof, colourway: colourway), bottom: stand(.ceiling, colourway: colourway))
        // A rail to the lane and across the closed end, at the hand and
        // at the knee.
        for height in [floor + 1.0, floor + 0.52] {
            let a = SIMD3(-half + 0.05, depth - 0.065, height), b = SIMD3(half - 0.05, depth - 0.065, height)
            let c = SIMD3(-half + 0.05, 0.05, height)
            tube(&out, through: [frame.point(b), frame.point(a), frame.point(c)],
                 radii: Array(repeating: SIMD2(0.022, 0.022), count: 3), along: [0.1, 0.6, 0.9], facing: frame.up, sides: 5, region: steel)
        }
        // Three stools, and who sits on them: each at a screen, facing
        // the track. One of the three, sometimes, is on his feet behind.
        for (k, x) in [Float(-1.15), 0, 1.15].enumerated() {
            let seatAt = frame.moved(SIMD3(x, 0.62, floor))
            turned(&out, in: seatAt, profile: [(0, 0.03, 0.1), (0.68, 0.03, 0.7), (0.68, 0.17, 0.75), (0.74, 0.17, 0.9)], sides: 6, wall: steel, top: steel)
            guard manned else { continue }
            let stands = k == (seed % 3 + 3) % 3 && chance(seed, 300) < 0.5
            let place = stands ? frame.moved(SIMD3(x, 1.05, floor)) : seatAt
            figure(&crew, in: place.turned(.pi + (chance(seed, 310 + k) - 0.5) * 0.2), pose: stands ? .folded : .seated, colourway: colourway,
                   height: 1.70 + chance(seed, 320 + k) * 0.16, look: (chance(seed, 330 + k) - 0.5) * 0.7)
        }
    }

    // MARK: - A garage's contents

    /// A number from 0 to 1 that is the same for the same garage and purpose.
    static func chance(_ seed: Int, _ purpose: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: seed &* 73_856_093) ^ UInt32(truncatingIfNeeded: purpose &* 19_349_663)
        h ^= h >> 16; h = h &* 0x7feb_352d; h ^= h >> 15; h = h &* 0x846c_a68b; h ^= h >> 16
        return Float(h & 0xFFFF) / 65_535
    }

    /// The team a garage is: the first three garages the first team's, in
    /// its colours, the next three the next's.
    public static func colourway(number: Int) -> Int { (number / 3) % colourways }

    /// What one garage holds: its crew and its kit, each on its own sheet.
    public struct Contents: Sendable, Equatable {
        public var crew = GeneratedGeometry(), kit = GeneratedGeometry()
        /// The garage's timing stand at the pit wall, where there is one:
        /// its structure, on the stands' sheet. Those who sit at it are
        /// with the crew.
        public var stand = GeneratedGeometry()
        public var isEmpty: Bool { crew.isEmpty && kit.isEmpty && stand.isEmpty }
    }

    /// The room a garage's things stand in, in the garage's own front
    /// frame: metres along the front from its left end, and back from the
    /// face of its piers (negative is inside).
    public struct Room: Sendable, Equatable {
        /// The clear floor: from `left` to `right` along, `front` (the
        /// door line) back to `back`.
        public var left: Float, right: Float, front: Float, back: Float
        /// The bays' clear openings, left to right, and which are open.
        public var bays: [ClosedRange<Float>]
        public var open: [Int]
        /// The floor rises to the back as this slope, from this height at the door.
        public var rise: Float, sill: Float
        public init(left: Float, right: Float, front: Float, back: Float, bays: [ClosedRange<Float>], open: [Int], rise: Float, sill: Float) {
            self.left = left; self.right = right; self.front = front; self.back = back
            self.bays = bays; self.open = open; self.rise = rise; self.sill = sill
        }
        /// The floor's height where something stands.
        public func floor(_ out: Float) -> Float { sill + max(front - out, 0) * rise }
    }

    /// Furnishes a garage that is in use, with all its doors up.
    ///
    /// The middle bay is the car's and is kept clear but for the jack and
    /// the crew waiting in its doorway. The tyres are to one side and the
    /// bench to the other, and which side is which changes from garage to
    /// garage, with the team's colours.
    public static func furnish(_ room: Room, in frame: Frame, number: Int, crew: Bool = true) -> Contents {
        var contents = Contents()
        guard !room.bays.isEmpty, !room.open.isEmpty else { return contents }
        let colourway = colourway(number: number)
        /// A frame on the floor at a place in the room, facing the lane.
        func stand(_ along: Float, _ out: Float, depth: Float = 0, turn: Float = 0) -> Frame {
            // On the floor's lowest edge under it: the back sinks in a little.
            frame.moved(SIMD3(along, out, room.floor(out + depth / 2))).turned(turn)
        }
        func person(_ along: Float, _ out: Float, _ pose: Pose, turn: Float, purpose: Int) {
            guard crew else { return }
            figure(&contents.crew, in: stand(along, out, turn: turn + (chance(number, purpose) - 0.5) * 0.5), pose: pose, colourway: colourway,
                   height: 1.70 + chance(number, purpose + 1) * 0.18, look: (chance(number, purpose + 2) - 0.5) * 0.9)
        }
        let flipped = chance(number, 1) < 0.5
        let all = room.open.count == room.bays.count && room.bays.count >= 2
        guard all else {
            // One door part raised: a little of the kit under it, and
            // sometimes somebody.
            let bay = room.bays[room.open[0]], middle = (bay.lowerBound + bay.upperBound) / 2
            let side: Float = flipped ? -1 : 1
            tyreStack(&contents.kit, in: stand(middle + side * 1.2, room.front - 1.3), count: 4, blanketed: chance(number, 3) < 0.5)
            tyreStack(&contents.kit, in: stand(middle + side * 1.25, room.front - 2.05), count: 3, blanketed: false)
            cabinet(&contents.kit, in: stand(middle - side * 1.3, room.front - 1.5, depth: 0.46, turn: side * 0.35))
            extinguisher(&contents.kit, in: stand(bay.lowerBound + 0.22, room.front - 0.3))
            if chance(number, 5) < 0.6 { person(middle - side * 0.2, room.front - 1.0, chance(number, 6) < 0.5 ? .folded : .standing, turn: 0, purpose: 50) }
            return contents
        }
        // Three bays and more: the tyres to one side of the car's bay and
        // the bench to the other. Two: the car in one, and tyres at the
        // front of the other with the bench behind them.
        let three = room.bays.count >= 3
        let tyres = room.bays[flipped ? room.bays.count - 1 : 0]
        let work = three ? room.bays[flipped ? 0 : room.bays.count - 1] : tyres
        let car = three ? room.bays[room.bays.count / 2] : room.bays[flipped ? 0 : 1]
        // Toward the car's bay from the tyres.
        let inward: Float = flipped ? -1 : 1
        let tyreMiddle = (tyres.lowerBound + tyres.upperBound) / 2, workMiddle = (work.lowerBound + work.upperBound) / 2
        let carMiddle = (car.lowerBound + car.upperBound) / 2
        // Toward the garage's end wall from the working bay.
        let outward: Float = workMiddle < carMiddle ? -1 : 1

        // Tyres: two rows of stacks inside the door, the sets for the next
        // stop in their blankets at the front.
        for row in 0 ..< 2 {
            for column in 0 ..< 3 {
                let index = row * 3 + column
                guard chance(number, 100 + index) < 0.85 else { continue }
                let along = tyreMiddle + (Float(column) - 1) * 0.78 + (chance(number, 110 + index) - 0.5) * 0.08
                let out = room.front - 1.05 - Float(row) * 0.80 + (chance(number, 120 + index) - 0.5) * 0.08
                tyreStack(&contents.kit, in: stand(along, out, depth: 0.66, turn: chance(number, 130 + index) * 6),
                          count: row == 0 ? 4 : 3 + Int(chance(number, 140 + index) * 2), blanketed: row == 0)
            }
        }
        // More against the back wall, bare, where the bench is not.
        if three {
            for column in 0 ..< 4 where chance(number, 150 + column) < 0.7 {
                tyreStack(&contents.kit, in: stand(tyreMiddle + (Float(column) - 1.5) * 0.74, room.back + 0.5, depth: 0.66, turn: chance(number, 160 + column) * 6),
                          count: 4, blanketed: false)
            }
        }
        // The bench along the back of the working bay, and the cabinet out
        // on the floor at the car's side of it.
        bench(&contents.kit, in: stand(workMiddle, room.back + 0.34, depth: 0.6), units: three ? 4 : 3, seed: number)
        let cabinetAlong = (outward > 0 ? work.lowerBound : work.upperBound) + outward * 0.75, cabinetOut = room.front - (three ? 2.4 : 2.7)
        cabinet(&contents.kit, in: stand(cabinetAlong, cabinetOut, depth: 0.46, turn: (chance(number, 7) - 0.5) * 0.5))
        // Gas for the guns, inside the outer pier of the working side; fuel
        // beside it, or behind the tyres where they share the bay.
        let corner = outward > 0 ? work.upperBound : work.lowerBound
        for k in 0 ..< 2 {
            bottle(&contents.kit, in: stand(corner - outward * (0.18 + Float(k) * 0.26), room.front - 0.62, depth: 0.23))
        }
        if three {
            drum(&contents.kit, in: stand(workMiddle + outward * 0.5, room.front - 1.15, depth: 0.58))
            if chance(number, 8) < 0.6 { drum(&contents.kit, in: stand(workMiddle + outward * 1.15, room.front - 1.3, depth: 0.58)) }
        } else {
            drum(&contents.kit, in: stand(workMiddle + outward * 1.75, room.front - 3.0, depth: 0.58))
        }
        // An extinguisher inside each pier of the car's bay, and the jack
        // lying ready at one side of it.
        extinguisher(&contents.kit, in: stand(car.lowerBound + 0.2, room.front - 0.28))
        extinguisher(&contents.kit, in: stand(car.upperBound - 0.2, room.front - 0.28))
        jack(&contents.kit, in: stand(carMiddle - inward * 1.55, room.front - 1.0, turn: -inward * 0.25))

        // The crew. Two wait in the car's doorway; one is down at the
        // tyres; one stands ready with a gun; one is at the cabinet with
        // his back to the lane; one more, sometimes, by the bench.
        person(carMiddle + inward * 1.25, room.front - 0.75, .folded, turn: 0, purpose: 200)
        person(carMiddle + inward * 0.35, room.front - 1.35, .akimbo, turn: 0.1 * inward, purpose: 210)
        person(tyreMiddle + inward * 0.1, room.front - 0.42, .crouching, turn: .pi, purpose: 220)
        person(carMiddle - inward * 0.9, room.front - 0.55, .ready, turn: 0, purpose: 230)
        if three {
            person(cabinetAlong + outward * 0.85, cabinetOut + 0.2, .standing, turn: .pi * (1 + outward * 0.3), purpose: 240)
        }
        if !three || chance(number, 9) < 0.6 { person(workMiddle - outward * 0.6, room.back + 1.2, .standing, turn: .pi, purpose: 250) }
        return contents
    }
}
