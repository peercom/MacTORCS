// SPDX-License-Identifier: GPL-2.0-only
import XCTest
import simd
import TORCSTrackMesh
import TORCSMaterials
import TORCSRender

/// What is in a garage: its crew, its kit, and the sheets they are drawn from.
final class PitFurnishingTests: XCTestCase {
    /// At the origin, x to the right and facing +y.
    private let ground = PitFurnishing.Frame(origin: .zero, right: SIMD3(1, 0, 0), front: SIMD3(0, 1, 0))

    private func assertFacesAgreeWithNormals(_ g: GeneratedGeometry, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(g.positions.count, g.normals.count, file: file, line: line)
        XCTAssertEqual(g.positions.count, g.uv0.count, file: file, line: line)
        var wrong = 0
        for i in stride(from: 0, to: g.indices.count, by: 3) {
            let a = g.positions[Int(g.indices[i])], b = g.positions[Int(g.indices[i + 1])], c = g.positions[Int(g.indices[i + 2])]
            let stored = g.normals[Int(g.indices[i])] + g.normals[Int(g.indices[i + 1])] + g.normals[Int(g.indices[i + 2])]
            if simd_dot(simd_cross(b - a, c - a), stored) <= 0 { wrong += 1 }
        }
        XCTAssertEqual(wrong, 0, "triangles wound against their normals", file: file, line: line)
    }

    private func assertInside(_ g: GeneratedGeometry, _ region: PitFurnishing.Region, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(g.uv0.allSatisfy { $0.x > region.origin.x && $0.x < region.origin.x + region.size.x
                                           && $0.y > region.origin.y && $0.y < region.origin.y + region.size.y }, file: file, line: line)
    }

    // MARK: - Figures

    func testAFigureStandsOnTheGroundAndIsItsHeight() {
        for pose in PitFurnishing.Pose.allCases {
            var g = GeneratedGeometry()
            PitFurnishing.figure(&g, in: ground, pose: pose, colourway: 2, height: 1.8)
            let top = g.positions.map(\.z).max()!
            if pose == .seated {
                // On a stool seventy-odd centimetres up, feet on its rail.
                XCTAssertEqual(g.positions.map(\.z).min()!, 0.32, accuracy: 0.01)
                XCTAssertGreaterThan(top, 1.65); XCTAssertLessThan(top, 1.8)
                continue
            }
            XCTAssertEqual(g.positions.map(\.z).min()!, 0, accuracy: 0.005, "\(pose) stands on the ground")
            if pose == .crouching {
                XCTAssertGreaterThan(top, 1.0); XCTAssertLessThan(top, 1.35)
            } else {
                // The crown of the helmet is a little over the height.
                XCTAssertGreaterThan(top, 1.8); XCTAssertLessThan(top, 1.9)
            }
            // A few hundred triangles: a figure, not a card and not a model.
            XCTAssertGreaterThan(g.triangleCount, 250, "\(pose)"); XCTAssertLessThan(g.triangleCount, 520, "\(pose)")
            assertFacesAgreeWithNormals(g)
            XCTAssertTrue(g.normals.allSatisfy { abs(simd_length($0) - 1) < 1e-3 })
            // No wider than a man with his elbows out, and all of its own
            // team's column of the sheet.
            XCTAssertLessThan(g.positions.map { abs($0.x) }.max()!, 0.48)
            assertInside(g, (SIMD2(0.5, 0), SIMD2(0.25, 1)))
        }
    }

    func testAFigureIsScaledAndTurnedWithItsFrame() {
        var tall = GeneratedGeometry(), short = GeneratedGeometry(), turned = GeneratedGeometry()
        PitFurnishing.figure(&tall, in: ground, pose: .standing, colourway: 0, height: 1.9)
        PitFurnishing.figure(&short, in: ground, pose: .standing, colourway: 0, height: 1.7)
        XCTAssertEqual(tall.positions.map(\.z).max()! / short.positions.map(\.z).max()!, 1.9 / 1.7, accuracy: 1e-3)
        // Crouching, the hands are out in front; turned about, behind.
        PitFurnishing.figure(&turned, in: ground.moved(SIMD3(3, 4, 0.5)).turned(.pi), pose: .crouching, colourway: 0)
        XCTAssertEqual(turned.positions.map(\.z).min()!, 0.5, accuracy: 0.005)
        XCTAssertLessThan(turned.positions.map(\.y).min()!, 4 - 0.55)
        XCTAssertGreaterThan(turned.positions.map(\.y).max()!, 4 + 0.2)
        XCTAssertEqual(turned.positions.map(\.x).reduce(0, +) / Float(turned.positions.count), 3, accuracy: 0.05)
    }

    func testEveryPartOfAFigureIsOnItsOwnPartOfTheSheet() {
        // The four parts of a team's column do not overlap and fill it.
        for team in 0 ..< PitFurnishing.colourways {
            let parts = PitFurnishing.Part.allCases.map { PitFurnishing.crew($0, colourway: team) }
            XCTAssertEqual(parts.reduce(Float(0)) { $0 + $1.size.x * $1.size.y }, 0.25, accuracy: 1e-5)
            XCTAssertTrue(parts.allSatisfy { $0.origin.x >= Float(team) / 4 - 1e-6 && $0.origin.x + $0.size.x <= Float(team + 1) / 4 + 1e-6 })
        }
        XCTAssertEqual(PitFurnishing.crew(.helmet, colourway: 5).origin.x, 0.25, accuracy: 1e-6, "teams come round again")
        // And the recipe that paints the sheet divides it the same way.
        XCTAssertEqual(PitFurnishing.colourways, MaterialRecipes.crewColours.count)
        XCTAssertEqual(PitFurnishing.crew(.helmet, colourway: 0).origin.y, MaterialRecipes.crewRows.helmet)
        XCTAssertEqual(PitFurnishing.crew(.suit, colourway: 0).origin.y, MaterialRecipes.crewRows.suit)
        XCTAssertEqual(PitFurnishing.crew(.sleeve, colourway: 0).size.y, MaterialRecipes.crewRows.suit)
        XCTAssertEqual(PitFurnishing.glove, MaterialRecipes.crewGlove); XCTAssertEqual(PitFurnishing.boot, MaterialRecipes.crewBoot)
        XCTAssertEqual(PitFurnishing.kit, MaterialRecipes.kitCells)
    }

    // MARK: - Kit

    func testTyresStandInStacksBareOrBlanketed() {
        var bare = GeneratedGeometry(), wrapped = GeneratedGeometry()
        PitFurnishing.tyreStack(&bare, in: ground, count: 4, blanketed: false)
        PitFurnishing.tyreStack(&wrapped, in: ground, count: 3, blanketed: true)
        XCTAssertEqual(bare.positions.map(\.z).max()!, 4 * 0.31, accuracy: 0.01)
        XCTAssertEqual(wrapped.positions.map(\.z).max()!, 3 * 0.31, accuracy: 0.01)
        XCTAssertEqual(bare.positions.map { simd_length(SIMD2($0.x, $0.y)) }.max()!, 0.33, accuracy: 1e-4)
        assertFacesAgreeWithNormals(bare); assertFacesAgreeWithNormals(wrapped)
        // A blanketed stack is all blanket; a bare one is tread, and the
        // top tyre's wheel on top.
        assertInside(wrapped, PitFurnishing.kitCell("blanket"))
        let tread = PitFurnishing.kitCell("tyre"), top = PitFurnishing.kitCell("tyre-top")
        let onTop = bare.uv0.indices.filter { bare.normals[$0].z > 0.99 }
        XCTAssertFalse(onTop.isEmpty)
        XCTAssertTrue(onTop.allSatisfy { bare.uv0[$0].x > top.origin.x && bare.uv0[$0].x < top.origin.x + top.size.x })
        XCTAssertTrue(bare.uv0.indices.filter { bare.normals[$0].z < 0.99 }
            .allSatisfy { bare.uv0[$0].x > tread.origin.x && bare.uv0[$0].x < tread.origin.x + tread.size.x })
        XCTAssertLessThan(bare.triangleCount, 300)
    }

    func testEveryThingOfTheKitIsWoundRightAndOnTheSheet() {
        let makers: [(String, (inout GeneratedGeometry) -> Void)] = [
            ("cabinet", { PitFurnishing.cabinet(&$0, in: self.ground) }),
            ("bench", { PitFurnishing.bench(&$0, in: self.ground, units: 4, seed: 7) }),
            ("bottle", { PitFurnishing.bottle(&$0, in: self.ground) }),
            ("drum", { PitFurnishing.drum(&$0, in: self.ground) }),
            ("extinguisher", { PitFurnishing.extinguisher(&$0, in: self.ground) }),
            ("jack", { PitFurnishing.jack(&$0, in: self.ground) }),
        ]
        for (name, make) in makers {
            var g = GeneratedGeometry()
            make(&g)
            XCTAssertFalse(g.isEmpty, name)
            assertFacesAgreeWithNormals(g)
            XCTAssertGreaterThanOrEqual(g.positions.map(\.z).min()!, -1e-4, name)
            XCTAssertTrue(g.uv0.allSatisfy { $0.x > 0 && $0.x < 1 && $0.y > 0 && $0.y < 1 }, name)
            XCTAssertLessThan(g.triangleCount, 260, name)
        }
        var bottle = GeneratedGeometry(), drum = GeneratedGeometry()
        PitFurnishing.bottle(&bottle, in: ground); PitFurnishing.drum(&drum, in: ground)
        XCTAssertEqual(bottle.positions.map(\.z).max()!, 1.45, accuracy: 1e-4)
        XCTAssertEqual(drum.positions.map(\.z).max()!, 0.88, accuracy: 1e-4)
        assertInside(bottle, PitFurnishing.kitCell("bottle"))
        // Sixteen cells, four by four, the first at the top left.
        XCTAssertEqual(PitFurnishing.kit.count, 16)
        XCTAssertEqual(PitFurnishing.kitCell("drawers").origin, SIMD2(0, 0.75))
        XCTAssertEqual(PitFurnishing.kitCell("lamp").origin, SIMD2(0.75, 0))
    }

    // MARK: - A garage's contents

    private func layout(number: Int, rise: Float = 0) throws -> PitGeneration.Layout {
        let floor: [SIMD3<Float>] = [SIMD3(0, 0, 0), SIMD3(15, 0, rise), SIMD3(15, 7, rise), SIMD3(0, 7, 0)]
        return try XCTUnwrap(PitGeneration.Layout(PitGeneration.Garage(floor: floor), number: number, parameters: .init()))
    }

    func testAGarageInUseHasItsCrewAndItsKitInsideIt() throws {
        let l = try layout(number: 1), room = try XCTUnwrap(l.room)
        XCTAssertEqual(room.open, [0, 1, 2])
        let contents = PitFurnishing.furnish(room, in: l.frame, number: 1)
        XCTAssertFalse(contents.crew.isEmpty); XCTAssertFalse(contents.kit.isEmpty)
        assertFacesAgreeWithNormals(contents.crew); assertFacesAgreeWithNormals(contents.kit)
        // Five or six of a crew, and a garage's worth of kit, in a few
        // thousand triangles.
        XCTAssertGreaterThan(contents.crew.triangleCount, 5 * 250); XCTAssertLessThan(contents.crew.triangleCount, 6 * 520)
        XCTAssertGreaterThan(contents.kit.triangleCount, 1000); XCTAssertLessThan(contents.kit.triangleCount, 4500)
        // The garage faces -y with its left end at x = 0: everything is
        // between its walls, behind its door line and in front of its
        // back, on its floor or sunk a little in it where it rises.
        for g in [contents.crew, contents.kit] {
            XCTAssertGreaterThan(g.positions.map(\.x).min()!, room.left); XCTAssertLessThan(g.positions.map(\.x).max()!, room.right)
            XCTAssertGreaterThan(g.positions.map(\.y).min()!, -room.front - 0.02); XCTAssertLessThan(g.positions.map(\.y).max()!, -room.back)
            XCTAssertGreaterThan(g.positions.map(\.z).min()!, room.sill - 1e-3)
            XCTAssertLessThan(g.positions.map(\.z).max()!, 2.9, "under the doors' rolls")
        }
        // The same garage is furnished the same way each time, the first
        // team's in the first team's colours and the fourth garage's, the
        // next team's, in the next.
        XCTAssertEqual(PitFurnishing.furnish(room, in: l.frame, number: 1), contents)
        assertInside(contents.crew, (SIMD2(0, 0), SIMD2(0.25, 1)))
        let next = try layout(number: 4)
        assertInside(PitFurnishing.furnish(try XCTUnwrap(next.room), in: next.frame, number: 4).crew, (SIMD2(0.25, 0), SIMD2(0.25, 1)))
        // Without its crew it is its kit alone.
        let unmanned = PitFurnishing.furnish(room, in: l.frame, number: 1, crew: false)
        XCTAssertTrue(unmanned.crew.isEmpty); XCTAssertEqual(unmanned.kit, contents.kit)
    }

    func testTheCarsBayIsKeptClear() throws {
        let l = try layout(number: 1), room = try XCTUnwrap(l.room)
        let kit = PitFurnishing.furnish(room, in: l.frame, number: 1).kit
        // Nothing of the kit stands in the middle of the middle bay but
        // what is against the back wall: that is where the car comes in.
        let bay = room.bays[1], middle = (bay.lowerBound + bay.upperBound) / 2
        XCTAssertFalse(kit.positions.contains { abs($0.x - middle) < 1.0 && $0.y < -room.back - 1.2 })
    }

    func testAGarageOfTwoBaysIsFurnishedToo() throws {
        // Eleven metres: two bays, the car's and one for everything else.
        let floor: [SIMD3<Float>] = [SIMD3(0, 0, 0), SIMD3(11, 0, 0), SIMD3(11, 7, 0), SIMD3(0, 7, 0)]
        let l = try XCTUnwrap(PitGeneration.Layout(PitGeneration.Garage(floor: floor), number: 1, parameters: .init()))
        let room = try XCTUnwrap(l.room)
        XCTAssertEqual(room.bays.count, 2); XCTAssertEqual(room.open, [0, 1])
        let contents = PitFurnishing.furnish(room, in: l.frame, number: 1)
        XCTAssertGreaterThan(contents.crew.triangleCount, 4 * 250)
        XCTAssertGreaterThan(contents.kit.triangleCount, 1000)
        for g in [contents.crew, contents.kit] {
            XCTAssertGreaterThan(g.positions.map(\.x).min()!, room.left); XCTAssertLessThan(g.positions.map(\.x).max()!, room.right)
            XCTAssertGreaterThan(g.positions.map(\.y).min()!, -room.front - 0.02); XCTAssertLessThan(g.positions.map(\.y).max()!, -room.back)
        }
        // Tyres and bench share a bay; the other is the car's and clear.
        let car = [0, 1].first { k in
            let middle = (room.bays[k].lowerBound + room.bays[k].upperBound) / 2
            return !contents.kit.positions.contains { abs($0.x - middle) < 1.0 }
        }
        XCTAssertNotNil(car)
    }

    func testAGarageWithADoorPartRaisedHasALittleUnderIt() throws {
        let l = try layout(number: 5), room = try XCTUnwrap(l.room)
        XCTAssertEqual(room.open, [1])
        let contents = PitFurnishing.furnish(room, in: l.frame, number: 5)
        XCTAssertFalse(contents.kit.isEmpty)
        XCTAssertLessThan(contents.kit.triangleCount, 900)
        for g in [contents.crew, contents.kit] where !g.isEmpty {
            XCTAssertGreaterThan(g.positions.map(\.x).min()!, room.left); XCTAssertLessThan(g.positions.map(\.x).max()!, room.right)
            XCTAssertLessThan(g.positions.map(\.y).max()!, -room.back)
        }
        // A shut garage has no room and nothing in it.
        XCTAssertNil(try layout(number: 3).room)
    }

    func testContentsStandOnAClimbingFloor() throws {
        let l = try layout(number: 1, rise: 1.5), room = try XCTUnwrap(l.room)
        let contents = PitFurnishing.furnish(room, in: l.frame, number: 1)
        // Each thing's foot is on the lane's slope where it stands, not on
        // the level of the garage's low end.
        for g in [contents.crew, contents.kit] {
            XCTAssertTrue(g.positions.allSatisfy { $0.z > $0.x * 0.1 + room.sill - 1e-3 })
            XCTAssertLessThan(g.positions.map { $0.z - $0.x * 0.1 }.min()!, room.sill + 0.6)
        }
        XCTAssertGreaterThan(contents.kit.positions.map(\.z).max()!, 2.0)
    }

    // MARK: - The sheets

    private func texel(_ material: GeneratedMaterial, _ map: KeyPath<GeneratedMaterial, [UInt8]>, u: Float, v: Float) -> SIMD3<Float> {
        let size = material.size
        let x = min(Int(u * Float(size)), size - 1), y = min(Int((1 - v) * Float(size)), size - 1)
        let bytes = material[keyPath: map], at = (y * size + x) * 4
        return SIMD3(Float(bytes[at]), Float(bytes[at + 1]), Float(bytes[at + 2])) / 255
    }

    func testTheCrewsSheetIsFourTeamsInTheirColours() throws {
        let sheet = try MaterialRecipes.generate("pit-crew", size: 512, seed: 1)
        XCTAssertEqual(sheet.worldSize, 1)
        func at(_ part: PitFurnishing.Part, _ team: Int, _ s: Float, _ t: Float, _ map: KeyPath<GeneratedMaterial, [UInt8]> = \.albedo) -> SIMD3<Float> {
            let r = PitFurnishing.crew(part, colourway: team)
            return texel(sheet, map, u: r.origin.x + r.size.x * s, v: r.origin.y + r.size.y * t)
        }
        // Plain cloth low on the front of the suit: red, blue, black, white.
        let cloth = (0 ..< 4).map { at(.suit, $0, 0.40, 0.25) }
        XCTAssertGreaterThan(cloth[0].x, cloth[0].y * 2); XCTAssertGreaterThan(cloth[1].z, cloth[1].x * 2)
        XCTAssertLessThan(cloth[2].max(), 0.30); XCTAssertGreaterThan(cloth[3].min(), 0.6)
        for team in 0 ..< 4 {
            // The visor is dark and smooth; the shell beside it is neither
            // as dark nor as smooth as glass, but smoother than cloth.
            XCTAssertLessThan(at(.helmet, team, 0.5, 0.585).max(), 0.2)
            XCTAssertLessThan(at(.helmet, team, 0.5, 0.585, \.orm).y, 0.25)
            XCTAssertLessThan(at(.helmet, team, 0.15, 0.5, \.orm).y, 0.5)
            XCTAssertGreaterThan(at(.suit, team, 0.40, 0.25, \.orm).y, 0.7)
            // Gloves and boots are black, whatever the team.
            XCTAssertLessThan(at(.sleeve, team, 0.1, PitFurnishing.glove * 0.4).max(), 0.25)
            XCTAssertLessThan(at(.leg, team, 0.1, PitFurnishing.boot * 0.5).max(), 0.25)
            // The trim runs down the outside of a sleeve and of a leg, and
            // is not the cloth's colour.
            let stripe = at(.leg, team, 0.25, 0.85), beside = at(.leg, team, 0.05, 0.85)
            XCTAssertGreaterThan(simd_distance(stripe, beside), 0.2, "team \(team)")
        }
    }

    func testTheKitsSheetHasAThingToACell() throws {
        let sheet = try MaterialRecipes.generate("pit-kit", size: 512, seed: 1)
        XCTAssertEqual(sheet.worldSize, 1)
        func at(_ name: String, _ s: Float, _ t: Float, _ map: KeyPath<GeneratedMaterial, [UInt8]> = \.albedo) -> SIMD3<Float> {
            let r = PitFurnishing.kitCell(name)
            return texel(sheet, map, u: r.origin.x + r.size.x * s, v: r.origin.y + r.size.y * t)
        }
        // Lacquered drawers with a bright pull along the top of each.
        let face = at("drawers", 0.5, 0.10), pull = at("drawers", 0.5, 0.195)
        XCTAssertGreaterThan(face.x, face.y * 2.5); XCTAssertGreaterThan(pull.min(), 0.55)
        // A beech top; black rubber; a pale lamp; a dark screen with lit rows.
        let wood = at("worktop", 0.5, 0.5)
        XCTAssertGreaterThan(wood.x, wood.y); XCTAssertGreaterThan(wood.y, wood.z)
        XCTAssertLessThan(at("tyre", 0.05, 0.5).max(), 0.3)
        XCTAssertGreaterThan(at("lamp", 0.5, 0.5).min(), 0.8)
        XCTAssertLessThan(at("screen", 0.5, 0.96).max(), 0.2)
        var lit = 0
        for k in 0 ..< 200 where at("screen", 0.15 + Float(k % 20) * 0.04, 0.15 + Float(k / 20) * 0.075).max() > 0.5 { lit += 1 }
        XCTAssertGreaterThan(lit, 10)
        // A drum is red with a white label; a bottle black under a pale shoulder.
        XCTAssertGreaterThan(at("drum", 0.1, 0.2).x, at("drum", 0.1, 0.2).y * 2.5)
        XCTAssertGreaterThan(at("drum", 0.6, 0.42).min(), 0.6)
        XCTAssertLessThan(at("bottle", 0.1, 0.3).max(), 0.3); XCTAssertGreaterThan(at("bottle", 0.1, 0.85).min(), 0.5)
        // The wheel in the middle of a tyre seen from above is bright at
        // its lip and the tyre round it is black, with yellow on it.
        XCTAssertGreaterThan(at("tyre-top", 0.5 + 0.285, 0.5).min(), 0.55)
        XCTAssertLessThan(at("tyre-top", 0.5 + 0.34, 0.5).max(), 0.3)
        var yellow = 0
        for k in 0 ..< 360 {
            let a = Float(k) * .pi / 180, c = at("tyre-top", 0.5 + cos(a) * 0.39, 0.5 + sin(a) * 0.39)
            if c.x > 0.6, c.z < 0.4 { yellow += 1 }
        }
        XCTAssertGreaterThan(yellow, 60); XCTAssertLessThan(yellow, 300)
        // No relief is drawn across the join of two cells.
        let join = texel(sheet, \.normal, u: 0.25, v: 0.5)
        XCTAssertEqual(join.x, 0.5, accuracy: 0.03); XCTAssertEqual(join.y, 0.5, accuracy: 0.03)
    }

    func testAGarageFloorIsGreyAndSeesLittleSky() throws {
        let floor = try MaterialRecipes.generate("garage-floor", size: 256, seed: 1)
        XCTAssertEqual(floor.worldSize, 3)
        var colour = SIMD3<Float>.zero, occlusion: Float = 0, roughness: Float = 0
        let n = floor.size * floor.size
        for i in 0 ..< n {
            colour += SIMD3(Float(floor.albedo[i * 4]), Float(floor.albedo[i * 4 + 1]), Float(floor.albedo[i * 4 + 2])) / 255
            occlusion += Float(floor.orm[i * 4]) / 255; roughness += Float(floor.orm[i * 4 + 1]) / 255
        }
        colour /= Float(n); occlusion /= Float(n); roughness /= Float(n)
        // Neither blue nor brown, and not black.
        XCTAssertEqual(colour.x, colour.z, accuracy: 0.04); XCTAssertGreaterThan(colour.y, 0.35)
        // Under a roof: about half the sky's light, and matt enough not to
        // mirror what it cannot see.
        XCTAssertLessThan(occlusion, 0.5); XCTAssertGreaterThan(occlusion, 0.3)
        XCTAssertGreaterThan(roughness, 0.75)
    }

    func testTheSetsAreBoundByTheNamesTheGaragesAreMadeUnder() {
        XCTAssertEqual(MaterialLibrary.material(for: "pit-crew.rgb"), "pit-crew")
        XCTAssertEqual(MaterialLibrary.material(for: "pit-kit.rgb"), "pit-kit")
        XCTAssertEqual(MaterialLibrary.material(for: "pit-lamps.rgb"), "pit-kit")
        XCTAssertEqual(MaterialLibrary.material(for: "pit-floor.rgb"), "garage-floor")
        XCTAssertEqual(MaterialLibrary.material(for: "pit-interior.rgb"), "blockwork")
        for name in ["pit-crew", "pit-kit", "garage-floor"] { XCTAssertTrue(MaterialRecipes.all.contains(name), name) }
        XCTAssertEqual(MaterialLibrary.macroVariation(for: "pit-crew"), 0); XCTAssertEqual(MaterialLibrary.macroVariation(for: "pit-kit"), 0)
    }
}
