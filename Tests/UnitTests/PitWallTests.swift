// SPDX-License-Identifier: GPL-2.0-only
import XCTest
import simd
import TORCSTrack
import TORCSTrackMesh
import TORCSMaterials
import TORCSRender

/// The pit wall: the teams' timing stands at it and the fence along its top.
final class PitWallTests: XCTestCase {
    private let ground = PitFurnishing.Frame(origin: .zero, right: SIMD3(1, 0, 0), front: SIMD3(0, 1, 0))

    /// Aalborg with every border on the right of its road made a wall of
    /// `height`, and five stalls along the longest run of road that has
    /// such a border, eighty metres of it: a pit lane with a pit wall,
    /// which Aalborg itself has not.
    private func walled(height: Float = 1) throws -> (geometry: TrackGeometry, pits: TrackPits) {
        let original = try RoadGenerationTests().aalborg().geometry
        var segments = original.segments
        for index in segments.indices where segments[index].role == .rightBorder {
            segments[index].style = .wall
            segments[index].curbHeight = height
        }
        let geometry = try TrackGeometry(segments: segments)
        var run: Float = 0, best: Float = 0, start = 0, main = 0
        for index in geometry.segments.indices where geometry.segments[index].role == .main {
            let s = geometry.segments[index]
            let bordered = s.right.map { geometry.segments[$0].role == .rightBorder && geometry.segments[$0].width > 0.3 } ?? false
            if bordered { if run == 0 { start = index }; run += s.length } else { run = 0 }
            if run > best { best = run; main = start }
        }
        XCTAssertGreaterThan(best, 80)
        // Counted on from the one segment, as the pit model counts them.
        let positions = (0 ..< 5).map { TrackLocalPosition(segment: main, toStart: 3 + 7.5 + Float($0) * 15, toRight: -8) }
        return (geometry, TrackPits(type: .trackSide, side: .right, entry: nil, start: main, end: main, exit: nil,
                                    stallLength: 15, laneWidth: 5, speedLimit: 25, positions: positions))
    }

    // MARK: - The stand

    func testAStandIsAPlatformADeskARoofAndThreeAtTheScreens() {
        var structure = GeneratedGeometry(), crew = GeneratedGeometry()
        PitFurnishing.timingStand(structure: &structure, crew: &crew, in: ground, colourway: 1, seed: 4, wallHeight: 1, wallThickness: 0.5)
        // Against the lane side of the wall and over its top: nothing of
        // the structure is in the wall itself below its top, and nothing
        // beyond the wall's face to the track but the roof.
        XCTAssertTrue(structure.positions.allSatisfy { $0.y >= -1e-4 || $0.z >= 1 - 1e-4 })
        XCTAssertTrue(structure.positions.allSatisfy { $0.y >= -0.5 - 1e-4 || $0.z > 2.5 })
        XCTAssertEqual(structure.positions.map(\.z).min()!, 0, accuracy: 1e-4)
        // As long as it says it is, but for its steps and its roof's eaves.
        XCTAssertLessThan(structure.positions.map { abs($0.x) }.max()!, PitFurnishing.standWindow / 2)
        XCTAssertLessThan(structure.positions.map(\.y).max()!, 2.0, "a metre and a half into the lane, and the eaves")
        XCTAssertGreaterThan(structure.positions.map(\.z).max()!, 2.8)
        XCTAssertLessThan(structure.triangleCount, 420)
        // All of the second team's column of the stands' sheet.
        XCTAssertTrue(structure.uv0.allSatisfy { $0.x > 0.25 && $0.x < 0.5 && $0.y > 0 && $0.y < 1 })
        XCTAssertTrue(crew.uv0.allSatisfy { $0.x > 0.25 && $0.x < 0.5 })
        // Three of the crew, on the platform, their heads over the wall
        // and under the roof, their hands toward the desk and the track.
        XCTAssertGreaterThan(crew.triangleCount, 3 * 250); XCTAssertLessThan(crew.triangleCount, 3 * 520)
        XCTAssertGreaterThan(crew.positions.map(\.z).min()!, 0.45 - 1e-3)
        XCTAssertGreaterThan(crew.positions.map(\.z).max()!, 1.9); XCTAssertLessThan(crew.positions.map(\.z).max()!, 2.75)
        XCTAssertGreaterThan(crew.positions.map(\.y).min()!, -0.1)
        for g in [structure, crew] {
            for i in stride(from: 0, to: g.indices.count, by: 3) {
                let a = g.positions[Int(g.indices[i])], b = g.positions[Int(g.indices[i + 1])], c = g.positions[Int(g.indices[i + 2])]
                let stored = g.normals[Int(g.indices[i])] + g.normals[Int(g.indices[i + 1])] + g.normals[Int(g.indices[i + 2])]
                XCTAssertGreaterThan(simd_dot(simd_cross(b - a, c - a), stored), 0)
            }
        }
        // Unmanned it is the same stand with nobody at it.
        var empty = GeneratedGeometry(), nobody = GeneratedGeometry()
        PitFurnishing.timingStand(structure: &empty, crew: &nobody, in: ground, colourway: 1, seed: 4, wallHeight: 1, wallThickness: 0.5, manned: false)
        XCTAssertEqual(empty, structure); XCTAssertTrue(nobody.isEmpty)
    }

    func testTheStandsSheetIsDividedAsItIsPainted() {
        for team in 0 ..< PitFurnishing.colourways {
            let parts = PitFurnishing.StandPart.allCases.map { PitFurnishing.stand($0, colourway: team) }
            XCTAssertEqual(parts.reduce(Float(0)) { $0 + $1.size.x * $1.size.y }, 0.25, accuracy: 1e-5, "the parts fill a team's column")
        }
        let rows = MaterialRecipes.standRows
        XCTAssertEqual(PitFurnishing.stand(.roof, colourway: 0).origin.y, rows[0])
        XCTAssertEqual(PitFurnishing.stand(.fascia, colourway: 0).origin.y, rows[1])
        XCTAssertEqual(PitFurnishing.stand(.skirt, colourway: 0).origin.y, rows[2])
        XCTAssertEqual(PitFurnishing.stand(.screens, colourway: 0).origin.y, rows[3])
        XCTAssertEqual(PitFurnishing.stand(.desk, colourway: 0).origin.y, rows[4])
        XCTAssertEqual(PitFurnishing.stand(.plate, colourway: 0).origin.y, rows[5])
        XCTAssertEqual(PitFurnishing.stand(.steel, colourway: 0).size.y, rows[5])
    }

    // MARK: - At the wall

    func testAPitWallIsFoundWhereTheBorderIsAWall() throws {
        let (geometry, pits) = try walled()
        let garages = PitGeneration.footprints(geometry, pits: pits)
        XCTAssertEqual(garages.count, 5)
        let distance = try XCTUnwrap(garages[0].distance)
        let wall = try XCTUnwrap(PitGeneration.pitWall(geometry, pits: pits, at: distance))
        XCTAssertEqual(wall.height, 1); XCTAssertGreaterThan(wall.thickness, 0.2)
        // Its lane face is the nearer to the garage. (Here the garage
        // stands at the wall, the lane being no wider than nothing; its
        // back is what is away from the road.)
        let front = (garages[0].floor[2] + garages[0].floor[3]) / 2
        XCTAssertLessThan(simd_distance(wall.lane, front), simd_distance(wall.track, front))
        // The stand's place: at the foot of that face, looking into the lane.
        let site = try XCTUnwrap(PitGeneration.standSite(geometry, pits: pits, at: distance))
        XCTAssertEqual(site.frame.origin, wall.lane)
        XCTAssertGreaterThan(simd_dot(site.frame.front, front - wall.lane), 0)
        XCTAssertEqual(simd_dot(site.frame.front, SIMD3(site.frame.right.x, site.frame.right.y, 0)), 0, accuracy: 1e-4)
        XCTAssertEqual(simd_length(SIMD2(site.frame.right.x, site.frame.right.y)), 1, accuracy: 1e-4)
        // No wall, no place: the circuit as it is.
        let plain = try RoadGenerationTests().aalborg()
        XCTAssertNil(PitGeneration.pitWall(plain.geometry, pits: pits, at: distance))
        XCTAssertNil(PitGeneration.standSite(plain.geometry, pits: pits, at: distance))
        // A wall that is a fence already takes neither stand nor fence.
        let (tall, _) = try walled(height: 2)
        XCTAssertNotNil(PitGeneration.pitWall(tall, pits: pits, at: distance))
        XCTAssertNil(PitGeneration.standSite(tall, pits: pits, at: distance))
        XCTAssertTrue(PitGeneration.fence(tall, pits: pits).isEmpty)
    }

    func testGaragesInUseHaveTheirStandsAtTheWall() throws {
        let (geometry, pits) = try walled()
        let garages = PitGeneration.footprints(geometry, pits: pits)
        let contents = PitGeneration.contents(geometry, pits: pits)
        // Five garages: the first and the fourth in use, the second and the
        // fifth with a door part raised.
        XCTAssertEqual(contents.count, 4)
        let withStands = contents.filter { !$0.stand.isEmpty }
        XCTAssertEqual(withStands.count, 2)
        for (stand, number) in zip(withStands, [1, 4]) {
            let wall = try XCTUnwrap(PitGeneration.pitWall(geometry, pits: pits, at: try XCTUnwrap(garages[number - 1].distance)))
            // It stands at the wall opposite its garage's middle, and those
            // who sit at it are with the garage's crew.
            let middle = stand.stand.positions.reduce(SIMD3<Float>.zero, +) / Float(stand.stand.positions.count)
            XCTAssertLessThan(simd_distance(SIMD2(middle.x, middle.y), SIMD2(wall.lane.x, wall.lane.y)), 1.5)
            XCTAssertTrue(stand.crew.positions.contains { simd_distance(SIMD2($0.x, $0.y), SIMD2(wall.lane.x, wall.lane.y)) < 1.5 })
            let team = Float(PitFurnishing.colourway(number: number)) / 4
            XCTAssertTrue(stand.stand.uv0.allSatisfy { $0.x > team && $0.x < team + 0.25 })
        }
    }

    func testTheFenceRunsAlongTheWallsTopAndIsOpenAtEachStand() throws {
        let (geometry, pits) = try walled()
        let p = PitGeneration.Parameters()
        let fence = PitGeneration.fence(geometry, pits: pits)
        XCTAssertFalse(fence.isEmpty)
        XCTAssertEqual(fence.positions.count % 4, 0)
        let garages = PitGeneration.footprints(geometry, pits: pits)
        let stands = try [0, 3].map { try XCTUnwrap(PitGeneration.pitWall(geometry, pits: pits, at: try XCTUnwrap(garages[$0].distance))) }
        var length: Float = 0
        for quad in stride(from: 0, to: fence.positions.count, by: 4) {
            let c = Array(fence.positions[quad ..< quad + 4]), uv = Array(fence.uv0[quad ..< quad + 4])
            // Upright, as high as it is meant to be, a panel long or near it.
            XCTAssertEqual(c[3].z - c[0].z, p.fenceHeight, accuracy: 1e-4); XCTAssertEqual(c[2].z - c[1].z, p.fenceHeight, accuracy: 1e-4)
            XCTAssertEqual(simd_distance(SIMD2(c[0].x, c[0].y), SIMD2(c[3].x, c[3].y)), 0, accuracy: 1e-5)
            let panel = simd_distance(SIMD2(c[0].x, c[0].y), SIMD2(c[1].x, c[1].y))
            // (This wall is round the inside of a bend, and shorter than
            // the road beside it.)
            XCTAssertGreaterThan(panel, 1.2); XCTAssertLessThan(panel, 4)
            length += panel
            // One tile of its set from post to post, and once up.
            XCTAssertEqual(uv[1].x - uv[0].x, 3, accuracy: 1e-4); XCTAssertEqual(uv[0].x.truncatingRemainder(dividingBy: 3), 0, accuracy: 1e-4)
            XCTAssertEqual(uv[0].y, 0); XCTAssertEqual(uv[3].y, 3)
            // Its foot is on the wall's top, a metre up from the ground.
            let wall = stands[0]
            XCTAssertEqual(c[0].z - wall.track.z, 1, accuracy: 0.6)
            // And none of it is across a stand.
            let middle = (c[0] + c[1]) / 2
            for stand in stands {
                XCTAssertGreaterThan(simd_distance(SIMD2(middle.x, middle.y), SIMD2(stand.lane.x, stand.lane.y)), PitFurnishing.standWindow / 2)
            }
        }
        // From half a stall before the first to half a stall after the
        // last, less a window at each of the two stands: five metres of
        // road before the first stand, forty between the two and twenty
        // after, in panels of three or as near as divides each run.
        XCTAssertEqual(fence.positions.count / 4, 2 + 13 + 7)
        XCTAssertGreaterThan(length, 40); XCTAssertLessThan(length, 5 * 15 - 2 * PitFurnishing.standWindow + 1)
        for i in stride(from: 0, to: fence.indices.count, by: 3) {
            let a = fence.positions[Int(fence.indices[i])], b = fence.positions[Int(fence.indices[i + 1])], c = fence.positions[Int(fence.indices[i + 2])]
            XCTAssertGreaterThan(simd_dot(simd_cross(b - a, c - a), fence.normals[Int(fence.indices[i])]), 0)
        }
    }

    func testStandsAndFenceBecomeBatches() throws {
        let (geometry, pits) = try walled()
        let batches = try TrackSurfaceAssembly.pitBatches(geometry, pits: pits)
        let stands = batches.filter { $0.baseTexture == "pit-stand.rgb" }
        XCTAssertEqual(stands.count, 2)
        XCTAssertTrue(stands.allSatisfy { $0.castsShadow && !$0.receivesWeather && $0.detailRange == 0 ... TrackSurfaceAssembly.pitContentsDistance })
        XCTAssertTrue(stands.allSatisfy { $0.material.baseColour == SIMD4(1, 1, 1, 1) }, "a stand is out of doors")
        // The fence is seen through and from both sides.
        let fence = try XCTUnwrap(batches.first { $0.baseTexture == "pit-fence.rgb" })
        XCTAssertEqual(fence.alphaTestThreshold, 0.5); XCTAssertFalse(fence.culls); XCTAssertFalse(fence.castsShadow)
        XCTAssertEqual(MaterialLibrary.material(for: "pit-stand.rgb"), "pit-stand")
        XCTAssertEqual(MaterialLibrary.material(for: "pit-fence.rgb"), "debris-fence")
        XCTAssertTrue(MaterialLibrary.isCutout("debris-fence")); XCTAssertFalse(MaterialLibrary.isCutout("pit-stand"))
        for name in ["pit-stand", "debris-fence"] { XCTAssertTrue(MaterialRecipes.all.contains(name), name) }
    }

    // MARK: - The sets

    private func texel(_ material: GeneratedMaterial, _ map: KeyPath<GeneratedMaterial, [UInt8]>, u: Float, v: Float) -> SIMD4<Float> {
        let size = material.size
        let x = min(Int(u * Float(size)), size - 1), y = min(Int((1 - v) * Float(size)), size - 1)
        let bytes = material[keyPath: map], at = (y * size + x) * 4
        return SIMD4(Float(bytes[at]), Float(bytes[at + 1]), Float(bytes[at + 2]), Float(bytes[at + 3])) / 255
    }

    func testTheStandsSheetIsFourTeamsStands() throws {
        let sheet = try MaterialRecipes.generate("pit-stand", size: 512, seed: 1)
        XCTAssertEqual(sheet.worldSize, 1)
        func at(_ part: PitFurnishing.StandPart, _ team: Int, _ s: Float, _ t: Float) -> SIMD4<Float> {
            let r = PitFurnishing.stand(part, colourway: team)
            return texel(sheet, \.albedo, u: r.origin.x + r.size.x * s, v: r.origin.y + r.size.y * t)
        }
        // The roof and the panels are the team's colour: red, blue, black, white.
        for part in [PitFurnishing.StandPart.roof, .skirt] {
            let t: Float = part == .roof ? 0.15 : 0.35
            XCTAssertGreaterThan(at(part, 0, 0.5, t).x, at(part, 0, 0.5, t).y * 2, "\(part)")
            XCTAssertGreaterThan(at(part, 1, 0.5, t).z, at(part, 1, 0.5, t).x * 2, "\(part)")
            XCTAssertLessThan(max(at(part, 2, 0.5, t).x, at(part, 2, 0.5, t).y), 0.32, "\(part)")
            XCTAssertGreaterThan(min(at(part, 3, 0.5, t).x, at(part, 3, 0.5, t).z), 0.55, "\(part)")
        }
        for team in 0 ..< 4 {
            // The board round the roof is not the roof's colour, and has
            // lettering on it: two tones along its middle.
            var tones = Set<Int>()
            for k in 0 ..< 120 { tones.insert(Int(at(.fascia, team, 0.04 + Float(k) / 130, 0.5).x * 6)) }
            XCTAssertGreaterThan(tones.count, 1, "team \(team)")
            XCTAssertGreaterThan(simd_distance(at(.fascia, team, 0.34, 0.5), at(.roof, team, 0.5, 0.15)), 0.15)
            // Screens: dark glass, lit in places. Tread plate and steel: grey.
            var lit = 0, darkCount = 0
            for k in 0 ..< 400 {
                let c = at(.screens, team, 0.03 + Float(k % 40) * 0.0235, 0.14 + Float(k / 40) * 0.08)
                if max(c.x, max(c.y, c.z)) > 0.45 { lit += 1 } else if max(c.x, max(c.y, c.z)) < 0.2 { darkCount += 1 }
            }
            XCTAssertGreaterThan(lit, 15, "team \(team)"); XCTAssertGreaterThan(darkCount, 200, "team \(team)")
            let plate = at(.plate, team, 0.5, 0.5)
            XCTAssertEqual(plate.x, plate.z, accuracy: 0.06); XCTAssertGreaterThan(plate.y, 0.45)
            XCTAssertGreaterThan(at(.ceiling, team, 0.1, 0.2).y, 0.7)
        }
    }

    func testADebrisFenceIsMeshBetweenPostsUnderARail() throws {
        let fence = try MaterialRecipes.generate("debris-fence", size: 512, seed: 1)
        XCTAssertEqual(fence.worldSize, 3)
        let size = fence.size
        func alpha(_ x: Int, _ y: Int) -> Float { Float(fence.albedo[(y * size + x) * 4 + 3]) / 255 }
        // Mostly air.
        var solid = 0
        for y in 0 ..< size { for x in 0 ..< size where alpha(x, y) > 0.5 { solid += 1 } }
        let cover = Float(solid) / Float(size * size)
        XCTAssertGreaterThan(cover, 0.12); XCTAssertLessThan(cover, 0.40)
        // Half a post at each edge, a rail along the top, a cable along the foot.
        for y in stride(from: 40, to: size - 40, by: 37) { XCTAssertGreaterThan(alpha(1, y), 0.9); XCTAssertGreaterThan(alpha(size - 2, y), 0.9) }
        for x in stride(from: 20, to: size, by: 31) { XCTAssertGreaterThan(alpha(x, Int(0.022 * Float(size))), 0.9) }
        // Forty squares across and twenty up: along a row between two
        // levels, forty uprights; up a column between two uprights, twenty
        // levels and the two cables and the rails.
        func crossings(_ values: [Float]) -> Int { zip(values, values.dropFirst()).filter { $0 <= 0.5 && $1 > 0.5 }.count }
        let row = Int((0.5 + 0.5 / 20) * Float(size))
        XCTAssertEqual(crossings((0 ..< size).map { alpha($0, row) }), 40, accuracy: 1)
        let column = Int((0.5 + 0.5 / 40) * Float(size))
        let up = crossings((0 ..< size).map { alpha(column, $0) })
        XCTAssertGreaterThanOrEqual(up, 20); XCTAssertLessThanOrEqual(up, 25)
        // Galvanised: grey.
        let c = texel(fence, \.albedo, u: 0.001, v: 0.5)
        XCTAssertEqual(c.x, c.z, accuracy: 0.08)
    }
}
