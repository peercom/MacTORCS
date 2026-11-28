// SPDX-License-Identifier: GPL-2.0-only
import Foundation
import simd
import TORCSAssets
import TORCSTrack
import TORCSTrackMesh

/// Turns generated track surfaces into render batches, and removes the baked
/// ones they replace.
///
/// Shared by the interactive session and `torcs-rendershot` so the two cannot
/// disagree about what a generated circuit looks like.
public enum TrackSurfaceAssembly {
    /// Removes trackgen's output from a baked scene. Every `tr-*` texture is a
    /// road, side, curb or barrier strip that TORCS's `trackgen` emitted from
    /// the same segment model the generator reads, so nothing authored by hand
    /// is lost: trees, buildings and furniture use other names.
    ///
    /// The `tr-` prefix is Aalborg's: trackgen bakes each strip under the
    /// texture its surface declares, and other circuits' surfaces declare
    /// `road1.rgb` or `gconcrete.rgb`. `surfaceTextures` are the textures of
    /// every surface the track's segments and barriers use, from the track
    /// XML; a baked batch under one of them is trackgen's, on any circuit.
    public static func strippingTrackgen(_ scene: RenderScene, surfaceTextures: Set<String> = []) -> RenderScene {
        let surfaces = Set(surfaceTextures.map { ($0 as NSString).lastPathComponent.lowercased() })
        return removing(from: scene) { batch in
            let texture = ((batch.baseTexture ?? "") as NSString).lastPathComponent.lowercased()
            // Road, sides and barriers carry trackgen's `tr-` prefix; the pit
            // building and its walls carry the pit wall surface's own name.
            // Both are trackgen output and both are generated here instead.
            return texture.hasPrefix("tr-") || texture.contains("tarmac-wall") || surfaces.contains(texture)
        }
    }

    /// Removes the baked pit complex: trackgen extrudes the pit building
    /// from the same pit model the garages come from, under the pit wall
    /// surface's texture, so any baked batch whose bounds overlap a garage
    /// footprint is that building or its walls. Lamp posts beside the lane
    /// stand in front of the footprints and survive.
    public static func strippingPitComplex(_ scene: RenderScene, garages: [PitGeneration.Garage]) -> RenderScene {
        guard !garages.isEmpty else { return scene }
        let boxes = garages.map { g -> (SIMD2<Float>, SIMD2<Float>) in
            let xs = g.floor.map(\.x), ys = g.floor.map(\.y)
            return (SIMD2(xs.min()! - 0.5, ys.min()! - 0.5), SIMD2(xs.max()! + 0.5, ys.max()! + 0.5))
        }
        return removing(from: scene) { batch in
            guard !batch.swaysInWind, !batch.paintsRoadMarkings else { return false }
            let t = batch.mesh.transform
            let c4 = t * SIMD4(batch.mesh.center, 1)
            let c = SIMD2(c4.x, c4.y)
            let r = batch.mesh.radius
            // A batch whose centre lies inside a footprint, or whose bounding
            // circle is mostly inside one: the building's long walls have
            // centres between garages, so the circle test is needed too.
            return boxes.contains { box in
                let inside = c.x >= box.0.x && c.x <= box.1.x && c.y >= box.0.y && c.y <= box.1.y
                if inside { return true }
                let nearest = simd_clamp(c, box.0, box.1)
                return simd_distance(nearest, c) < r * 0.5
            }
        }
    }

    /// Removes batches, keeping the tree faces' batch indices valid.
    static func removing(from scene: RenderScene, where drop: (RenderBatch) -> Bool) -> RenderScene {
        var kept: [RenderBatch] = [], remap: [Int: Int] = [:]
        for (index, batch) in scene.batches.enumerated() where !drop(batch) {
            remap[index] = kept.count
            kept.append(batch)
        }
        var result = RenderScene(batches: kept, minimum: scene.minimum, maximum: scene.maximum, warnings: scene.warnings)
        result.treeFaces = scene.treeFaces.compactMap { face in
            remap[face.batch].map { TreeForest.Face(batch: $0, positions: face.positions, uvs: face.uvs) }
        }
        return result
    }

    /// Distance within which a tree draws at near detail; beyond it the
    /// lighter build, which is also what casts its shadow at every distance.
    /// A fifteen-metre tree at seventy metres is about 150 pixels tall on a
    /// 1280-wide frame, which is where the near build's extra clusters stop
    /// resolving.
    public static let nearTreeDistance: Float = 70

    public enum TreeDetail: Sendable, Equatable {
        /// One near and one middle batch per tree, switched by distance.
        case levelOfDetail
        /// One merged batch per species at the given detail, everywhere.
        case merged(middle: Bool)
    }

    /// Replaces the crossed tree cards with solid trees built from the same
    /// atlas. With level of detail, each tree is a pair of batches — near
    /// within `nearTreeDistance`, middle beyond, the middle one casting the
    /// shadow — so the forest costs its lighter build almost everywhere and
    /// the trees beside the road get the dense one. Scenes whose cards match
    /// no known signature are returned unchanged.
    public static func replacingTrees(_ scene: RenderScene, atlas: TextureImage,
                                      detail: TreeDetail = .levelOfDetail) throws -> (scene: RenderScene, forest: TreeForest) {
        let forest = TreeForest(faces: scene.treeFaces)
        guard !forest.placements.isEmpty else { return (scene, forest) }
        var cache: [Int: GeneratedGeometry] = [:]
        func unit(_ placement: TreeForest.Placement, middle: Bool) -> GeneratedGeometry {
            let key = placement.family * 6 + placement.variant * 2 + (middle ? 1 : 0)
            if let cached = cache[key] { return cached }
            let built = TreeMeshes.mesh(family: placement.family, variant: placement.variant, middle: middle, atlas: atlas)
            cache[key] = built
            return built
        }
        func placed(_ placement: TreeForest.Placement, into out: inout GeneratedGeometry, middle: Bool) {
            let source = unit(placement, middle: middle)
            let base = UInt32(out.positions.count)
            let m = placement.transform
            let linear = simd_float3x3(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z),
                                       SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                                       SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
            let normalMatrix = abs(simd_determinant(linear)) > 1e-12 ? linear.inverse.transpose : linear
            for (i, p) in source.positions.enumerated() {
                let w = m * SIMD4(p, 1)
                out.positions.append(SIMD3(w.x, w.y, w.z))
                out.normals.append(simd_normalize(normalMatrix * source.normals[i]))
            }
            out.uv0 += source.uv0
            out.attributes += source.attributes
            out.indices += source.indices.map { $0 + base }
        }
        func batch(_ geometry: GeneratedGeometry, range: ClosedRange<Float>?, castsShadow: Bool) throws -> RenderBatch {
            let mesh = try RenderMesh.build(positions: geometry.positions, normals: geometry.normals,
                                            uv0: geometry.uv0, blend: geometry.attributes, indices: geometry.indices)
            // Alpha-tested like the cards were (AC flag bit 4), two-sided,
            // rough: leaves are not glossy.
            let state = ACRenderState(material: [0, 0, 0, 1, 0, 0, 0, 1, 0.2, 0.2, 0.2, 1, 0],
                                      texture: TreeForest.textureName, flags: 16, alphaClamp: 0.5)
            return RenderBatch(mesh: mesh, baseTexture: TreeForest.textureName, blends: false, isDeferred: false,
                               alphaTestThreshold: 0.5, culls: false, isDriver: false, sourceMaterial: state,
                               material: ResolvedMaterial(baseColour: SIMD4(1, 1, 1, 1), roughness: 0.9, metallic: 0),
                               swaysInWind: true, detailRange: range, castsShadow: castsShadow)
        }

        var trees: [RenderBatch] = []
        switch detail {
        case .levelOfDetail:
            for placement in forest.placements {
                var near = GeneratedGeometry(), middle = GeneratedGeometry()
                placed(placement, into: &near, middle: false)
                placed(placement, into: &middle, middle: true)
                trees.append(try batch(near, range: 0 ... Self.nearTreeDistance, castsShadow: false))
                trees.append(try batch(middle, range: Self.nearTreeDistance ... Float.greatestFiniteMagnitude, castsShadow: true))
            }
        case .merged(let middle):
            var merged = Array(repeating: GeneratedGeometry(), count: TreeForest.families.count)
            for placement in forest.placements { placed(placement, into: &merged[placement.family], middle: middle) }
            for geometry in merged where !geometry.isEmpty { trees.append(try batch(geometry, range: nil, castsShadow: true)) }
        }

        let stripped = Set(forest.batchPlacement.keys)
        var kept: [RenderBatch] = []
        for (index, batch) in scene.batches.enumerated() where !stripped.contains(index) { kept.append(batch) }
        // The cards are consumed; no faces carry forward.
        let result = RenderScene(batches: kept, minimum: scene.minimum, maximum: scene.maximum, warnings: scene.warnings)
        return (result.adding(trees), forest)
    }

    /// The tallest barrier that is drawn as guard rails alone, in metres.
    public static let tallestRail: Float = 1.8

    /// One batch per surface material, UVs in metres.
    ///
    /// - Parameter pictures: the names of the artwork there is to draw with
    ///   (the circuit's compiled textures). A wall whose texture is a
    ///   picture of paint (`MaterialLibrary.isPaintedWall`) keeps it where
    ///   it is among them, and is a wall of a generated set where it is not.
    public static func roadBatches(_ geometry: TrackGeometry,
                                   parameters: RoadGeneration.Parameters = .init(),
                                   pictures: Set<String> = []) throws -> [RenderBatch] {
        // A barrier's surface is named by whoever wrote the circuit, `wall-1`
        // or `barrierg3`; what it is a picture of is in its texture's name.
        // Where that name maps to a set the barrier is grouped under it.
        var parameters = parameters
        var tallest: [String: (surface: TrackSurface, height: Float)] = [:]
        func note(_ surface: TrackSurface, _ height: Float) {
            var known = tallest[surface.material] ?? (surface, 0)
            if surface.texture != nil { known.surface = surface }
            known.height = max(known.height, height)
            tallest[surface.material] = known
        }
        for segment in geometry.segments {
            for barrier in [segment.rightBarrier, segment.leftBarrier] {
                guard let barrier else { continue }
                note(barrier.surface, barrier.height)
            }
            // A border that is a wall is drawn as one (`RoadGeneration`).
            if segment.style == .wall, segment.curbHeight > 0,
               segment.role == .leftBorder || segment.role == .rightBorder {
                note(segment.surface, segment.curbHeight)
            }
        }
        let available = Dictionary(pictures.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var pictured: [String: String] = [:]
        for (material, barrier) in tallest {
            var group = material
            if let texture = barrier.surface.texture {
                let file = (texture as NSString).lastPathComponent
                let name = (file as NSString).deletingPathExtension.lowercased()
                if MaterialLibrary.isPaintedWall(texture), let picture = available[file.lowercased()] {
                    group = name
                    pictured[group] = picture
                    // A whole number of repeats to the lap, or the word
                    // on the wall is cut where the lap begins again.
                    let size = barrier.surface.textureSize ?? Self.paintedRepeat
                    let lap = geometry.mainSegments.reduce(Float(0)) { $0 + geometry.segments[$1].length }
                    parameters.picturedBarriers[group] = lap > size ? lap / (lap / size).rounded() : size
                } else if MaterialLibrary.material(for: texture) != nil || MaterialLibrary.isPaintedWall(texture) {
                    // Painted, and the picture not to hand: the wall under the paint.
                    group = MaterialLibrary.isPaintedWall(texture) ? "concrete-wall" : name
                }
            }
            // Nobody stacks guard rails five metres high. A barrier that
            // tall with a rail for its texture is a rail with a fence on it.
            if MaterialLibrary.material(for: group + ".rgb") == "armco", barrier.height > Self.tallestRail {
                group = "barrier-fence"
            }
            if group != material { parameters.barrierGroups[material] = group }
            if pictured[group] == nil, let set = MaterialLibrary.material(for: group + ".rgb"),
               let fit = MaterialLibrary.fittedTile(for: set) {
                parameters.fittedBarriers[group] = fit
                parameters.fittedBarrierHeights[group] = MaterialLibrary.fittedHeight(for: set)
            }
        }
        var batches: [RenderBatch] = []
        for group in RoadGeneration.road(geometry, parameters: parameters).groups where !group.geometry.isEmpty {
            let mesh = try RenderMesh.build(positions: group.geometry.positions, normals: group.geometry.normals,
                                            uv0: group.geometry.uv0, blend: group.geometry.attributes,
                                            indices: group.geometry.indices, uvInMetres: true)
            if let picture = pictured[group.material] {
                batches.append(surfaceBatch(mesh: mesh, texture: picture, roughness: 0.8))
            } else {
                batches.append(surfaceBatch(mesh: mesh, texture: group.material + ".rgb", roughness: 0.85, markings: true))
            }
        }
        return batches
    }

    /// Metres a painted wall's picture runs where its surface gives no size.
    public static let paintedRepeat: Float = 3

    /// Tyre walls along the outside of the corners: their faces as one
    /// batch and their tops as another, each on its own set.
    public static func furnitureBatches(_ geometry: TrackGeometry,
                                        parameters: FurnitureGeneration.Parameters = .init()) throws -> [RenderBatch] {
        var batches: [RenderBatch] = []
        for (group, texture) in [(FurnitureGeneration.tyreWalls(geometry, parameters: parameters), "furniture-tyre-wall.rgb"),
                                 (FurnitureGeneration.tyreWallTops(geometry, parameters: parameters), "furniture-tyre-top.rgb")]
        where !group.isEmpty {
            let mesh = try RenderMesh.build(positions: group.positions, normals: group.normals, uv0: group.uv0,
                                            blend: group.attributes, indices: group.indices, uvInMetres: true)
            batches.append(surfaceBatch(mesh: mesh, texture: texture, roughness: 0.75))
        }
        return batches
    }

    /// Pit garages along the pit lane, one per stall, grouped by material.
    public static func pitBatches(_ geometry: TrackGeometry, pits: TrackPits,
                                  parameters: PitGeneration.Parameters = .init()) throws -> [RenderBatch] {
        var batches: [RenderBatch] = []
        for (material, geometry) in PitGeneration.garages(geometry, pits: pits, parameters: parameters) {
            let mesh = try RenderMesh.build(positions: geometry.positions, normals: geometry.normals,
                                            uv0: geometry.uv0, indices: geometry.indices, uvInMetres: true)
            // Named so no original artwork file matches: the library
            // composites the painted content of an original of the same name
            // over a generated albedo, which for the circuit's `concrete.rgb`
            // turned the garage roofs black.
            // Inside a garage it is darker than out in the lane: the
            // same blockwork, under its own lights and not the sky's.
            // The lights themselves are lit (see `pitLampChannel`), and
            // nothing indoors is rained on.
            let indoors = ["interior", "floor", "lamps"].contains(material)
            batches.append(surfaceBatch(mesh: mesh, texture: "pit-" + material + ".rgb", roughness: 0.8,
                                        tint: material == "interior" ? pitInteriorTint : (material == "floor" ? pitFloorTint : SIMD3(1, 1, 1)),
                                        weather: !indoors,
                                        emissive: material == "lamps" ? pitLampRadiance
                                            : (material == "floor" ? pitLampFill : (material == "interior" ? pitLampFill * 0.6 : .zero))))
        }
        // What stands in the open garages, a garage at a time and only
        // from near enough to make it out.
        for contents in PitGeneration.contents(geometry, pits: pits, parameters: parameters) {
            for (group, texture) in [(contents.crew, "pit-crew.rgb"), (contents.kit, "pit-kit.rgb"), (contents.stand, "pit-stand.rgb")]
            where !group.isEmpty {
                let mesh = try RenderMesh.build(positions: group.positions, normals: group.normals,
                                                uv0: group.uv0, indices: group.indices, uvInMetres: true)
                // The crew throw shadows, standing in the doorways where
                // the sun comes in, and so does a stand out at the wall;
                // the kit is under the roof's and its own would not be
                // seen for the cost of drawing them.
                batches.append(surfaceBatch(mesh: mesh, texture: texture, roughness: 0.8,
                                            tint: texture == "pit-stand.rgb" ? SIMD3(1, 1, 1) : pitContentsTint, weather: false,
                                            detailRange: 0 ... pitContentsDistance, castsShadow: texture != "pit-kit.rgb"))
            }
        }
        // The debris fence along the pit wall's top: seen through, from
        // both sides, and throwing no shadow worth its cost.
        let fence = PitGeneration.fence(geometry, pits: pits, parameters: parameters)
        if !fence.isEmpty {
            let mesh = try RenderMesh.build(positions: fence.positions, normals: fence.normals,
                                            uv0: fence.uv0, indices: fence.indices, uvInMetres: true)
            batches.append(surfaceBatch(mesh: mesh, texture: "pit-fence.rgb", roughness: 0.6, weather: false, castsShadow: false))
        }
        return batches
    }

    /// How light a garage's walls, its floor and what stands on it are
    /// drawn, against the same things out of doors.
    public static let pitInteriorTint = SIMD3<Float>(0.40, 0.40, 0.42)
    public static let pitFloorTint = SIMD3<Float>(0.62, 0.62, 0.64)
    public static let pitContentsTint = SIMD3<Float>(0.80, 0.80, 0.80)
    /// Beyond this a garage's crew and kit are not drawn: at two hundred
    /// metres a figure is twenty pixels high in the dark of a doorway.
    public static let pitContentsDistance: Float = 200
    /// What a ceiling light gives off, and the channel of an instance's
    /// `lightState` that lights it: the generated scenery's is always on.
    public static let pitLampRadiance = SIMD3<Float>(1.0, 0.97, 0.90) * 5
    public static let pitLampChannel: Float = 1
    /// What those lights put back off a garage's floor, and less off its
    /// walls. Nothing in the renderer lights a room from its ceiling, and
    /// out of the sun a floor had the sky's light alone and was its blue.
    public static let pitLampFill = SIMD3<Float>(0.020, 0.019, 0.0165)

    /// The ground plane out to the border margin, or nil when the generator
    /// declines (a pathological track).
    public static func terrainBatch(_ geometry: TrackGeometry, parameters: TerrainParameters) throws -> RenderBatch? {
        let ground = TerrainGeneration.ground(geometry, parameters: parameters)
        guard !ground.isEmpty else { return nil }
        let mesh = try RenderMesh.build(positions: ground.positions, normals: ground.normals,
                                        uv0: ground.uv0, indices: ground.indices, uvInMetres: true)
        return surfaceBatch(mesh: mesh, texture: parameters.surface + ".rgb", roughness: 0.92)
    }

    /// Beyond this the verge's cards are not drawn; at sixty metres a
    /// forty-centimetre clump is a few pixels and the terrain texture carries it.
    public static let grassDistance: Float = 60
    public static let grassTexture = "grass-cards-albedo.png"

    /// Grass clumps along both verges, one batch per hundred metres of track.
    /// The atlas is `torcs-matgen`'s `grass-cards`, resolved by name from the
    /// texture roots — the materials directory must be one of them.
    public static func grassBatches(_ geometry: TrackGeometry,
                                    parameters: GrassGeneration.Parameters = .init()) throws -> [RenderBatch] {
        var batches: [RenderBatch] = []
        for chunk in GrassGeneration.chunks(geometry, parameters: parameters) where !chunk.geometry.isEmpty {
            let g = chunk.geometry
            let mesh = try RenderMesh.build(positions: g.positions, normals: g.normals, uv0: g.uv0,
                                            blend: g.attributes, indices: g.indices)
            let state = ACRenderState(material: [0, 0, 0, 1, 0, 0, 0, 1, 0.2, 0.2, 0.2, 1, 0],
                                      texture: grassTexture, flags: 16, alphaClamp: 0.5)
            batches.append(RenderBatch(mesh: mesh, baseTexture: grassTexture, blends: false, isDeferred: false,
                                       alphaTestThreshold: 0.5, culls: false, isDriver: false, sourceMaterial: state,
                                       material: ResolvedMaterial(baseColour: SIMD4(1, 1, 1, 1), roughness: 0.9, metallic: 0),
                                       swaysInWind: true, detailRange: 0 ... grassDistance, castsShadow: false,
                                       prepass: false))
        }
        return batches
    }

    /// A rough dielectric whose colour comes from the generated set bound by
    /// name; the source state mirrors what trackgen would have written so the
    /// batch reads like any other.
    static func surfaceBatch(mesh: RenderMesh, texture: String, roughness: Float, markings: Bool = false,
                             tint: SIMD3<Float> = SIMD3(1, 1, 1), weather: Bool = true, emissive: SIMD3<Float> = .zero,
                             detailRange: ClosedRange<Float>? = nil, castsShadow: Bool = true) -> RenderBatch {
        // A fence is seen through and from both sides.
        let cutout = MaterialLibrary.material(for: texture).map(MaterialLibrary.isCutout) ?? false
        let state = ACRenderState(material: [0, 0, 0, 1, 0, 0, 0, 1, 0.2, 0.2, 0.2, 1, 0],
                                  texture: texture, flags: cutout ? 16 : 8, alphaClamp: cutout ? 0.5 : 0)
        return RenderBatch(mesh: mesh, baseTexture: texture, blends: false, isDeferred: false,
                           alphaTestThreshold: cutout ? 0.5 : nil, culls: !cutout, isDriver: false,
                           sourceMaterial: state,
                           material: ResolvedMaterial(baseColour: SIMD4(tint, 1), roughness: roughness, metallic: 0,
                                                      emissive: emissive, emissiveChannel: emissive == .zero ? 0 : pitLampChannel),
                           uvInMetres: true, paintsRoadMarkings: markings && !cutout, detailRange: detailRange,
                           castsShadow: castsShadow, receivesWeather: weather)
    }
}
