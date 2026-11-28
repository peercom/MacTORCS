// SPDX-License-Identifier: GPL-2.0-only
import XCTest
import simd
import TORCSTrack
import TORCSTrackMesh
import TORCSRender
import TORCSAssets

final class PitGenerationTests: XCTestCase {
    func testOneGaragePerStallAgainstTheLaneEdge() throws {
        let road = try RoadGenerationTests().aalborg()
        let pits = road.pits
        XCTAssertGreaterThan(pits.positions.count, 5)
        let garages = PitGeneration.footprints(road.geometry, pits: pits)
        XCTAssertEqual(garages.count, pits.positions.count)
        let parameters = PitGeneration.Parameters()
        for (garage, stall) in zip(garages, pits.positions) {
            let f = garage.floor
            // One stall long less the gap, and the declared depth.
            XCTAssertEqual(simd_length(f[1] - f[0]), pits.stallLength - parameters.gap, accuracy: 0.6)
            XCTAssertEqual(simd_length(f[3] - f[0]), parameters.depth, accuracy: 0.05)
            // Each end at the height of the lane there, and level from the
            // lane to the back; beside its stall: the lane-side wall is
            // within a lane width and a half of the stall centre.
            XCTAssertEqual(f[0].z, f[3].z, accuracy: 1e-4); XCTAssertEqual(f[1].z, f[2].z, accuracy: 1e-4)
            XCTAssertLessThan(abs(f[1].z - f[0].z), 2.5)
            let centre = road.geometry.localToGlobal(
                TrackLocalPosition(segment: stall.segment, toStart: stall.toStart, toRight: stall.toRight))
            let wallMid = (f[0] + f[1]) / 2
            XCTAssertLessThan(simd_distance(SIMD2(wallMid.x, wallMid.y), centre), pits.laneWidth * 1.5 + 1,
                              "garage stands away from its stall")
            // And outside the main road entirely.
            let main = road.geometry.segments[stall.segment]
            let onRoad = try? road.geometry.globalToLocal(SIMD2(f[3].x, f[3].y), startingAt: stall.segment, mode: .segment)
            if let onRoad { XCTAssertNotEqual(road.geometry.segments[onRoad.segment].role, .main, "back wall on the road") }
            _ = main
        }
    }

    /// Aalborg's pit straight is in segments shorter than a stall, and its
    /// lane climbs: the garages are a stall apart all the same, as the cars
    /// stop, and each begins at the height the last ended at.
    func testGaragesStandAStallApartAndFollowTheLane() throws {
        let road = try RoadGenerationTests().aalborg()
        let garages = PitGeneration.footprints(road.geometry, pits: road.pits)
        var climbs: Float = 0
        for (a, b) in zip(garages, garages.dropFirst()) {
            let from = (a.floor[0] + a.floor[1]) / 2, to = (b.floor[0] + b.floor[1]) / 2
            XCTAssertEqual(simd_distance(SIMD2(from.x, from.y), SIMD2(to.x, to.y)), road.pits.stallLength, accuracy: 0.25)
            // Whichever end of the one is nearest the other is at its height.
            let gap = [(a.floor[0], b.floor[1]), (a.floor[1], b.floor[0])].min { simd_distance($0.0, $0.1) < simd_distance($1.0, $1.1) }!
            XCTAssertEqual(gap.0.z, gap.1.z, accuracy: 0.12)
            climbs = max(climbs, abs(a.floor[1].z - a.floor[0].z))
        }
        XCTAssertGreaterThan(climbs, 1, "Aalborg's lane climbs more than a metre in a stall")
    }

    func testGaragesBecomeABatchToEachOfTheirMaterials() throws {
        let road = try RoadGenerationTests().aalborg()
        let groups = PitGeneration.garages(road.geometry, pits: road.pits)
        XCTAssertEqual(groups.map(\.material), PitGeneration.materials)
        XCTAssertEqual(PitGeneration.materials, ["blockwork", "roller-door", "fascia", "numbers", "roofing", "interior", "floor", "lamps"])
        for group in groups {
            XCTAssertEqual(group.geometry.positions.count, group.geometry.normals.count)
            XCTAssertEqual(group.geometry.positions.count, group.geometry.uv0.count)
            // Every triangle faces the way its normals say (the orient pass).
            let g = group.geometry
            for i in stride(from: 0, to: g.indices.count, by: 3) {
                let a = g.positions[Int(g.indices[i])], b = g.positions[Int(g.indices[i + 1])], c = g.positions[Int(g.indices[i + 2])]
                XCTAssertGreaterThan(simd_dot(simd_cross(b - a, c - a), g.normals[Int(g.indices[i])]), 0)
            }
        }
        let all = try TrackSurfaceAssembly.pitBatches(road.geometry, pits: road.pits)
        let batches = Array(all.prefix(PitGeneration.materials.count))
        XCTAssertTrue(all.allSatisfy(\.uvInMetres))
        // It rains on the building and not in it.
        XCTAssertEqual(batches.map(\.receivesWeather), [true, true, true, true, true, false, false, false])
        // The batch textures must map to the sets and must not be the name of
        // any original artwork, or its paint would be composited over them.
        var sets: [String] = []
        for batch in batches {
            let texture = try XCTUnwrap(batch.baseTexture)
            XCTAssertTrue(texture.hasPrefix("pit-"), texture)
            sets.append(try XCTUnwrap(MaterialLibrary.material(for: texture), texture))
        }
        XCTAssertEqual(sets, ["blockwork", "roller-door", "pit-fascia", "pit-numbers", "roofing", "blockwork", "garage-floor", "pit-kit"])
        // Inside a garage it is darker than out of doors: the same
        // blockwork, under its own lights. The lights are lit, on the
        // channel the generated scenery's instance has on.
        XCTAssertEqual(batches[0].material.baseColour.x, 1)
        XCTAssertLessThan(batches[5].material.baseColour.x, 0.5)
        XCTAssertEqual(batches[0].material.emissive, .zero)
        XCTAssertGreaterThan(batches[7].material.emissive.x, 1)
        XCTAssertEqual(batches[7].material.emissiveChannel, TrackSurfaceAssembly.pitLampChannel)
        // After the building, what is in it: a garage at a time, its crew
        // and its kit, drawn from near and not rained on.
        let contents = PitGeneration.contents(road.geometry, pits: road.pits)
        XCTAssertEqual(contents.count, (1 ... road.pits.positions.count).filter { PitGeneration.use(number: $0, bays: 3) != .shut }.count)
        let inside = all.dropFirst(PitGeneration.materials.count)
        XCTAssertEqual(inside.count, contents.reduce(0) { $0 + ($1.crew.isEmpty ? 0 : 1) + ($1.kit.isEmpty ? 0 : 1) })
        // Aalborg parts its lane from the road with a line and no wall:
        // no stands, and no fence.
        XCTAssertTrue(contents.allSatisfy(\.stand.isEmpty))
        XCTAssertTrue(PitGeneration.fence(road.geometry, pits: road.pits).isEmpty)
        XCTAssertTrue(inside.allSatisfy { !$0.receivesWeather && $0.detailRange == 0 ... TrackSurfaceAssembly.pitContentsDistance })
        XCTAssertEqual(Set(inside.compactMap { $0.baseTexture.flatMap(MaterialLibrary.material(for:)) }), ["pit-crew", "pit-kit"])
        // The crew throw shadows; the kit, under the roof's, does not.
        XCTAssertTrue(inside.allSatisfy { $0.castsShadow == ($0.baseTexture == "pit-crew.rgb") })
        // The band and the plates are laid as they are, not tiled.
        XCTAssertFalse(MaterialLibrary.tilesFreely("pit-fascia")); XCTAssertFalse(MaterialLibrary.tilesFreely("pit-numbers"))
        XCTAssertTrue(MaterialLibrary.tilesFreely("blockwork")); XCTAssertTrue(MaterialLibrary.tilesFreely("roller-door"))
    }

    /// The track marks the pit-side barrier as a pit building; the road
    /// generator leaves it to the garages rather than extruding a block.
    func testPitBuildingBarriersAreLeftToTheGarages() throws {
        let road = try RoadGenerationTests().aalborg()
        let marked = road.geometry.segments.filter { $0.rightBarrier?.style == .pitBuilding || $0.leftBarrier?.style == .pitBuilding }
        XCTAssertGreaterThan(marked.count, 5)
        var withBlock = RoadGeneration.Parameters(); withBlock.pitBuildings = true
        let without = RoadGeneration.road(road.geometry), with = RoadGeneration.road(road.geometry, parameters: withBlock)
        XCTAssertLessThan(without.triangleCount, with.triangleCount)
        // Nothing of the road's own geometry stands where a garage does.
        // Counted, then asserted once: an assertion per vertex per garage
        // took twenty minutes.
        let garages = PitGeneration.footprints(road.geometry, pits: road.pits)
        let boxes = garages.map { g -> (SIMD2<Float>, SIMD2<Float>) in
            (SIMD2(g.floor.map(\.x).min()! + 0.5, g.floor.map(\.y).min()! + 0.5),
             SIMD2(g.floor.map(\.x).max()! - 0.5, g.floor.map(\.y).max()! - 0.5))
        }
        var inside = 0
        for group in without.groups {
            for p in group.geometry.positions where p.z > 8 {
                if boxes.contains(where: { p.x > $0.0.x && p.x < $0.1.x && p.y > $0.0.y && p.y < $0.1.y }) { inside += 1 }
            }
        }
        XCTAssertEqual(inside, 0, "road geometry inside a garage")
    }

    func testNoPitsNoGarages() throws {
        let road = try RoadGenerationTests().aalborg()
        let none = TrackPits(type: .none, side: nil, entry: nil, start: nil, end: nil, exit: nil,
                             stallLength: 0, laneWidth: 0, speedLimit: 0, positions: [])
        XCTAssertTrue(PitGeneration.garages(road.geometry, pits: none).isEmpty)
    }
}

extension PitGenerationTests {
    /// The baked scene's pit building stands where the garages go, and so do
    /// the pit lane's lamp posts, which would otherwise pierce the roofs;
    /// the trees and everything elsewhere stay.
    func testBakedPitComplexIsStrippedAndLampPostsStay() throws {
        let road = try RoadGenerationTests().aalborg()
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/Artwork/aalborg/aalborg.acc")
        let scene = try RenderScene(ACScene.parse(Data(contentsOf: url), car: false))
        let garages = PitGeneration.footprints(road.geometry, pits: road.pits)
        let stripped = TrackSurfaceAssembly.strippingPitComplex(scene, garages: garages)
        func count(_ s: RenderScene, _ texture: String) -> Int { s.batches.filter { $0.baseTexture == texture }.count }
        XCTAssertLessThan(count(stripped, "concrete.rgb"), count(scene, "concrete.rgb"), "the pit building is concrete.rgb")
        XCTAssertEqual(count(stripped, "allborg-trees_n.rgb"), count(scene, "allborg-trees_n.rgb"))
        XCTAssertEqual(count(stripped, "tr-asphalt-aa-bw1_n.rgb"), count(scene, "tr-asphalt-aa-bw1_n.rgb"), "the road is not the building")
        XCTAssertGreaterThan(stripped.batches.count, scene.batches.count - 40)
    }
}
