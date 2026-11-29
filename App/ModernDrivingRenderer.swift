// SPDX-License-Identifier: GPL-2.0-only
import Foundation
import Metal
import MetalKit
import simd
import TORCSAssets
import TORCSPresentation
import TORCSRaceEngine
import TORCSSimulation
import TORCSRender
import TORCSTrack
import TORCSTrackMesh

/// Drives the modern render path from the same per-frame state the classic
/// renderer consumes.
///
/// Deliberately a thin adapter. Camera selection, physics interpolation and
/// vehicle presentation stay exactly where they were — this only translates
/// their output into the new renderer's types, so the two paths can be compared
/// on identical input rather than on two different pipelines' idea of a frame.
@MainActor
final class ModernDrivingRenderer {
    let renderer: ForwardRenderer
    private let resources: SessionRenderResources
    private let staticInstances: [RenderInstance]
    private let lighting: SunLighting

    /// Set per frame by the session, as for the classic renderer; nil hides it.
    var mirror: RearViewMirror?
    /// A second, lighter renderer for the mirror: no screen-space passes, no
    /// post, two cascades. Created on first use.
    private var mirrorRenderer: ForwardRenderer?

    static func mirrorSettings() -> RenderSettings {
        var settings = RenderSettings()
        settings.upscaling = false
        settings.dynamicResolution = false
        settings.screenSpaceReflections = .off
        settings.ambientOcclusion = .off
        settings.contactShadows = false
        settings.bloom = false
        settings.motionBlur = false
        settings.sunGlare = false
        settings.heatHaze = false
        settings.depthPrepass = false
        settings.shadowCascades = 2
        return settings
    }

    /// The mirror's request for this frame, or nil when the mirror is off.
    /// From a cockpit view the body stays — the cage and rear window are
    /// what a mirror there sees; from an external view the whole car is
    /// hidden, so the mirror shows the road behind rather than the cabin.
    func mirrorRequest(pose: VehiclePresentation, drawableWidth: Int, drawableHeight: Int,
                       lightState: SIMD4<Float>, drawsCar: Bool) throws -> ForwardRenderer.MirrorRequest? {
        var car = FieldCar(pose: pose, drawsCar: true, drawsDriver: false)
        car.brakeCommand = 0
        return try mirrorRequest(field: [car], viewer: 0, viewerDrawsCar: drawsCar,
                                 viewerLightState: lightState,
                                 drawableWidth: drawableWidth, drawableHeight: drawableHeight)
    }
    /// The car instances a mirror carries: every other car whole, and the
    /// viewer's own bodywork only when the main view hides it.
    static func mirrorCarInstances(field: [FieldCar], viewer: Int, viewerDrawsCar: Bool,
                                   viewerLightState: SIMD4<Float> = .zero) -> [RenderInstance] {
        var instances: [RenderInstance] = []
        if !viewerDrawsCar, field.indices.contains(viewer) {
            // A car's body is the first of its instances, whatever its livery.
            var body = Array(vehicleInstances(field: [field[viewer]]).prefix(1))
            if !body.isEmpty { body[0].lightState = viewerLightState;body[0].drawsDriver = false }
            instances += body
        }
        instances += vehicleInstances(field: field.indices.filter { $0 != viewer }.map { field[$0] })
        return instances
    }
    /// The mirror shows every other car whole. The viewer's own bodywork appears
    /// only when the main view hides it, which is what a cockpit view does.
    func mirrorRequest(field: [FieldCar], viewer: Int, viewerDrawsCar: Bool,
                       viewerLightState: SIMD4<Float> = .zero,
                       drawableWidth: Int, drawableHeight: Int) throws -> ForwardRenderer.MirrorRequest? {
        guard let mirror, drawableWidth >= 8, drawableHeight >= 48 else { return nil }
        let layout = MirrorLayout(width: drawableWidth, height: drawableHeight)
        let camera = try mirror.camera(width: layout.width, height: layout.height)
        if mirrorRenderer == nil {
            mirrorRenderer = try ForwardRenderer(device: renderer.device, settings: Self.mirrorSettings(), archive: renderer.pipelineArchive)
        }
        guard let mirrorRenderer else { return nil }
        let instances = staticInstances + Self.mirrorCarInstances(
            field: field, viewer: viewer, viewerDrawsCar: viewerDrawsCar, viewerLightState: viewerLightState)
        return ForwardRenderer.MirrorRequest(renderer: mirrorRenderer, resources: resources.resources,
                                             instances: instances, camera: Self.camera(from: camera),
                                             width: layout.width, height: layout.height,
                                             rect: (layout.x, layout.y, layout.width, layout.height))
    }

    private(set) var lastDrawCount = 0
    private(set) var lastTriangleCount = 0
    var lastError: String?

    /// The body each entrant's car is drawn with, where that is not its
    /// model's own: a livery (`CarLivery`).
    private(set) var entrantBodies: [Int: Int] = [:]
    func body(ofEntrant entrant: Int) -> Int? { entrantBodies[entrant] }

    /// - Parameters:
    ///   - entrantModels: the model each entrant drives; every entrant but
    ///     the first, the player, is given a livery of their own.
    ///   - playerLivery: the player's own, if they chose one; without it
    ///     their car is as its model was painted.
    init(content: DrivingContent, settings: RenderSettings = .init(), materials: URL? = nil,
         entrantModels: [Int] = [], playerLivery: CarLivery.Design? = nil) throws {
        // A session of one car is the player's alone.
        let models = entrantModels.isEmpty ? [0] : entrantModels
        var wanted: [(entrant: Int, livery: SessionRenderResources.Livery)] = []
        for entrant in models.indices {
            guard let design = entrant == 0 ? playerLivery : CarLivery.design(entrant: entrant, beside: playerLivery) else { continue }
            wanted.append((entrant, SessionRenderResources.Livery(body: DrivingContent.firstResource(model: models[entrant]),
                                                                   design: design)))
        }
        // Compiled pipelines kept in Application Support between launches,
        // so the first frame after installation compiles nothing at the
        // start of a race. Without the directory the renderer compiles as
        // before.
        let archive = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appendingPathComponent("TORCSMac", isDirectory: true)).flatMap { directory in
                try? PipelineArchive(device: MTLCreateSystemDefaultDevice()!, directory: directory)
            }
        renderer = try ForwardRenderer(settings: settings, archive: archive)
        resources = try SessionRenderResources(
            device: renderer.device,
            scenes: content.renderScenes,
            road: content.simulation.road.geometry, pits: content.simulation.road.pits,
            terrain: TerrainParameters(),
            materials: materials,
            liveries: wanted.map(\.livery))
        for (index, item) in wanted.enumerated() where resources.liveryResources.indices.contains(index) {
            entrantBodies[item.entrant] = resources.liveryResources[index]
        }
        staticInstances = resources.staticInstances()
        renderer.dressSky(from: resources.materials, directory: materials, track: content.track.name)
        lighting = Self.lighting(from: content.graphics)
        renderer.roadPaint.set(content.gridSlots.map { RoadPaint.Box(centre: $0.world, yaw: $0.yaw) })
    }

    /// The generated material sets for a circuit: a `materials` folder in
    /// its package, or shared by the library one or two levels up, or the
    /// directory `TORCS_MATERIALS` names, or none. None keeps the original
    /// artwork rather than failing the session.
    static func materialsDirectory(beside directory: URL?) -> URL? {
        if let found = directory.flatMap({ TrackDescriptor.materialsDirectory(for: $0) }) { return found }
        if let named = ProcessInfo.processInfo.environment["TORCS_MATERIALS"].map({ URL(fileURLWithPath: $0) }),
           FileManager.default.fileExists(atPath: named.appendingPathComponent("materials.json").path) {
            return named
        }
        return nil
    }

    /// Maps the track's own graphics section onto physical sun parameters.
    ///
    /// The track supplies a light position and colours authored for
    /// fixed-function OpenGL. Only the direction carries over meaningfully: the
    /// ambient and diffuse values were tuned against a renderer that clamped to
    /// [0, 1] and had no tonemapper, so reusing them as radiance would reproduce
    /// the flatness the new path exists to remove. Sky irradiance supplies the
    /// ambient instead.
    static func lighting(from graphics: TrackGraphics?) -> SunLighting {
        let position = graphics?.lightPosition ?? SIMD3(-10_000, 10_000, 7_000)
        let length = simd_length(position)
        let direction = length > 1e-3 ? position / length : SIMD3<Float>(0, 0, 1)
        return SunLighting(direction: direction)
    }

    /// Bridges the classic camera to the modern one.
    ///
    /// Every preset, including the fly and television cameras, resolves to a
    /// `SceneCamera`, so this single conversion covers all 32 of them. Only the
    /// projection differs: the modern path uses reversed depth, so the matrices
    /// are never mixed — just the eye, target, up, field of view and clip range.
    static func camera(from scene: SceneCamera) -> RenderCamera {
        let clipping = scene.clippingRange
        return RenderCamera(eye: scene.eye, target: scene.target, up: scene.up,
                            verticalFieldOfView: scene.fieldOfView,
                            near: max(clipping.x, 0.05),
                            // The classic far plane is tuned to where its linear
                            // fog finished. Aerial perspective reaches much
                            // further, so keep enough depth for the horizon.
                            far: max(clipping.y, 4000))
    }

    /// Assembles the vehicle from its body, wheels and brake parts.
    ///
    /// `VehiclePresentation` already pre-multiplies each wheel by the body
    /// matrix, so every transform here is world-space and there is no rig to
    /// maintain.
    /// One car to draw this frame: which of the session's car models it is,
    /// its pose and its published light state. The viewer's own car is the one
    /// a cockpit view hides and excludes from shadow casting; the rest always
    /// draw and always cast.
    struct FieldCar {
        /// 0 is the player's model; further models follow in the session's
        /// `opponentCars` order.
        var model = 0
        /// The body it is drawn with, if not its model's own: its livery.
        var body: Int?
        var pose: VehiclePresentation
        var brakeCommand: Float
        var lightCommand: UInt32
        var drawsCar: Bool
        var drawsDriver: Bool
        var castsShadow: Bool
        init(model: Int = 0, body: Int? = nil, pose: VehiclePresentation, brakeCommand: Float = 0, lightCommand: UInt32 = 0,
             drawsCar: Bool = true, drawsDriver: Bool = true, castsShadow: Bool = true) {
            self.model = model
            self.body = body
            self.pose = pose
            self.brakeCommand = brakeCommand
            self.lightCommand = lightCommand
            self.drawsCar = drawsCar
            self.drawsDriver = drawsDriver
            self.castsShadow = castsShadow
        }
        var lightState: SIMD4<Float> {
            RenderInstance.lightState(brakeCommand: brakeCommand, lightCommand: lightCommand)
        }
    }
    /// Instances per car: one body, then each wheel's three brake parts and the
    /// wheel itself at its own detail level.
    static let instancesPerCar = 17
    static func vehicleInstances(field: [FieldCar]) -> [RenderInstance] {
        var instances: [RenderInstance] = []
        instances.reserveCapacity(field.count * instancesPerCar)
        for car in field where car.drawsCar {
            let resources = modelResources(car.model)
            instances.append(RenderInstance(resource: car.body ?? resources.body,
                                            transform: car.pose.body, drawsDriver: car.drawsDriver,
                                            castsShadow: car.castsShadow, lightState: car.lightState))
            for index in 0 ..< 4 {
                let wheel = car.pose.wheels[index]
                for part in 0 ..< 3 {
                    instances.append(RenderInstance(resource: resources.brakes + index * 3 + part,
                                                    transform: wheel.brakeTransform, castsShadow: car.castsShadow))
                }
                let level = min(max(wheel.level, 0), SessionRenderResources.wheelResources.count - 1)
                instances.append(RenderInstance(resource: resources.wheels + level,
                                                transform: wheel.transform, castsShadow: car.castsShadow))
            }
        }
        return instances
    }
    /// Where a car model's resources start. The player's model keeps the
    /// classic layout around the scenery (0 body, 1…4 wheels, 6…17 brakes);
    /// each further model is seventeen in a row after it: body, wheels, brakes.
    static func modelResources(_ model: Int) -> (body: Int, wheels: Int, brakes: Int) {
        guard model > 0 else {
            return (SessionRenderResources.bodyResource, SessionRenderResources.wheelResources[0],
                    SessionRenderResources.brakeResources[0])
        }
        let first = DrivingContent.firstResource(model: model)
        return (first, first + 1, first + 5)
    }
    /// Whether a resource is some model's body, for the mirror's own car.
    static func isBody(_ resource: Int) -> Bool {
        resource == SessionRenderResources.bodyResource
            || (resource >= 18 && (resource - 18) % DrivingContent.scenesPerCarModel == 0)
    }
    static func vehicleInstances(_ pose: VehiclePresentation, drawsDriver: Bool,
                                 drawsCar: Bool, castsShadow: Bool,
                                 lightState: SIMD4<Float> = .zero) -> [RenderInstance] {
        // The single-car form keeps taking a prepared light state, so existing
        // callers are unchanged.
        guard drawsCar else { return [] }
        var instances = vehicleInstances(field: [FieldCar(pose: pose, drawsCar: true,
                                                          drawsDriver: drawsDriver, castsShadow: castsShadow)])
        instances[0].lightState = lightState
        return instances
    }

    func configure(_ view: MTKView) {
        renderer.configure(view)
    }

    /// Smoke where a tyre skids, dust where it runs on a loose surface.
    ///
    /// The simulation publishes the original per-wheel skid factor; the
    /// surface comes from the track query at the hub, because the physics
    /// contact segment is not published and the query is what it would use.
    static func particleSources(pose: VehiclePresentation, snapshot: VehicleVisualSnapshot, speed: Float,
                                geometry: TrackGeometry, segment: Int, wetness: Float = 0) -> [ParticleSystem.Source] {
        var sources: [ParticleSystem.Source] = []
        let forward = SIMD3(pose.body[0].x, pose.body[0].y, pose.body[0].z)
        let velocity = forward * speed
        for i in 0 ..< 4 {
            let wheel = snapshot.wheels[i]
            let hub = pose.wheels[i].transform[3]
            let contact = SIMD3(hub.x, hub.y, hub.z - wheel.radius + 0.02)
            let skid = wheel.skid
            if skid > 0.2, abs(speed) > 3 {
                sources.append(.init(kind: .smoke, position: contact, velocity: velocity,
                                     intensity: min((skid - 0.2) / 0.5, 1)))
            }
            guard abs(speed) > 2 else { continue }
            // On a wet road every tyre flings spray, more the faster it goes.
            if wetness > 0.2, abs(speed) > 8 {
                sources.append(.init(kind: .spray, position: contact, velocity: velocity,
                                     intensity: min(abs(speed) / 40, 1) * wetness))
            }
            let loose: Bool
            if let local = try? geometry.globalToLocal(SIMD2(hub.x, hub.y), startingAt: segment, mode: .segment) {
                let material = geometry.segments[local.segment].surface.material.lowercased()
                loose = ["grass", "gravel", "sand", "dirt", "terre", "mud"].contains { material.contains($0) }
            } else {
                loose = true  // off every strip: the terrain
            }
            if loose {
                sources.append(.init(kind: .dust, position: contact, velocity: velocity,
                                     intensity: min(abs(speed) / 25, 1) * 0.8))
            }
        }
        return sources
    }

    /// Marks where a tyre skids hard enough. The threshold sits above the
    /// smoke's: a tyre chirps before it leaves rubber.
    static func skidSources(pose: VehiclePresentation, snapshot: VehicleVisualSnapshot, speed: Float) -> [SkidMarks.Source] {
        guard abs(speed) > 1 else { return [] }
        var sources: [SkidMarks.Source] = []
        for i in 0 ..< 4 {
            let wheel = snapshot.wheels[i]
            guard wheel.skid > 0.3 else { continue }
            let transform = pose.wheels[i].transform
            let hub = transform[3]
            let axle = SIMD3(transform[1].x, transform[1].y, transform[1].z)
            let length = simd_length(axle)
            guard length > 1e-5 else { continue }
            sources.append(.init(key: i, position: SIMD3(hub.x, hub.y, hub.z - wheel.radius),
                                 lateral: axle / length, width: wheel.width,
                                 intensity: min((wheel.skid - 0.3) / 0.5, 1)))
        }
        return sources
    }

    func draw(in view: MTKView, pose: VehiclePresentation, camera sceneCamera: SceneCamera,
              brakeCommand: Float = 0, lightCommand: UInt32 = 0,
              drawsDriver: Bool, drawsCar: Bool,
              particleSources: [ParticleSystem.Source] = [], skidSources: [SkidMarks.Source] = [],
              deltaTime: Float = 1 / 60) {
        draw(in: view, field: [FieldCar(pose: pose, brakeCommand: brakeCommand, lightCommand: lightCommand,
                                        drawsCar: drawsCar, drawsDriver: drawsDriver, castsShadow: drawsCar)],
             camera: sceneCamera, particleSources: particleSources, skidSources: skidSources, deltaTime: deltaTime)
    }
    /// Draw a whole field. The caller supplies particle and skid sources for
    /// whichever cars should produce them.
    func draw(in view: MTKView, field: [FieldCar], camera sceneCamera: SceneCamera, viewer: Int = 0,
              particleSources: [ParticleSystem.Source] = [], skidSources: [SkidMarks.Source] = [],
              deltaTime: Float = 1 / 60) {
        do {
            var sources = particleSources
            if let rainSource = Self.rainSource(eye: sceneCamera.eye, rain: renderer.rain) { sources.append(rainSource) }
            renderer.particles.sources = sources
            renderer.particles.advance(by: deltaTime)
            renderer.skidMarks.sources = skidSources
            renderer.skidMarks.advance()
            // A car filling the near cascade would shadow the camera in cockpit
            // views, where the body is hidden but would still cast.
            let instances = staticInstances + Self.vehicleInstances(field: field)
            let drawableWidth = view.currentDrawable?.texture.width ?? 0
            let drawableHeight = view.currentDrawable?.texture.height ?? 0
            let viewed = field.indices.contains(viewer) ? field[viewer] : nil
            let mirror = try mirrorRequest(field: field, viewer: viewer,
                                           viewerDrawsCar: viewed?.drawsCar ?? true,
                                           viewerLightState: viewed?.lightState ?? .zero,
                                           drawableWidth: drawableWidth, drawableHeight: drawableHeight)
            try renderer.present(in: view, resources: resources.resources, instances: instances,
                                 camera: Self.camera(from: sceneCamera), lighting: Self.lighting(lighting, rain: renderer.rain, overcast: renderer.overcast),
                                 mirror: mirror)
            lastDrawCount = renderer.lastDrawCount
            lastTriangleCount = renderer.lastTriangleCount
            lastError = nil
        } catch {
            lastError = String(describing: error)
        }
    }

    /// The scene's wetness, 0 dry to 1 soaked, applied to the main and mirror renderers.
    var wetness: Float {
        get { renderer.wetness }
        set { renderer.wetness = newValue }
    }
    /// Rain, 0 to 1: streaks around the camera and a sun dimmed to a
    /// quarter, the ambient to two thirds.
    /// Rain on the windscreen, for the view from inside the cabin.
    var windscreenRain: Float {
        get { renderer.windscreenRain }
        set { renderer.windscreenRain = newValue }
    }
    /// Cloud coverage, 0 clear to 1 overcast.
    var overcast: Float {
        get { renderer.overcast }
        set { renderer.overcast = newValue }
    }
    /// The lens for the television view; nil for every other preset.
    var depthOfField: DepthOfField? {
        get { renderer.depthOfField }
        set { renderer.depthOfField = newValue }
    }
    var rain: Float {
        get { renderer.rain }
        set { renderer.rain = newValue }
    }

    /// The rain falls through a box above the camera, wherever it is.
    static func rainSource(eye: SIMD3<Float>, rain: Float) -> ParticleSystem.Source? {
        guard rain > 0.02 else { return nil }
        return ParticleSystem.Source(kind: .rain, position: eye, velocity: .zero, intensity: min(rain, 1))
    }

    static func lighting(_ base: SunLighting, rain: Float, overcast: Float = 0) -> SunLighting {
        var lighting = base.overcast(overcast)
        let r = min(max(rain, 0), 1)
        // Overcast: the sun to a third, the skylight kept — diffuse light is
        // what an overcast day has plenty of. Dimming both read as dusk.
        lighting.intensity *= 1 - 0.7 * r
        lighting.ambient *= 1 + 0.1 * r
        // No auto-exposure yet: open up as an eye would under an overcast
        // sky, a little over a stop at full rain.
        lighting.exposureEV100 -= 1.2 * r
        return lighting
    }

    var uploadedTextureBytes: Int { resources.textures.uploadedBytes }
    var missingTextures: [String] { resources.textures.missing.sorted() }
}
