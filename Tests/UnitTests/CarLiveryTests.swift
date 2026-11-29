// SPDX-License-Identifier: GPL-2.0-only
import XCTest
import simd
@testable import TORCSRender
import TORCSAssets

final class CarLiveryTests: XCTestCase {
    static let blue = SIMD3<Float>(0.2, 0.3, 0.8)
    static let red = SIMD3<Float>(0.8, 0.1, 0.1)

    /// Where the car's faces are in its picture: its left side, its right
    /// side and its top, each a strip, and a window let into the top.
    static let left = (u: Float(0.05) ... Float(0.95), v: Float(0.05) ... Float(0.30))
    static let right = (u: Float(0.05) ... Float(0.95), v: Float(0.35) ... Float(0.60))
    static let top = (u: Float(0.05) ... Float(0.95), v: Float(0.65) ... Float(0.95))
    static let window = (u: Float(0.40) ... Float(0.50), v: Float(0.75) ... Float(0.85))

    private func batch(_ quads: [(corners: [SIMD3<Float>], u: ClosedRange<Float>, v: ClosedRange<Float>)],
                       part: CarMaterials.Part) throws -> RenderBatch {
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], indices: [UInt32] = []
        for quad in quads {
            let first = UInt32(positions.count)
            let normal = simd_normalize(simd_cross(quad.corners[1] - quad.corners[0], quad.corners[3] - quad.corners[0]))
            positions += quad.corners
            normals += [normal, normal, normal, normal]
            uv += [SIMD2(quad.u.lowerBound, quad.v.lowerBound), SIMD2(quad.u.upperBound, quad.v.lowerBound),
                   SIMD2(quad.u.upperBound, quad.v.upperBound), SIMD2(quad.u.lowerBound, quad.v.upperBound)]
            indices += [first, first + 1, first + 2, first, first + 2, first + 3]
        }
        let mesh = try RenderMesh.build(positions: positions, normals: normals, uv0: uv, indices: indices)
        let state = ACRenderState(material: [0, 0, 0, 1, 0, 0, 0, 1, 0.2, 0.2, 0.2, 1, 0], texture: "box.rgb", flags: 8, alphaClamp: 0)
        return RenderBatch(mesh: mesh, baseTexture: "box.rgb", blends: false, isDeferred: false, alphaTestThreshold: nil,
                           culls: true, isDriver: false, sourceMaterial: state,
                           material: ResolvedMaterial(baseColour: SIMD4(1, 1, 1, 1), roughness: 0.4, metallic: 0), carPart: part)
    }

    /// A car as a box: four metres long, 1.8 wide, one high, its nose at
    /// positive x and its left at positive y.
    private func car(underside: Bool = false) throws -> RenderScene {
        var body = [
            // Left side, read from outside: the nose to the left.
            (corners: [SIMD3<Float>(2, 0.9, 0), SIMD3(-2, 0.9, 0), SIMD3(-2, 0.9, 1), SIMD3(2, 0.9, 1)], u: Self.left.u, v: Self.left.v),
            (corners: [SIMD3<Float>(-2, -0.9, 0), SIMD3(2, -0.9, 0), SIMD3(2, -0.9, 1), SIMD3(-2, -0.9, 1)], u: Self.right.u, v: Self.right.v),
            (corners: [SIMD3<Float>(-2, -0.9, 1), SIMD3(2, -0.9, 1), SIMD3(2, 0.9, 1), SIMD3(-2, 0.9, 1)], u: Self.top.u, v: Self.top.v),
        ]
        if underside {
            // The floor, drawn with a corner of the picture that is black.
            body.append((corners: [SIMD3<Float>(-2, 0.9, 0), SIMD3(2, 0.9, 0), SIMD3(2, -0.9, 0), SIMD3(-2, -0.9, 0)],
                         u: Float(0.0) ... Float(0.04), v: Float(0.0) ... Float(1.0)))
        }
        let glass = [(corners: [SIMD3<Float>(-0.2, -0.3, 1.01), SIMD3(0.2, -0.3, 1.01), SIMD3(0.2, 0.3, 1.01), SIMD3(-0.2, 0.3, 1.01)],
                      u: Self.window.u, v: Self.window.v)]
        return RenderScene(batches: [try batch(body, part: .paint), try batch(glass, part: .glass)],
                           minimum: SIMD3(-2, -0.9, 0), maximum: SIMD3(2, 0.9, 1.01))
    }

    /// The car's picture: paint all over, and whatever `draw` adds.
    private func picture(_ size: Int = 256, paint: SIMD3<Float> = CarLiveryTests.blue,
                         draw: (_ u: Float, _ v: Float) -> SIMD3<Float>? = { _, _ in nil }) throws -> TextureImage {
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        for j in 0 ..< size {
            for i in 0 ..< size {
                let c = draw((Float(i) + 0.5) / Float(size), (Float(j) + 0.5) / Float(size)) ?? paint
                for k in 0 ..< 3 { pixels[(j * size + i) * 4 + k] = UInt8((c[k] * 255).rounded()) }
            }
        }
        return try TextureImage(width: size, height: size, channels: 4, pixels: pixels)
    }

    private func colour(_ image: TextureImage, _ u: Float, _ v: Float) -> SIMD3<Float> {
        let i = min(Int(u * Float(image.width)), image.width - 1), j = min(Int(v * Float(image.height)), image.height - 1)
        let p = image.rgba8, at = (j * image.width + i) * 4
        return SIMD3(Float(p[at]), Float(p[at + 1]), Float(p[at + 2])) / 255
    }

    private let plain = CarLivery.Design(base: CarLiveryTests.red, accent: CarLiveryTests.red, trim: CarLiveryTests.red,
                                         pattern: .sill, number: 0)

    func testAnEntrantKeepsTheirColoursAndNoTwoNearbyShareThem() {
        XCTAssertEqual(CarLivery.design(entrant: 5), CarLivery.design(entrant: 5))
        let field = (1 ... 14).map { CarLivery.design(entrant: $0) }
        XCTAssertEqual(Set(field.map { "\($0.base)" }).count, 14, "fourteen cars, fourteen colours")
        XCTAssertEqual(Set(field.map(\.number)).count, 14)
        // Past the colours there are the patterns: no design twice in eighty.
        XCTAssertEqual(Set((1 ... 80).map { CarLivery.design(entrant: $0).signature }).count, 80)
        XCTAssertNotEqual(CarLivery.design(entrant: 1).pattern, CarLivery.design(entrant: 15).pattern)
        XCTAssertTrue((1 ... 80).allSatisfy { (1 ... 99).contains(CarLivery.design(entrant: $0).number) })
    }

    func testThePlayersChoiceIsTheirsAlone() throws {
        XCTAssertEqual(CarLivery.colourNames.count, 14)
        XCTAssertTrue((0 ..< 14).allSatisfy { CarLivery.colours($0) != nil })
        XCTAssertNil(CarLivery.colours(14))
        XCTAssertNil(CarLivery.design(colours: -1, pattern: .stripes, number: 1), "as painted")
        // The player takes the second driver's colours and the first's number.
        let player = try XCTUnwrap(CarLivery.design(colours: 1, pattern: .hoop, number: 7))
        XCTAssertEqual(player.base, CarLivery.design(entrant: 2).base)
        let field = (1 ... 15).map { CarLivery.design(entrant: $0, beside: player) }
        XCTAssertFalse(field.contains { $0.base == player.base }, "nobody else is in the player's colours")
        XCTAssertFalse(field.contains { $0.number == player.number }, "or has their number")
        XCTAssertEqual(field[0].number, 99)
        // Everybody else is as they were.
        for entrant in 3 ... 15 { XCTAssertEqual(field[entrant - 1], CarLivery.design(entrant: entrant)) }
        XCTAssertEqual(field[0].base, CarLivery.design(entrant: 1).base)
        XCTAssertEqual(try XCTUnwrap(CarLivery.design(colours: 0, pattern: .sill, number: 140)).number, 99)
    }

    func testThePictureIsLaidOutOnTheCar() throws {
        let scene = try car()
        XCTAssertEqual(CarLivery.atlas(of: scene), "box.rgb")
        let canvas = CarLivery.canvas(scene, atlas: "box.rgb", width: 256, height: 256)
        // The middle of the left side's strip is the middle of the left side.
        let index = Int(0.175 * 256) * 256 + 128
        XCTAssertTrue(canvas.paintable(index))
        XCTAssertEqual(canvas.x[index], 0, accuracy: 0.05)
        XCTAssertEqual(canvas.y[index], 0.9, accuracy: 0.01)
        XCTAssertEqual(canvas.z[index], 0.5, accuracy: 0.05)
        XCTAssertGreaterThan(canvas.ny[index], 100)
        // The window is the glass's, and what is between the strips nobody's.
        XCTAssertFalse(canvas.paintable(Int(0.80 * 256) * 256 + Int(0.45 * 256)))
        XCTAssertEqual(canvas.flags[Int(0.80 * 256) * 256 + Int(0.45 * 256)], 8)
        XCTAssertEqual(canvas.flags[Int(0.625 * 256) * 256 + 128], 0)
        XCTAssertEqual(canvas.nose - canvas.rear, 4, accuracy: 0.1)
        XCTAssertEqual(canvas.halfWidth, 0.9, accuracy: 0.02)
        XCTAssertEqual(canvas.roof - canvas.floor, 1, accuracy: 0.05)
        XCTAssertLessThan(canvas.sharedSides, 0.01)
        XCTAssertNotNil(canvas.door)
        XCTAssertNotNil(canvas.top)
    }

    func testPaintIsRepaintedStickersGoAndTheCarsOwnLinesStay() throws {
        let image = try picture { u, v in
            // White lettering on the left side, and a line between panels.
            if (0.30 ... 0.40).contains(u), (0.10 ... 0.14).contains(v) { return SIMD3(0.95, 0.95, 0.95) }
            if (0.700 ... 0.708).contains(u), Self.left.v.contains(v) { return SIMD3(0.1, 0.1, 0.12) }
            // The window's own grey.
            if Self.window.u.contains(u), Self.window.v.contains(v) { return SIMD3(0.5, 0.5, 0.5) }
            return nil
        }
        let prepared = try XCTUnwrap(CarLivery.Prepared(scene: try car(), atlas: "box.rgb", image: image))
        XCTAssertFalse(prepared.reading.busy)
        XCTAssertLessThan(simd_distance(prepared.reading.paints[0], Self.blue), 0.02)
        let painted = try XCTUnwrap(prepared.paint(plain))
        XCTAssertEqual(painted.width, 1024, "a picture of 256 is painted at 1024")
        XCTAssertLessThan(simd_distance(colour(painted, 0.2, 0.2), Self.red), 0.02, "paint is the new colour")
        XCTAssertLessThan(simd_distance(colour(painted, 0.35, 0.12), Self.red), 0.02, "the lettering is painted over")
        XCTAssertLessThan(colour(painted, 0.704, 0.2).max(), 0.3, "the panel line is still dark")
        XCTAssertLessThan(simd_distance(colour(painted, 0.45, 0.80), SIMD3(0.5, 0.5, 0.5)), 0.02, "the window is as it was")
        // Past the island's edge the picture is the edge's colour, not the old paint's.
        XCTAssertLessThan(simd_distance(colour(painted, 0.5, 0.325), Self.red), 0.02)
        XCTAssertLessThan(simd_distance(colour(painted, 0.5, 0.02), Self.red), 0.02)
    }

    func testWhereTwoPaintsMetThereIsNoLine() throws {
        // The right side yellow behind and blue ahead, a soft edge between;
        // darker yellow is neither, and would be a dark line down the door.
        let yellow = SIMD3<Float>(0.9, 0.85, 0.05), dark = SIMD3<Float>(0.1, 0.1, 0.1)
        let image = try picture { u, v in
            guard Self.right.v.contains(v) else { return nil }
            if u < 0.49 { return yellow }
            if u < 0.51 { return yellow + (dark - yellow) * 0.45 }
            return u < 0.7 ? dark : nil
        }
        let prepared = try XCTUnwrap(CarLivery.Prepared(scene: try car(), atlas: "box.rgb", image: image))
        XCTAssertEqual(prepared.reading.paints.count, 2, "blue and yellow; the dark is not a paint")
        let painted = try XCTUnwrap(prepared.paint(plain))
        XCTAssertLessThan(simd_distance(colour(painted, 0.3, 0.47), Self.red), 0.02)
        XCTAssertLessThan(simd_distance(colour(painted, 0.8, 0.47), Self.red), 0.02)
    }

    func testAWindowPaintedOnThePictureStaysAWindow() throws {
        // A window on the left side, grey running to nearly white across
        // it, a black line round it: a twentieth of the car and more.
        let image = try picture { u, v in
            guard (0.25 ... 0.75).contains(u), (0.12 ... 0.26).contains(v) else { return nil }
            if u < 0.26 || u > 0.74 || v < 0.13 || v > 0.25 { return SIMD3(0.03, 0.03, 0.04) }
            let grey = 0.70 + 0.16 * (u - 0.26) / 0.48
            return SIMD3(repeating: grey)
        }
        let prepared = try XCTUnwrap(CarLivery.Prepared(scene: try car(), atlas: "box.rgb", image: image))
        XCTAssertEqual(prepared.reading.paints.count, 1, "grey is not a second paint")
        let painted = try XCTUnwrap(prepared.paint(plain))
        XCTAssertLessThan(simd_distance(colour(painted, 0.30, 0.19), SIMD3(repeating: 0.713)), 0.03, "its dark end is as it was")
        XCTAssertLessThan(simd_distance(colour(painted, 0.72, 0.19), SIMD3(repeating: 0.853)), 0.03, "and its light end")
        XCTAssertLessThan(colour(painted, 0.254, 0.19).max(), 0.2, "and the line round it")
        XCTAssertLessThan(simd_distance(colour(painted, 0.15, 0.19), Self.red), 0.02, "the door beside it is repainted")
    }

    func testALineDrawnJustOutsideAnIslandStays() throws {
        // Between the strips nothing is drawn with the picture, but it is
        // read there between texels: a black line stays, old paint goes.
        let image = try picture { _, v in (0.305 ... 0.315).contains(v) ? SIMD3(0.02, 0.02, 0.02) : nil }
        let prepared = try XCTUnwrap(CarLivery.Prepared(scene: try car(), atlas: "box.rgb", image: image))
        let painted = try XCTUnwrap(prepared.paint(plain))
        XCTAssertLessThan(colour(painted, 0.5, 0.311).max(), 0.1)
        XCTAssertLessThan(simd_distance(colour(painted, 0.5, 0.33), Self.red), 0.02)
    }

    func testAGreyWithALittleBlueInItIsAGrey() {
        XCTAssertFalse(CarLivery.coloured(SIMD3(55, 63, 67) / 255))
        XCTAssertTrue(CarLivery.coloured(SIMD3(0.9, 0.2, 0.1)))
        XCTAssertEqual(CarLivery.kind(SIMD3(55, 63, 67) / 255), 2)
        XCTAssertEqual(CarLivery.kind(SIMD3(0.03, 0.03, 0.04)), 1)
        XCTAssertEqual(CarLivery.kind(SIMD3(0.95, 0.95, 0.95)), 3)
    }

    func testAPicturesBlackIsNotTheCarsPaint() throws {
        // The floor is drawn with a black strip that is stretched over it.
        let image = try picture { u, _ in u < 0.045 ? SIMD3(0, 0, 0) : nil }
        let prepared = try XCTUnwrap(CarLivery.Prepared(scene: try car(underside: true), atlas: "box.rgb", image: image))
        XCTAssertLessThan(simd_distance(prepared.reading.paints[0], Self.blue), 0.02)
        let painted = try XCTUnwrap(prepared.paint(plain))
        XCTAssertLessThan(colour(painted, 0.02, 0.5).max(), 0.05, "the floor stays black")
    }

    func testTheNumberReadsFromOutsideOnBothDoors() throws {
        let prepared = try XCTUnwrap(CarLivery.Prepared(scene: try car(), atlas: "box.rgb", image: try picture(512)))
        let canvas = prepared.canvas
        let door = try XCTUnwrap(canvas.door)
        var design = plain
        design.number = 7
        let painted = try XCTUnwrap(prepared.paint(design))
        let pixels = painted.rgba8
        // A seven's foot is at the reader's left. On the left of the car
        // that is toward the nose, and on the right toward the tail.
        var foot: [Bool: (sum: Float, count: Float)] = [true: (0, 0), false: (0, 0)]
        var white = 0
        for index in canvas.flags.indices where canvas.paintable(index) && abs(Int(canvas.ny[index])) > 100 {
            let offset = SIMD2(canvas.x[index] - door.centre.x, canvas.z[index] - door.centre.y)
            guard simd_length(offset) < door.radius - 0.04 else { continue }
            let c = SIMD3(Float(pixels[index * 4]), Float(pixels[index * 4 + 1]), Float(pixels[index * 4 + 2])) / 255
            if c.min() > 0.8 { white += 1 }
            guard c.max() < 0.2, offset.y < -0.25 * door.radius else { continue }
            let side = canvas.y[index] > 0
            foot[side] = (foot[side]!.sum + offset.x, foot[side]!.count + 1)
        }
        XCTAssertGreaterThan(white, 1000, "the figures stand on a white disc")
        XCTAssertGreaterThan(foot[true]!.count, 20)
        XCTAssertGreaterThan(foot[false]!.count, 20)
        XCTAssertGreaterThan(foot[true]!.sum / foot[true]!.count, 0.01, "left side: the foot is toward the nose")
        XCTAssertLessThan(foot[false]!.sum / foot[false]!.count, -0.01, "right side: the foot is toward the tail")
    }

    func testFiguresAreStrokes() {
        // A one is a stem; beside it there is nothing.
        XCTAssertLessThan(CarLivery.distance(toNumber: 1, at: SIMD2(0.04, 0)), 0.03)
        XCTAssertGreaterThan(CarLivery.distance(toNumber: 1, at: SIMD2(-0.25, -0.3)), 0.15)
        // Two figures stand side by side about the middle.
        XCTAssertGreaterThan(CarLivery.distance(toNumber: 11, at: SIMD2(0, 0)), 0.1)
        XCTAssertLessThan(CarLivery.distance(toNumber: 11, at: SIMD2(0.37, 0)), 0.04)
        XCTAssertLessThan(CarLivery.distance(toNumber: 11, at: SIMD2(-0.29, 0)), 0.04)
    }

    func testSmallPicturesAreMadeLarger() {
        XCTAssertEqual(CarLivery.enlargement(of: 256), 4)
        XCTAssertEqual(CarLivery.enlargement(of: 512), 2)
        XCTAssertEqual(CarLivery.enlargement(of: 1024), 1)
        XCTAssertEqual(CarLivery.enlargement(of: 2048), 1)
    }

    func testAColouredPaintIsKnownInShadeAndAGreyOneOnlyNearItsTone() {
        XCTAssertEqual(try XCTUnwrap(CarLivery.shade(of: Self.blue * 0.5, paint: Self.blue)), 0.5, accuracy: 0.01)
        XCTAssertNil(CarLivery.shade(of: Self.blue * 0.2, paint: Self.blue), "deep shade is as dark whatever the paint")
        XCTAssertNil(CarLivery.shade(of: SIMD3(0.95, 0.95, 0.95), paint: Self.blue))
        let white = SIMD3<Float>(0.93, 0.93, 0.93)
        XCTAssertNotNil(CarLivery.shade(of: white * 0.9, paint: white))
        XCTAssertNil(CarLivery.shade(of: white * 0.4, paint: white), "a grey grille on a white car is not its paint")
    }

    func testBodyAboutACockpitIsBodyAndAWiperIsNotAWindow() {
        XCTAssertEqual(CarMaterials.part(name: "BODYCOCKPIT_s_0", texture: "car3-trb1.rgb", isDriver: false), .paint)
        XCTAssertEqual(CarMaterials.part(name: "COCKPITINSI_s_1", texture: "car3-trb1.rgb", isDriver: false), .interior)
        XCTAssertEqual(CarMaterials.part(name: "BODYINTERIOR001_s_5", texture: "155-DTM.rgb", isDriver: false), .interior)
        XCTAssertEqual(CarMaterials.part(name: "WIPER_s_5", texture: "car1-trb1.rgb", isDriver: false), .paint)
        XCTAssertEqual(CarMaterials.part(name: "WICOCKPITWI_s_1", texture: "car4-trb1.rgb", isDriver: false), .glass)
    }
}
