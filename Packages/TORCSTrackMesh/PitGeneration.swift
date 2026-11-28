// SPDX-License-Identifier: GPL-2.0-only
import Foundation
import simd
import TORCSTrack

/// Pit garages along the pit lane, from the track's pit model.
///
/// The physics model already places every stall — `TrackPits.positions` is
/// parity-verified against the original — so the buildings go where the
/// cars stop. Each stall gets one garage, a stall long, against the pit
/// lane's outer edge. The original circuits have no pit buildings at all.
///
/// A garage was a box: one door the whole length of the stall, fifteen
/// metres of it, brick above and round it. It is now built as one is: its
/// front divided into bays about five metres wide, a blockwork pier between
/// each, a roller door set back between the piers, a band over the doors
/// with the garage's number on a plate, and a roof that comes out over the
/// lane and shades them.
///
/// Of every three garages one is in use: its doors are up, it is one room
/// behind them with its lights on, and its crew and their kit are in it
/// (`PitFurnishing`). The next has one door part raised and a little under
/// it; the third is shut. A garage runs with its lane: where the lane
/// climbs along a stall, the garage's floor, its doors, its band and its
/// roof climb with it, and what is upright stays upright.
public enum PitGeneration {
    public struct Parameters: Sendable, Equatable {
        /// Metres the garage extends away from the lane.
        public var depth: Float = 7
        public var height: Float = 4.2
        /// Height of the roller doors; the band over them is the rest.
        public var doorHeight: Float = 3.2
        /// Gap between neighbouring garages' footprints, in metres. The
        /// front's end piers, its band and its roof run on across it.
        public var gap: Float = 0.3
        /// The width a bay is made as near to as divides the front evenly.
        public var bay: Float = 5
        /// Width of the pier between two doors.
        public var pier: Float = 0.6
        /// How far the doors stand back from the face of the piers.
        public var recess: Float = 0.25
        /// How far the roof comes out over the lane, and how thick it is.
        public var overhang: Float = 1.2
        public var roofThickness: Float = 0.2
        /// A number plate's width and height: one figure to a plate.
        public var plate: SIMD2<Float> = SIMD2(0.45, 0.6)
        /// Of every this many garages one is in use, with all its doors up
        /// and its crew in it, and the next has one door part raised; none
        /// of either if zero.
        public var openEvery: Int = 3
        /// How far up its opening a part-raised door's foot is, 0 to 1,
        /// and the foot of a door that is up.
        public var raised: Float = 0.6
        public var lifted: Float = 0.9
        /// How thick the building's walls are taken to be round a room.
        public var wall: Float = 0.12
        /// A ceiling light's length and width, and how far below the
        /// ceiling its face hangs.
        public var lamp: SIMD2<Float> = SIMD2(1.5, 0.16)
        public var lampDrop: Float = 0.07
        /// A pit wall takes timing stands and a fence if it is a wall of
        /// about a man's waist: not a kerb, and not a fence already.
        public var pitWallHeights: ClosedRange<Float> = 0.6 ... 1.3
        /// The debris fence along the top of the pit wall: how high it
        /// stands above the wall and how far it is from post to post.
        public var fenceHeight: Float = 1.5
        public var fencePanel: Float = 3
        /// How deep the room behind a raised door is drawn, and how much
        /// its floor rises to the back, as a slope.
        /// How far below its floor a garage's walls go on down.
        public var footing: Float = 0.6
        public var room: Float = 4.5
        public var floorRise: Float = 0.08
        public init() {}
    }

    /// The groups a garage's geometry is made in, in the order `garages`
    /// returns them: the renderer binds a generated set to each by name.
    public static let materials = ["blockwork", "roller-door", "fascia", "numbers", "roofing", "interior", "floor", "lamps"]

    /// How a garage stands: shut, with one door part raised, or in use,
    /// with all its doors up and its crew inside.
    public enum Use: Sendable, Equatable {
        case shut
        case ajar(bay: Int)
        case manned
    }

    /// Of every `openEvery` garages the first is in use and the second has
    /// a door part raised, not the same bay each time; the rest are shut.
    /// The first garage of the row is the first car's, and is in use.
    public static func use(number: Int, bays: Int, parameters: Parameters = .init()) -> Use {
        guard parameters.openEvery > 0, bays > 0 else { return .shut }
        let place = ((number - 1) % parameters.openEvery + parameters.openEvery) % parameters.openEvery
        if place == 0 { return .manned }
        if place == 1, parameters.openEvery > 2 { return .ajar(bay: (number / parameters.openEvery) % bays) }
        return .shut
    }

    /// The bay of a garage whose door is part raised, or nil if it has none.
    public static func raisedBay(number: Int, bays: Int, parameters: Parameters = .init()) -> Int? {
        if case .ajar(let bay) = use(number: number, bays: bays, parameters: parameters) { return bay }
        return nil
    }

    /// How many bays a front this long is divided into.
    public static func bays(length: Float, parameters: Parameters = .init()) -> Int {
        max(1, Int((length / max(parameters.bay, 0.5)).rounded()))
    }

    public struct Garage: Sendable, Equatable {
        /// The four floor corners: lane-side left, lane-side right, back
        /// right, back left, in world space.
        public var floor: [SIMD3<Float>]
        /// How far round the lap the middle of its stall is, where it
        /// stands at a stall.
        public var distance: Float?
        public init(floor: [SIMD3<Float>], distance: Float? = nil) { self.floor = floor; self.distance = distance }
    }

    /// Material name → geometry, as the road generator groups its output.
    public static func garages(_ geometry: TrackGeometry, pits: TrackPits,
                               parameters: Parameters = .init()) -> [(material: String, geometry: GeneratedGeometry)] {
        guard pits.type != .none, pits.side != nil, pits.stallLength > 0 else { return [] }
        var groups = [GeneratedGeometry](repeating: GeneratedGeometry(), count: materials.count)
        for (index, garage) in footprints(geometry, pits: pits, parameters: parameters).enumerated() {
            build(garage, number: index + 1, parameters: parameters, into: &groups)
        }
        return zip(materials, groups).filter { !$0.1.isEmpty }.map { (material: $0.0, geometry: $0.1) }
    }

    /// What stands in each garage that is open: its crew and its kit
    /// (`PitFurnishing`), a garage at a time, so that each is drawn only
    /// from near enough to see it.
    public static func contents(_ geometry: TrackGeometry, pits: TrackPits,
                                parameters: Parameters = .init()) -> [PitFurnishing.Contents] {
        guard pits.type != .none, pits.side != nil, pits.stallLength > 0 else { return [] }
        return footprints(geometry, pits: pits, parameters: parameters).enumerated().compactMap { index, garage in
            guard let layout = Layout(garage, number: index + 1, parameters: parameters), let room = layout.room else { return nil }
            var contents = PitFurnishing.furnish(room, in: layout.frame, number: index + 1)
            // A garage in use has its stand at the pit wall, where the
            // circuit has a pit wall.
            if layout.use == .manned, let distance = garage.distance,
               let site = standSite(geometry, pits: pits, at: distance, parameters: parameters) {
                PitFurnishing.timingStand(structure: &contents.stand, crew: &contents.crew, in: site.frame,
                                          colourway: PitFurnishing.colourway(number: index + 1), seed: index + 1,
                                          wallHeight: site.height, wallThickness: site.thickness)
            }
            return contents.isEmpty ? nil : contents
        }
    }

    // MARK: - The pit wall

    /// The pit wall at one place: the foot of its face to the track and of
    /// its face to the lane, its height and its thickness.
    public struct WallSection: Sendable, Equatable {
        public var track: SIMD3<Float>, lane: SIMD3<Float>
        public var height: Float, thickness: Float
    }

    /// The main segment a distance round the lap falls in, and how far
    /// along it that is, in metres.
    static func station(_ geometry: TrackGeometry, at distance: Float) -> (segment: Int, metres: Float)? {
        let mains = geometry.segments.indices.filter { geometry.segments[$0].role == .main }
        let lap = mains.reduce(Float(0)) { $0 + geometry.segments[$1].length }
        guard lap > 0 else { return nil }
        var d = distance.truncatingRemainder(dividingBy: lap)
        if d < 0 { d += lap }
        guard let found = mains.last(where: { geometry.segments[$0].distanceFromStart <= d }) else { return nil }
        return (found, min(max(d - geometry.segments[found].distanceFromStart, 0), geometry.segments[found].length))
    }

    /// The pit wall beside the road at a distance round the lap: the
    /// border on the pits' side of the road, where it is a wall. Most
    /// circuits part their pit lane from the road with a strip of kerb or
    /// grass and have none.
    public static func pitWall(_ geometry: TrackGeometry, pits: TrackPits, at distance: Float) -> WallSection? {
        guard let side = pits.side, let at = station(geometry, at: distance) else { return nil }
        let main = geometry.segments[at.segment]
        guard let index = side == .right ? main.right : main.left, geometry.segments.indices.contains(index) else { return nil }
        let border = geometry.segments[index]
        guard border.style == .wall, border.curbHeight > 0, border.role == .leftBorder || border.role == .rightBorder else { return nil }
        let s = main.curve == .straight || main.radius <= 0 ? at.metres : at.metres / main.radius
        let width = geometry.width(segment: index, toStart: s)
        // A right-hand strip joins the road at its `toRight == width` edge.
        let inner = TrackLocalPosition(segment: index, toStart: s, toRight: side == .right ? width : 0)
        let outer = TrackLocalPosition(segment: index, toStart: s, toRight: side == .right ? 0 : width)
        let a = geometry.localToGlobal(inner), b = geometry.localToGlobal(outer)
        let za = geometry.height(inner), zb = geometry.height(outer)
        guard za.isFinite, zb.isFinite, simd_distance(a, b) > 0.05 else { return nil }
        return WallSection(track: SIMD3(a.x, a.y, za), lane: SIMD3(b.x, b.y, zb), height: border.curbHeight, thickness: simd_distance(a, b))
    }

    /// Where a timing stand stands for a stall a distance round the lap:
    /// at the foot of the wall's lane face, `right` along the wall and
    /// climbing with it, `front` out into the lane.
    public static func standSite(_ geometry: TrackGeometry, pits: TrackPits, at distance: Float,
                                 parameters: Parameters = .init()) -> (frame: PitFurnishing.Frame, height: Float, thickness: Float)? {
        let reach = PitFurnishing.standWindow / 2
        guard let here = pitWall(geometry, pits: pits, at: distance), parameters.pitWallHeights.contains(here.height),
              let before = pitWall(geometry, pits: pits, at: distance - reach),
              let after = pitWall(geometry, pits: pits, at: distance + reach) else { return nil }
        let up = SIMD3<Float>(0, 0, 1)
        var front = SIMD3(here.lane.x - here.track.x, here.lane.y - here.track.y, 0)
        guard simd_length(front) > 1e-4 else { return nil }
        front = simd_normalize(front)
        let right = simd_cross(up, front)
        let travel = after.lane - before.lane
        let run = simd_dot(SIMD3(travel.x, travel.y, 0), right)
        guard abs(run) > 0.5 else { return nil }
        return (PitFurnishing.Frame(origin: here.lane, right: right + up * (travel.z / run), front: front, up: up), here.height, here.thickness)
    }

    /// The debris fence along the top of the pit wall, from the first
    /// stall to the last, open at each timing stand: one face, seen
    /// through and from both sides, a panel of its set from post to post
    /// and once up it whatever the panel's exact length.
    public static func fence(_ geometry: TrackGeometry, pits: TrackPits, parameters p: Parameters = .init()) -> GeneratedGeometry {
        var out = GeneratedGeometry()
        guard pits.type != .none, pits.stallLength > 0, p.fenceHeight > 0, p.fencePanel > 0 else { return out }
        let garages = footprints(geometry, pits: pits, parameters: p)
        let lap = geometry.segments.filter { $0.role == .main }.reduce(Float(0)) { $0 + $1.length }
        guard lap > 0, let first = garages.first?.distance else { return out }
        // Distances counted on from the first stall, so that a row which
        // crosses the start line is one run.
        func unwrapped(_ d: Float) -> Float {
            var delta = (d - first).truncatingRemainder(dividingBy: lap)
            if delta > lap / 2 { delta -= lap } else if delta < -lap / 2 { delta += lap }
            return first + delta
        }
        let stalls = garages.compactMap { $0.distance.map(unwrapped) }
        guard let low = stalls.min(), let high = stalls.max() else { return out }
        var windows: [ClosedRange<Float>] = []
        for (index, garage) in garages.enumerated() {
            guard let distance = garage.distance, let layout = Layout(garage, number: index + 1, parameters: p), layout.use == .manned,
                  standSite(geometry, pits: pits, at: distance, parameters: p) != nil else { continue }
            let d = unwrapped(distance)
            windows.append(d - PitFurnishing.standWindow / 2 ... d + PitFurnishing.standWindow / 2)
        }
        windows.sort { $0.lowerBound < $1.lowerBound }
        // The runs of fence between the windows.
        var runs: [ClosedRange<Float>] = []
        var from = low - pits.stallLength / 2
        for window in windows where window.lowerBound > from {
            runs.append(from ... window.lowerBound)
            from = window.upperBound
        }
        if high + pits.stallLength / 2 > from { runs.append(from ... high + pits.stallLength / 2) }
        for run in runs {
            let count = max(1, Int(((run.upperBound - run.lowerBound) / p.fencePanel).rounded()))
            let step = (run.upperBound - run.lowerBound) / Float(count)
            var previous: (foot: SIMD3<Float>, normal: SIMD3<Float>)?
            for k in 0 ... count {
                guard let wall = pitWall(geometry, pits: pits, at: run.lowerBound + Float(k) * step),
                      p.pitWallHeights.contains(wall.height) else { previous = nil; continue }
                // On the wall's top, toward its edge to the track.
                let foot = wall.track + (wall.lane - wall.track) * 0.25 + SIMD3(0, 0, wall.height)
                let toTrack = simd_normalize(SIMD3(wall.track.x - wall.lane.x, wall.track.y - wall.lane.y, 0))
                defer { previous = (foot, toTrack) }
                guard let a = previous else { continue }
                let base = UInt32(out.positions.count), top = SIMD3<Float>(0, 0, p.fenceHeight)
                out.positions += [a.foot, foot, foot + top, a.foot + top]
                out.normals += [a.normal, toTrack, toTrack, a.normal]
                // A tile of the set is three metres: one panel along, once up.
                let u0 = Float(k - 1) * 3, u1 = Float(k) * 3
                out.uv0 += [SIMD2(u0, 0), SIMD2(u1, 0), SIMD2(u1, 3), SIMD2(u0, 3)]
                let face = simd_cross(foot - a.foot, top)
                out.indices += simd_dot(face, toTrack) < 0 ? [base, base + 2, base + 1, base, base + 3, base + 2]
                                                           : [base, base + 1, base + 2, base, base + 2, base + 3]
            }
        }
        return out
    }

    /// A garage's front, measured out: where its bays are and how it stands.
    public struct Layout: Sendable, Equatable {
        /// Along from the front's left end as it is seen from the lane,
        /// toward the lane from the face of the piers, and up. Where the
        /// lane climbs, `right` climbs with it: a metre along is a metre
        /// along the level and the lane's rise in that metre up, so the
        /// garage's floor, its doors, its band and its roof run with the
        /// lane and everything upright stays upright.
        public let frame: PitFurnishing.Frame
        /// The lane's rise along the front, as a slope.
        public let slope: Float
        public let length: Float
        public let bay: Float, pier: Float, recess: Float
        /// Each pier's edges, left to right; one more than there are bays.
        public let piers: [ClosedRange<Float>]
        public let use: Use
        /// The room behind the open doors, or nil if the garage is shut.
        public let room: PitFurnishing.Room?

        public init?(_ garage: Garage, number: Int, parameters p: Parameters) {
            let f = garage.floor
            guard f.count == 4 else { return nil }
            let up = SIMD3<Float>(0, 0, 1)
            // Toward the lane, and to the right as the front is looked at.
            var front = SIMD3(f[0].x - f[3].x, f[0].y - f[3].y, 0)
            let frontLength = simd_length(front)
            guard frontLength > 1e-5 else { return nil }
            front /= frontLength
            let right = simd_cross(up, front)
            // The front's left end, seen from the lane, is whichever
            // lane-side corner lies against `right`.
            let leftIsFirst = simd_dot(f[1] - f[0], right) > 0
            let leftEnd = leftIsFirst ? f[0] : f[1], rightEnd = leftIsFirst ? f[1] : f[0]
            length = simd_length(SIMD2(f[1].x - f[0].x, f[1].y - f[0].y))
            guard length > 1e-3 else { return nil }
            slope = (rightEnd.z - leftEnd.z) / length
            frame = PitFurnishing.Frame(origin: leftEnd, right: right + up * slope, front: front, up: up)
            // The front runs on past the footprint by half the gap and a
            // little, to meet the next garage's.
            let over = p.gap / 2 + 0.02
            let count = PitGeneration.bays(length: length, parameters: p)
            bay = length / Float(count)
            recess = max(p.recess, 0); pier = min(max(p.pier, 0.1), bay * 0.6)
            var edges: [ClosedRange<Float>] = []
            for k in 0 ... count {
                let centre = Float(k) * bay
                edges.append((k == 0 ? -over : centre - pier / 2) ... (k == count ? length + over : centre + pier / 2))
            }
            piers = edges
            use = PitGeneration.use(number: number, bays: count, parameters: p)
            let openings = (0 ..< count).map { edges[$0].upperBound ... edges[$0 + 1].lowerBound }
            switch use {
            case .shut: room = nil
            case .ajar(let k):
                room = PitFurnishing.Room(left: openings[k].lowerBound, right: openings[k].upperBound, front: -recess,
                                          back: -min(max(p.depth - 0.3, recess + 0.5), recess + p.room),
                                          bays: openings, open: [k], rise: p.floorRise, sill: 0.03)
            case .manned:
                room = PitFurnishing.Room(left: p.wall, right: length - p.wall, front: -recess, back: -max(p.depth - 0.3, recess + 0.5),
                                          bays: openings, open: Array(0 ..< count), rise: p.floorRise, sill: 0.03)
            }
        }
    }

    /// Where each garage stands: against the outer edge of the pit side.
    ///
    /// Built in world space from the stall's centre: the outer edge point
    /// beside it, the track tangent there, and the outward direction across
    /// the strip. Working from one centre rather than two ends keeps a stall
    /// that straddles a segment join at its full length.
    public static func footprints(_ geometry: TrackGeometry, pits: TrackPits,
                                  parameters: Parameters = .init()) -> [Garage] {
        guard let side = pits.side else { return [] }
        var garages: [Garage] = []
        let half = (pits.stallLength - parameters.gap) / 2
        let mains = geometry.segments.indices.filter { geometry.segments[$0].role == .main }
        let lap = mains.reduce(Float(0)) { $0 + geometry.segments[$1].length }
        for stall in pits.positions where geometry.segments.indices.contains(stall.segment) {
            // The pit model counts a stall's distance on from the segment
            // the stall before it was in, and where the segments are
            // shorter than a stall that runs past the segment's end. It is
            // a distance round the lap all the same, and the cars stop by
            // it; held to the segment's length, the garages stood at the
            // segments' joins, eleven metres apart and then sixteen, and
            // one overlapped the next.
            var index = stall.segment, metres = max(stall.toStart, 0)
            if geometry.segments[index].role == .main, lap > 0, metres > geometry.segments[index].length {
                let distance = (geometry.segments[index].distanceFromStart + metres).truncatingRemainder(dividingBy: lap)
                if let found = mains.last(where: { geometry.segments[$0].distanceFromStart <= distance }) {
                    index = found
                    metres = distance - geometry.segments[found].distanceFromStart
                }
            }
            let main = geometry.segments[index]
            let (outer, outerIsZero) = RoadGeneration.outerEdge(geometry, main: index, side: side)
            // The pit model stores toStart in metres even on curves; the
            // geometry queries take the segment parameter.
            metres = min(metres, max(main.length, 0.01))
            let s = main.curve == .straight || main.radius <= 0 ? metres : metres / main.radius
            let width = geometry.width(segment: outer, toStart: s)
            let edgeLocal = TrackLocalPosition(segment: outer, toStart: s, toRight: outerIsZero ? 0 : width)
            let innerLocal = TrackLocalPosition(segment: outer, toStart: s,
                                                toRight: outerIsZero ? min(width, 0.5) : max(0, width - 0.5))
            let edge = geometry.localToGlobal(edgeLocal), inner = geometry.localToGlobal(innerLocal)
            var outward = edge - inner
            let outwardLength = simd_length(outward)
            let z = geometry.height(edgeLocal)
            guard outwardLength > 1e-5, z.isFinite else { continue }
            outward /= outwardLength
            // Tangent along the lane: perpendicular to outward, oriented with
            // the track's direction of travel.
            let heading = geometry.tangent(TrackLocalPosition(segment: index, toStart: s, toRight: 0))
            var tangent = SIMD2(cos(heading), sin(heading))
            tangent -= outward * simd_dot(tangent, outward)
            let tangentLength = simd_length(tangent)
            guard tangentLength > 1e-5 else { continue }
            tangent /= tangentLength
            // The lane is not level, and a garage is a stall long: each end
            // stands at the height the lane's edge has there. Built level
            // at the height of its middle, a garage on Aalborg's climb had
            // one end in the air and the other three quarters of a metre
            // under the grass.
            func heightAlong(_ offset: Float) -> Float {
                guard lap > 0, geometry.segments[index].role == .main else { return z }
                var distance = (main.distanceFromStart + metres + offset).truncatingRemainder(dividingBy: lap)
                if distance < 0 { distance += lap }
                guard let found = mains.last(where: { geometry.segments[$0].distanceFromStart <= distance }) else { return z }
                let segment = geometry.segments[found]
                let along = min(max(distance - segment.distanceFromStart, 0), max(segment.length, 0.01))
                let (edgeSegment, edgeIsZero) = RoadGeneration.outerEdge(geometry, main: found, side: side)
                let t = segment.curve == .straight || segment.radius <= 0 ? along : along / segment.radius
                let h = geometry.height(TrackLocalPosition(segment: edgeSegment, toStart: t,
                                                           toRight: edgeIsZero ? 0 : geometry.width(segment: edgeSegment, toStart: t)))
                // A stall's end is never far from its middle's height.
                return h.isFinite && abs(h - z) < half ? h : z
            }
            // `tangent` runs with the track, so its far end is further round the lap.
            let laneA = SIMD3(edge.x - tangent.x * half, edge.y - tangent.y * half, heightAlong(-half))
            let laneB = SIMD3(edge.x + tangent.x * half, edge.y + tangent.y * half, heightAlong(half))
            let back = SIMD3(outward.x, outward.y, 0) * parameters.depth
            garages.append(Garage(floor: [laneA, laneB, laneB + back, laneA + back],
                                  distance: geometry.segments[index].role == .main ? main.distanceFromStart + metres : nil))
        }
        return garages
    }

    /// One garage. `groups` is in the order of `materials`.
    ///
    /// The front is built in its own frame: `along` from the garage's left
    /// end as it is seen from the lane, `out` toward the lane from the
    /// face of the piers, and up. Texture coordinates are metres along and
    /// up, counted from the garage's left end and the floor, so a door's
    /// laths count up from the ground and the band's panels run on from
    /// pier to pier; the band is one tile up whatever its height, and a
    /// number plate shows its own figure's part of the sheet.
    public static func build(_ garage: Garage, number: Int, parameters p: Parameters, into groups: inout [GeneratedGeometry]) {
        guard let layout = Layout(garage, number: number, parameters: p) else { return }
        // For the faces' normals: across the front on the level, whatever the lane's slope.
        let up = layout.frame.up, front = layout.frame.front, right = simd_cross(layout.frame.up, layout.frame.front)
        let length = layout.length, recess = layout.recess
        let blockwork = 0, door = 1, fascia = 2, numbers = 3, roofing = 4, interior = 5, floor = 6, lamps = 7
        func point(_ along: Float, _ out: Float, _ z: Float) -> SIMD3<Float> { layout.frame.point(SIMD3(along, out, z)) }
        /// A quad given as four corners in order round it, with a coordinate each.
        func quad(_ group: Int, _ corners: [SIMD3<Float>], _ uvs: [SIMD2<Float>], normal: SIMD3<Float>) {
            let base = UInt32(groups[group].positions.count)
            let face = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
            // The face's own normal, turned the way it was asked to look:
            // on a climbing lane a level face is not quite level.
            let size = simd_length(face)
            let exact = size > 1e-9 ? face / size * (simd_dot(face, normal) < 0 ? -1 : 1) : normal
            groups[group].positions += corners
            groups[group].normals += Array(repeating: exact, count: 4)
            groups[group].uv0 += uvs
            groups[group].indices += simd_dot(face, normal) < 0
                ? [base, base + 2, base + 1, base, base + 3, base + 2] : [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        /// An upright face across the front, `out` from the piers' face, in metres along and up.
        func face(_ group: Int, from a: Float, to b: Float, out: Float, z0: Float, z1: Float, v: ClosedRange<Float>? = nil, facing: Float = 1) {
            let v = v ?? z0 ... z1
            quad(group, [point(a, out, z0), point(b, out, z0), point(b, out, z1), point(a, out, z1)],
                 [SIMD2(a, v.lowerBound), SIMD2(b, v.lowerBound), SIMD2(b, v.upperBound), SIMD2(a, v.upperBound)], normal: front * facing)
        }
        /// An upright face running back from the piers' face at one place along the front.
        func reveal(_ group: Int, at along: Float, from near: Float, to far: Float, z0: Float, z1: Float, facing: Float) {
            quad(group, [point(along, near, z0), point(along, far, z0), point(along, far, z1), point(along, near, z1)],
                 [SIMD2(near, z0), SIMD2(far, z0), SIMD2(far, z1), SIMD2(near, z1)], normal: right * facing)
        }
        /// A level face, looking up or down.
        func level(_ group: Int, from a: Float, to b: Float, near: Float, far: Float, z: Float, facing: Float) {
            quad(group, [point(a, near, z), point(b, near, z), point(b, far, z), point(a, far, z)],
                 [SIMD2(a, near), SIMD2(b, near), SIMD2(b, far), SIMD2(a, far)], normal: up * facing)
        }

        let over = p.gap / 2 + 0.02
        let count = layout.piers.count - 1
        for (k, edge) in layout.piers.enumerated() {
            // The pier's face, and its sides where a door is set back beside it.
            face(blockwork, from: edge.lowerBound, to: edge.upperBound, out: 0, z0: -p.footing, z1: p.doorHeight)
            if k > 0 { reveal(blockwork, at: edge.lowerBound, from: -recess, to: 0, z0: 0, z1: p.doorHeight, facing: -1) }
            if k < count { reveal(blockwork, at: edge.upperBound, from: -recess, to: 0, z0: 0, z1: p.doorHeight, facing: 1) }
            guard k < count else { continue }
            // The door between this pier and the next, the underside of the
            // band over it, and the sill under it: without one, the ground
            // in the doorway was whatever the terrain is there, and that
            // is grass.
            let next = layout.piers[k + 1].lowerBound
            level(blockwork, from: edge.upperBound, to: next, near: -recess, far: 0, z: p.doorHeight, facing: -1)
            level(blockwork, from: edge.upperBound, to: next, near: -recess, far: 0.05, z: 0.03, facing: 1)
            face(blockwork, from: edge.upperBound, to: next, out: 0.05, z0: -p.footing, z1: 0.03)
            // How much of the door is down: all of it, what hangs from the
            // top of one part raised, or the roll of one that is up.
            var foot: Float = 0
            if layout.room?.open.contains(k) == true {
                foot = p.doorHeight * min(max(layout.use == .manned ? p.lifted : p.raised, 0), 0.95)
            }
            face(door, from: edge.upperBound, to: next, out: -recess, z0: foot, z1: p.doorHeight)
        }
        if let room = layout.room {
            // Behind the open doors is the garage: its back and its sides,
            // its floor and its ceiling. Where the room is the whole
            // garage the piers stand in front of it, and their backs are
            // never seen from the lane.
            face(interior, from: room.left, to: room.right, out: room.back, z0: 0, z1: p.doorHeight)
            reveal(interior, at: room.left, from: room.back, to: room.front, z0: 0, z1: p.doorHeight, facing: 1)
            reveal(interior, at: room.right, from: room.back, to: room.front, z0: 0, z1: p.doorHeight, facing: -1)
            level(interior, from: room.left, to: room.right, near: room.back, far: room.front, z: p.doorHeight, facing: -1)
            // The floor rises a little to the back. The ground outside is
            // not levelled for the building, and where it climbed behind
            // the lane it came up through a level floor as grass.
            quad(floor, [point(room.left, room.front, room.floor(room.front)), point(room.right, room.front, room.floor(room.front)),
                         point(room.right, room.back, room.floor(room.back)), point(room.left, room.back, room.floor(room.back))],
                 [SIMD2(room.left, room.front), SIMD2(room.right, room.front), SIMD2(room.right, room.back), SIMD2(room.left, room.back)],
                 normal: simd_normalize(up + front * p.floorRise))
            // Lights along the ceiling: one inside each open door, and
            // another further back where the room goes that far.
            let cell = PitFurnishing.kitCell("lamp")
            let z = p.doorHeight - p.lampDrop
            for k in room.open {
                let middle = (room.bays[k].lowerBound + room.bays[k].upperBound) / 2
                for out in [room.front - 1.5, room.front - 4.3] where out - p.lamp.y - 1 > room.back {
                    let a = middle - p.lamp.x / 2, b = middle + p.lamp.x / 2
                    func uv(_ s: Float, _ t: Float) -> SIMD2<Float> { PitFurnishing.place(cell, s, t) }
                    quad(lamps, [point(a, out, z), point(b, out, z), point(b, out - p.lamp.y, z), point(a, out - p.lamp.y, z)],
                         [uv(0, 0.3), uv(1, 0.3), uv(1, 0.7), uv(0, 0.7)], normal: -up)
                    // Its near side, which is what the lane sees most of.
                    quad(lamps, [point(a, out, z), point(b, out, z), point(b, out, p.doorHeight), point(a, out, p.doorHeight)],
                         [uv(0, 0.3), uv(1, 0.3), uv(1, 0.0), uv(0, 0.0)], normal: front)
                }
            }
        }
        // The band over the doors: once up it, whatever its height.
        face(fascia, from: -over, to: length + over, out: 0, z0: p.doorHeight, z1: p.height, v: 0 ... 1)
        // Its number, a figure to a plate, in the middle of the garage and
        // of the band's clear part, between the stripe and the coping.
        let figures = String(max(number, 0)).compactMap { $0.wholeNumberValue }
        let bandHeight = p.height - p.doorHeight
        let plateHeight = min(p.plate.y, bandHeight * 0.62), plateWidth = p.plate.x * plateHeight / max(p.plate.y, 1e-3)
        let foot = p.doorHeight + bandHeight * 0.565 - plateHeight / 2
        let start = length / 2 - plateWidth * Float(figures.count) / 2
        for (i, digit) in figures.enumerated() {
            let a = start + Float(i) * plateWidth, b = a + plateWidth
            let cell = (origin: SIMD2<Float>(Float(digit % 4) / 4, 1 - Float(digit / 4 + 1) / 3), size: SIMD2<Float>(0.25, 1.0 / 3))
            quad(numbers, [point(a, 0.02, foot), point(b, 0.02, foot), point(b, 0.02, foot + plateHeight), point(a, 0.02, foot + plateHeight)],
                 [cell.origin, cell.origin + SIMD2(cell.size.x, 0), cell.origin + cell.size, cell.origin + SIMD2(0, cell.size.y)],
                 normal: front)
        }
        // The roof: out over the lane, its edge and its underside.
        let top = p.height + p.roofThickness
        level(roofing, from: -over, to: length + over, near: -p.depth, far: p.overhang, z: top, facing: 1)
        face(blockwork, from: -over, to: length + over, out: p.overhang, z0: p.height, z1: top)
        level(blockwork, from: -over, to: length + over, near: 0, far: p.overhang, z: p.height, facing: -1)
        // The sides and the back, to the roof's top.
        // They start below the floor: the ground is not levelled for the
        // building, and where it fell away the garage stood in the air.
        reveal(blockwork, at: 0, from: -p.depth, to: 0, z0: -p.footing, z1: top, facing: -1)
        reveal(blockwork, at: length, from: -p.depth, to: 0, z0: -p.footing, z1: top, facing: 1)
        quad(blockwork, [point(0, -p.depth, -p.footing), point(length, -p.depth, -p.footing), point(length, -p.depth, top), point(0, -p.depth, top)],
             [SIMD2(0, -p.footing), SIMD2(length, -p.footing), SIMD2(length, top), SIMD2(0, top)], normal: -front)
    }
}
