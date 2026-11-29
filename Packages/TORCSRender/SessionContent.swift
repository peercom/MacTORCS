// SPDX-License-Identifier: GPL-2.0-only
import CryptoKit
import Foundation
import Metal
import simd
import TORCSAssets
import TORCSMaterials
import TORCSRaceEngine
import TORCSTrack
import TORCSTrackMesh

/// GPU resources for a prepared driving session, in the modern render path.
///
/// The resource indices follow the contract `DrivingContent` established and
/// the classic renderer consumes, so both paths can be driven from the same
/// per-frame instance list:
///
/// - `0` car body
/// - `1...4` wheels, by speed level
/// - `5` scenery and track
/// - `6...17` brake hubs, discs and calipers, three per wheel
/// - `18` generated terrain, which has no classic counterpart
public final class SessionRenderResources {
    public let resources: [SceneResources]
    public let textures: TextureStore
    public private(set) var terrainResource: Int?
    /// The body each requested livery is drawn with: a resource of its own,
    /// or the model's as it was painted where one could not be made.
    public private(set) var liveryResources: [Int] = []

    /// A car model's body, to be drawn in a driver's own colours.
    public struct Livery: Sendable {
        /// The model's body, as an index into the scenes.
        public var body: Int
        public var design: CarLivery.Design
        public init(body: Int, design: CarLivery.Design) { self.body = body; self.design = design }
    }
    public let trackBounds: (minimum: SIMD3<Float>, maximum: SIMD3<Float>)

    public static let bodyResource = 0
    public static let wheelResources = [1, 2, 3, 4]
    /// Loop subdivision levels applied to the car's meshes at load.
    public static let carSubdivisionLevels = 2
    public static let sceneryResource = 5
    public static let brakeResources = Array(6 ..< 18)

    /// - Parameters:
    ///   - scenes: the loaded packages in `DrivingContent.renderScenes` order.
    ///   - road: track geometry used to generate terrain. Omitting it skips
    ///     terrain generation entirely rather than substituting a flat plane.
    ///   - materials: directory of generated material sets (`torcs-matgen`
    ///     output). Nil keeps the original artwork everywhere.
    ///   - generateRoad: replace the baked trackgen surfaces with ones built
    ///     from the segment model. Requires `road`.
    ///   - liveries: bodies to draw in other paintwork than their model's
    ///     own (`CarLivery`); `liveryResources` says where each went.
    public init(device: MTLDevice, scenes: [LoadedScene],
                road: TrackGeometry? = nil, pits: TrackPits? = nil, terrain: TerrainParameters? = nil,
                materials materialDirectory: URL? = nil, generateRoad: Bool = true,
                liveries: [Livery] = []) throws {
        // Generated atlases (grass cards) live beside the materials and are
        // resolved by name; baked artwork comes from the compiled packages.
        let store = TextureStore(device: device, roots: materialDirectory.map { [$0] } ?? [])
        textures = store
        let library = try materialDirectory.map { try MaterialLibrary(device: device, directory: $0) }
        self.materials = library

        var built: [SceneResources] = []
        // The bodies that will be painted again, as they were flattened.
        var bodies: [Int: RenderScene] = [:]
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for (index, loaded) in scenes.enumerated() {
            // Everything but the scenery package is car: body, wheels, brakes.
            // The car and its wheels are subdivided twice: a 4,000-vertex
            // body becomes a smooth one, the scenery stays as generated.
            let isCar = index != Self.sceneryResource
            // A body is at 0 and at the head of each further model's seventeen.
            let isBody = index == Self.bodyResource
                || (index >= 18 && (index - 18) % DrivingContent.scenesPerCarModel == 0)
            var flattened = try RenderScene(loaded.asset.scene, car: isCar,
                                            subdivisionLevels: isCar ? Self.carSubdivisionLevels : 0,
                                            sparesCoarse: isBody)
            // The scenery package is first; only it carries trackgen output.
            if index == Self.sceneryResource {
                // Solid trees first, while the card faces' batch indices are
                // still those of the flattened scene; then the trackgen strip.
                if let atlas = loaded.textures[TreeForest.textureName]?.pyramid.levels.first {
                    flattened = try TrackSurfaceAssembly.replacingTrees(flattened, atlas: atlas).scene
                }
                if let road, generateRoad {
                    flattened = TrackSurfaceAssembly.strippingTrackgen(flattened, surfaceTextures: road.surfaceTextures)
                    // The garages replace trackgen's pit building as well.
                    if let pits {
                        flattened = TrackSurfaceAssembly.strippingPitComplex(
                            flattened, garages: PitGeneration.footprints(road, pits: pits))
                    }
                }
            }
            // A wheel's tyre takes its own coordinates and its own set,
            // where there is one: see `TyreUnwrap`.
            if let level = TyreUnwrap.wheelLevel(resource: index), let library,
               library.has(MaterialLibrary.material(for: TyreUnwrap.texture(level: level)) ?? "") {
                flattened = TyreUnwrap.unwrapped(flattened, texture: TyreUnwrap.texture(level: level))
            }
            built.append(try SceneResources(device: device, scene: flattened, textures: store,
                                            compiled: loaded.textures, materials: library,
                                            materialDirectory: materialDirectory))
            if liveries.contains(where: { $0.body == index }) { bodies[index] = flattened }
            low = simd_min(low, flattened.minimum)
            high = simd_max(high, flattened.maximum)
        }
        trackBounds = (low, high)

        if let road {
            // What the generated walls may draw with of the circuit's own
            // artwork: the pictures of paint, and nothing else of it. A road
            // given its original by name would have it composited as markings.
            let painted = scenes.indices.contains(Self.sceneryResource)
                ? scenes[Self.sceneryResource].textures.filter { MaterialLibrary.isPaintedWall($0.key) } : [:]
            var generated: [RenderBatch] = []
            if let ground = try TrackSurfaceAssembly.terrainBatch(road, parameters: terrain ?? TerrainParameters()) {
                generated.append(ground)
            }
            if generateRoad {
                generated += try TrackSurfaceAssembly.roadBatches(road, pictures: Set(painted.keys))
                if let pits { generated += try TrackSurfaceAssembly.pitBatches(road, pits: pits) }
                generated += try TrackSurfaceAssembly.furnitureBatches(road)
                if materialDirectory != nil {
                    generated += try TrackSurfaceAssembly.grassBatches(road)
                }
            }
            if !generated.isEmpty {
                let scene = RenderScene(batches: generated, minimum: low, maximum: high)
                terrainResource = built.count
                built.append(try SceneResources(device: device, scene: scene, textures: store, compiled: painted,
                                                materials: library, materialDirectory: materialDirectory))
            }
        }
        // Each livery is its model's body again with another picture: the
        // geometry shared, the picture made once and kept.
        var prepared: [Int: CarLivery.Prepared?] = [:]
        var made: [String: Int] = [:]
        for livery in liveries {
            guard let scene = bodies[livery.body], let atlas = CarLivery.atlas(of: scene),
                  let compiled = scenes[livery.body].textures[atlas], let image = compiled.pyramid.levels.first,
                  let original = store.albedo(compiled: compiled, key: atlas, isCutout: false) else {
                liveryResources.append(livery.body)
                continue
            }
            let key = "\(atlas)#\(livery.body)#\(livery.design.signature)"
            if let index = made[key] { liveryResources.append(index); continue }
            let hash = Array(SHA256.hash(data: Data("livery \(compiled.sourceSHA256) \(livery.design.signature)".utf8)))
            // `TORCS_LIVERY_FRESH`: paint it again, whatever is kept.
            let painted = store.albedo(key: key, hash: hash,
                                       keeps: ProcessInfo.processInfo.environment["TORCS_LIVERY_FRESH"] == nil) {
                if prepared[livery.body] == nil {
                    prepared[livery.body] = .some(CarLivery.Prepared(scene: scene, atlas: atlas, image: image))
                }
                return prepared[livery.body]??.paint(livery.design)
            }
            guard let painted else { liveryResources.append(livery.body); continue }
            made[key] = built.count
            liveryResources.append(built.count)
            built.append(SceneResources(built[livery.body], replacing: original, with: painted))
        }
        resources = built
    }

    /// The generated material sets in use, if a directory was supplied.
    public let materials: MaterialLibrary?

    /// The static instances present every frame regardless of vehicle state.
    public func staticInstances() -> [RenderInstance] {
        var instances = [RenderInstance(resource: Self.sceneryResource)]
        if let terrainResource {
            // The generated scenery's lights are on: a garage's ceiling
            // lights are of its first channel.
            instances.append(RenderInstance(resource: terrainResource, lightState: SIMD4(1, 0, 0, 0)))
        }
        return instances
    }
}

public extension SceneResources {
    /// Builds resources binding textures from an already-decoded compiled
    /// package rather than from files on disk.
    convenience init(device: MTLDevice, scene: RenderScene, textures: TextureStore,
                     compiled: [String: CompiledTexture],
                     materials: MaterialLibrary? = nil, materialDirectory: URL? = nil) throws {
        try self.init(device: device, scene: scene, materials: materials, materialDirectory: materialDirectory,
                      originalImage: { name in
                          // The compiled package holds the decoded artwork, so
                          // painted markings can still be composited over a
                          // generated set.
                          compiled[name]?.pyramid.levels.first
                      }) { name, isCutout in
            guard let texture = compiled[name] else { return textures.albedo(named: name, isCutout: isCutout) }
            return textures.albedo(compiled: texture, key: name, isCutout: isCutout)
        }
    }
}

public extension ForwardRenderer {
    /// A fair day's sky: this much cumulus and this much cirrus above it.
    static let fairSky: (cumulus: Float, cirrus: Float) = (0.35, 0.35)

    /// Gives the sky its clouds and the horizon its land, from the maps
    /// beside the generated sets (`torcs-matgen` writes them with a full
    /// generation). Without them the sky stays the clear one.
    ///
    /// - Parameter track: the circuit's name, which says what country it
    ///   is in (`HorizonMap.kind(forTrack:)`).
    func dressSky(from library: MaterialLibrary?, directory: URL?, track: String) {
        guard let library, let directory else { return }
        cloudMap = library.skyMap("cloud-map", directory: directory, colour: false, mipmapped: true)
        let kind = HorizonMap.kind(forTrack: track)
        horizonMap = library.skyMap("horizon-\(kind.rawValue)", directory: directory, colour: true, mipmapped: false)
        horizonSpan = (HorizonMap.lowest, HorizonMap.highest)
        if cloudMap != nil {
            fairWeatherCumulus = Self.fairSky.cumulus
            cirrus = Self.fairSky.cirrus
        }
    }
}
