// SPDX-License-Identifier: GPL-2.0-only
// Menu images made by the game's own renderer: a car standing on a real
// grid, a circuit seen from above its start line. Rendered offscreen when a
// library is prepared, so the menus show what the player will drive.
import Foundation
import Metal
import QuartzCore
import simd
import TORCSAssets
import TORCSPresentation
import TORCSRaceEngine
import TORCSRender
import TORCSTrack
import TORCSTrackMesh

@MainActor enum GamePreview {
    enum Subject: String { case car,track }
    /// `--render-preview car|track <track-dir> <car-dir> <output.png> [WxH]`
    static func runIfRequested() {
        let arguments=CommandLine.arguments
        guard let index=arguments.firstIndex(of:"--render-preview") else { return }
        do {
            guard arguments.count>=index+5,let subject=Subject(rawValue:arguments[index+1]) else {
                throw RenderError.unavailable("Usage: --render-preview car|track track-directory car-directory output.png [WIDTHxHEIGHT]")
            }
            var width=1280,height=720
            if arguments.count>index+5 {
                let parts=arguments[index+5].split(separator:"x").compactMap { Int($0) }
                if parts.count==2,parts.allSatisfy({ (64...4096).contains($0) }) { width=parts[0];height=parts[1] }
            }
            // `--livery-colours N --livery-pattern N --livery-number N`: the car in that livery.
            func value(_ flag: String) -> Int? { arguments.firstIndex(of:flag).flatMap { $0+1<arguments.count ? Int(arguments[$0+1]):nil } }
            let livery=value("--livery-colours").flatMap { colours in
                CarLivery.design(colours:colours,pattern:CarLivery.Pattern(rawValue:UInt8(clamping:value("--livery-pattern") ?? 0)) ?? .stripes,
                                 number:value("--livery-number") ?? 1)
            }
            try render(subject,track:URL(fileURLWithPath:arguments[index+2]),car:URL(fileURLWithPath:arguments[index+3]),
                       output:URL(fileURLWithPath:arguments[index+4]),width:width,height:height,livery:livery)
            exit(0)
        } catch { FileHandle.standardError.write(Data("torcs: \(error)\n".utf8));exit(2) }
    }
    /// `--frame-cost <track-dir> <car-dir> [WxH] [preset]`: what one frame of
    /// the chase view costs the GPU on this content, pass by pass, rendered
    /// offscreen at the given size. A synchronous loop lowers the GPU's
    /// clock, so the passes are comparable with one another, not with a
    /// paced frame.
    static func costIfRequested() {
        let arguments=CommandLine.arguments
        guard let index=arguments.firstIndex(of:"--frame-cost") else { return }
        do {
            guard arguments.count>=index+3 else { throw RenderError.unavailable("Usage: --frame-cost track-directory car-directory [WIDTHxHEIGHT] [m2Air|balanced|high]") }
            var width=2560,height=1664
            if arguments.count>index+3 {
                let parts=arguments[index+3].split(separator:"x").compactMap { Int($0) }
                if parts.count==2 { width=parts[0];height=parts[1] }
            }
            let preset=arguments.count>index+4 ? RenderSettings.Preset(rawValue:arguments[index+4]) ?? .m2Air:.m2Air
            let track=URL(fileURLWithPath:arguments[index+1])
            let content=try DrivingContent.load(track:track,car:URL(fileURLWithPath:arguments[index+2]))
            // `--archive`: through the saved pipeline archive, as the window does.
            let archive: PipelineArchive? = arguments.contains("--archive")
                ? try PipelineArchive(device:MTLCreateSystemDefaultDevice()!,directory:FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true).appendingPathComponent("TORCSMac",isDirectory:true))
                : nil
            var settings=RenderSettings(preset:preset)
            settings.upscalingMode = .resolve   // as the game sets it; `--render-off metalfx` for the scaler
            DrivingSession.applyRenderOff(&settings)
            let renderer=try ForwardRenderer(settings:settings,archive:archive)
            if let archive { print("archive \(archive.url.lastPathComponent) loaded=\(archive.loaded)") }
            renderer.passTimer=try PassTimer(device:renderer.device)
            // `--full-blur`: every streak gathered from the scene itself, to compare.
            if arguments.contains("--full-blur") { renderer.motionBlur.usesHalfResolution=false }
            // With `--field N` there are N cars of the model on the grid,
            // each after the first in its entrant's livery; with `--livery N`
            // the one car is in entrant N's.
            func count(_ flag: String) -> Int? { arguments.firstIndex(of:flag).flatMap { $0+1<arguments.count ? Int(arguments[$0+1]):nil } }
            let fieldSize=min(max(count("--field") ?? 1,1),content.gridSlots.count)
            let dressed=count("--livery")
            // With `--plain` the field is all in the model's own paint, as it was before liveries.
            let designs=arguments.contains("--plain") ? []:dressed.map { [CarLivery.design(entrant:$0)] } ?? (1..<fieldSize).map { CarLivery.design(entrant:$0) }
            // With `--livery-report`: what the livery baker makes of the car.
            if arguments.contains("--livery-report") {
                let loaded=content.car.scenes[0]
                let scene=try RenderScene(loaded.asset.scene,car:true,subdivisionLevels:0)
                let atlas=CarLivery.atlas(of:scene) ?? ""
                let prepared=loaded.textures[atlas]?.pyramid.levels.first.flatMap { CarLivery.Prepared(scene:scene,atlas:atlas,image:$0) }
                print("livery \(content.car.name): \(atlas) "+(prepared?.report ?? "cannot be painted"))
                var edges: Float=0,edgeCount=0,triangles=0
                for batch in scene.batches {
                    let v=batch.mesh.vertices,i=batch.mesh.indices
                    for t in stride(from:0,to:i.count-2,by:3) {
                        triangles += 1
                        for k in 0..<3 { edges += simd_distance(v[Int(i[t+k])].position,v[Int(i[t+(k+1)%3])].position);edgeCount += 1 }
                    }
                }
                print(String(format:"mesh %@: %d triangles, mean edge %.3f m",content.car.name,triangles,edges/Float(max(edgeCount,1))))
                // With `--livery-dump FILE.png` and `--livery N`: entrant N's picture of the car, as it is made.
                let file=arguments.firstIndex(of:"--livery-dump").flatMap { $0+1<arguments.count ? arguments[$0+1]:nil }
                if let file,let made=prepared?.paint(CarLivery.design(entrant:dressed ?? 1)) {
                    // A texture's rows run bottom to top; a picture's, top to bottom.
                    let texels=made.rgba8,stride=made.width*4
                    var rows=[UInt8]();rows.reserveCapacity(texels.count)
                    for row in (0..<made.height).reversed() { rows.append(contentsOf:texels[row*stride..<(row+1)*stride]) }
                    try writePNG(Data(rows),width:made.width,height:made.height,output:URL(fileURLWithPath:file))
                }
                exit(0)
            }
            let started=ProcessInfo.processInfo.systemUptime
            let resources=try SessionRenderResources(
                device:renderer.device,scenes:content.renderScenes,
                road:content.simulation.road.geometry,pits:content.simulation.road.pits,terrain:TerrainParameters(),
                materials:ModernDrivingRenderer.materialsDirectory(beside:track),
                liveries:designs.map { SessionRenderResources.Livery(body:SessionRenderResources.bodyResource,design:$0) })
            if !designs.isEmpty { print(String(format:"resources with %d liveries in %.2f s",designs.count,ProcessInfo.processInfo.systemUptime-started)) }
            renderer.dressSky(from:resources.materials,directory:ModernDrivingRenderer.materialsDirectory(beside:track),track:content.track.name)
            // With `--overcast`: the sky under full cloud (the lighting stays the clear day's).
            if arguments.contains("--overcast") { renderer.overcast=1 }
            // With `--substitutions`: which of the circuit's textures a generated set replaced.
            if arguments.contains("--substitutions"),let library=resources.materials {
                for (texture,set) in library.substitutions.sorted(by:{ $0.key<$1.key }) { print("substituted \(texture) -> \(set)") }
            }
            let lighting=ModernDrivingRenderer.lighting(from:content.graphics)
            renderer.roadPaint.set(content.gridSlots.map { RoadPaint.Box(centre:$0.world,yaw:$0.yaw) })
            let pose=try VehiclePresentation(content.simulation.visualSnapshot)
            let body=pose.body
            let centre=SIMD3(body[3].x,body[3].y,body[3].z),forward=simd_normalize(SIMD3(body[0].x,body[0].y,body[0].z))
            var camera=RenderCamera(eye:centre-forward*6+SIMD3(0,0,2),target:centre+forward*10,verticalFieldOfView:40 * .pi/180,near:1,far:4000)
            // `--chase`, or `--view NAME` for any of the game's cameras
            // (`driver` is the view from the seat): the camera as the game
            // has it, at the grid.
            let named=arguments.firstIndex(of:"--view").flatMap { $0+1<arguments.count ? arguments[$0+1].lowercased():nil }
            let seat=named.flatMap { name in DrivingCameraPreset.allCases.first { $0.rawValue.lowercased() == name || "\($0)" == name } }
                ?? (arguments.contains("--chase") ? DrivingCameraPreset.chase:nil)
            if let seat {
                // The game's own camera, settled as it is in the window.
                var rig=DrivingCameraRig()
                let world=try CameraWorld(bounds:content.simulation.road.bounds)
                let geometry=content.simulation.road.geometry
                var scene: SceneCamera?
                for _ in 0..<200 {
                    scene=try rig.view(preset:seat,body:body,bonnetPosition:content.bonnetPosition,driverPosition:content.driverPosition,world:world,
                                       roadCameraPosition:nil,yaw:content.simulation.visualSnapshot.body.orientation.z,trackHeading:0) { try geometry.height(at:$0,startingAt:0) }
                }
                if let scene {
                    camera=ModernDrivingRenderer.camera(from:scene)
                    print("chase camera eye=\(scene.eye) target=\(scene.target) fov=\(scene.fieldOfView) clip=\(scene.clippingRange) -> near=\(camera.near) far=\(camera.far)")
                }
            }
            var one=ModernDrivingRenderer.vehicleInstances(pose,drawsDriver:true,drawsCar:true,castsShadow:true)
            if dressed != nil,let body=resources.liveryResources.first { one[0].resource=body }
            var instances=resources.staticInstances()+one
            // What `--orbit` looks at: the car, wherever it was put.
            var subject=centre,heading=forward
            // The field stands on the grid behind the first car, which is
            // moved to pole with the rest.
            if fieldSize>1 {
                let geometry=content.simulation.road.geometry
                let yaw=content.simulation.visualSnapshot.body.orientation.z
                func ground(_ at: SIMD3<Float>) -> Float { (try? geometry.height(at:SIMD2(at.x,at.y),startingAt:0)) ?? at.z }
                instances=resources.staticInstances()
                for index in 0..<fieldSize {
                    let slot=content.gridSlots[index]
                    let turn=simd_float4x4(simd_quatf(angle:slot.yaw-yaw,axis:SIMD3(0,0,1)))
                    var back=matrix_identity_float4x4,to=matrix_identity_float4x4
                    back.columns.3=SIMD4(-centre.x,-centre.y,-centre.z,1)
                    to.columns.3=SIMD4(slot.world.x,slot.world.y,centre.z+ground(slot.world)-ground(centre),1)
                    let move=to*turn*back
                    if index==0 {
                        subject=SIMD3(to.columns.3.x,to.columns.3.y,to.columns.3.z)
                        let h=turn*SIMD4(forward,0);heading=SIMD3(h.x,h.y,h.z)
                    }
                    for (part,instance) in one.enumerated() {
                        var placed=instance
                        placed.transform=move*instance.transform
                        if part==0,index>0,resources.liveryResources.indices.contains(index-1) { placed.resource=resources.liveryResources[index-1] }
                        instances.append(placed)
                    }
                }
            }
            renderer.resetsHistoryPerRender=false
            var frames: [Double]=[],passes: [String:[Double]]=[:],order: [String]=[]
            // With `--animate` time runs as it does in the window, so anything
            // that moves with it (wind in the trees, their shadows) is redrawn.
            let animate=arguments.contains("--animate")
            // With `--pace HZ` a frame is rendered once per interval and the
            // GPU idles in between, as it does behind a display.
            let pace=arguments.firstIndex(of:"--pace").flatMap { $0+1<arguments.count ? Double(arguments[$0+1]):nil }
            // With `--lap N` the frame is measured from N viewpoints spread
            // round the circuit, behind and above the centreline as the chase
            // camera sits, instead of from the start grid alone: what a lap
            // costs, not what the grid costs.
            var views: [RenderCamera]=[]
            if let n=arguments.firstIndex(of:"--lap").flatMap({ $0+1<arguments.count ? Int(arguments[$0+1]):nil }),n>0 {
                let geometry=content.simulation.road.geometry
                let main=geometry.segments.indices.filter { geometry.segments[$0].role == .main }
                let lapLength=main.reduce(Float(0)) { $0+geometry.segments[$1].length }
                for k in 0..<n {
                    let target=lapLength*Float(k)/Float(n)
                    guard let index=main.last(where:{ geometry.segments[$0].distanceFromStart<=target }) ?? main.first else { continue }
                    let local=TrackLocalPosition(segment:index,toStart:0)
                    let ground=geometry.localToGlobal(local,origin:.middle),heading=geometry.tangent(local)
                    let at=SIMD3(ground.x,ground.y,(try? geometry.height(at:ground,startingAt:index)) ?? 0)
                    let along=SIMD3(cos(heading),sin(heading),0)
                    // With `--turn DEGREES` each view looks that far to the left of
                    // the road (negative for the right): at what stands beside
                    // the track, which a view down the road sees only edge on.
                    let turn=(arguments.firstIndex(of:"--turn").flatMap { $0+1<arguments.count ? Float(arguments[$0+1]):nil } ?? 0) * .pi/180
                    let look=SIMD3(cos(heading+turn),sin(heading+turn),0)
                    views.append(RenderCamera(eye:at-along*6+SIMD3(0,0,2),target:at-along*6+look*16+SIMD3(0,0,turn == 0 ? 0:2),verticalFieldOfView:camera.verticalFieldOfView,near:camera.near,far:camera.far))
                }
            }
            // With `--garage N` there is one view: of the Nth pit garage from
            // the lane in front of it, `--from METRES` away (eleven if not
            // given) and `--aside METRES` along the lane from square on.
            if let n=arguments.firstIndex(of:"--garage").flatMap({ $0+1<arguments.count ? Int(arguments[$0+1]):nil }) {
                let road=content.simulation.road
                let garages=PitGeneration.footprints(road.geometry,pits:road.pits)
                // With `--garage-plan` as well, the row is listed: each
                // garage's length, how far it is to the next and how much
                // the lane climbs along it, and what stands in the open ones.
                if arguments.contains("--garage-plan") {
                    for (i,g) in garages.enumerated() {
                        let f=g.floor,mid=(f[0]+f[1])/2
                        let next=i+1<garages.count ? (garages[i+1].floor[0]+garages[i+1].floor[1])/2:mid
                        print(String(format:"garage %2d length %.2f  to next %.2f  climbs %+.2f",i+1,simd_length(SIMD2(f[1].x-f[0].x,f[1].y-f[0].y)),simd_length(SIMD2(next.x-mid.x,next.y-mid.y)),f[1].z-f[0].z))
                    }
                    // What lies between the road and the garages, at each stall.
                    if let side=road.pits.side {
                        var seen=Set<String>()
                        for stall in road.pits.positions where road.geometry.segments.indices.contains(stall.segment) {
                            var line="",current=stall.segment,steps=0
                            while steps<8,let next=side == .right ? road.geometry.segments[current].right:road.geometry.segments[current].left,road.geometry.segments.indices.contains(next) {
                                let g=road.geometry.segments[next]
                                line += String(format:" | %@ %@ %@ w=%.1f h=%.2f","\(g.role)","\(g.style)",g.surface.material,road.geometry.width(segment:next,toStart:0),g.curbHeight)
                                current=next;steps += 1
                            }
                            let m=road.geometry.segments[stall.segment]
                            let barrier=side == .right ? m.rightBarrier:m.leftBarrier
                            line += " || barrier \(barrier.map { "\($0.style) \($0.surface.material) h=\($0.height)" } ?? "none")"
                            if seen.insert(line).inserted { print(String(format:"pit side %@ lane %.1f stall toRight %.1f:","\(side)",road.pits.laneWidth,stall.toRight)+line) }
                        }
                    }
                    let contents=PitGeneration.contents(road.geometry,pits:road.pits)
                    print("contents: \(contents.count) garages, crew \(contents.reduce(0) { $0+$1.crew.triangleCount }) triangles, kit \(contents.reduce(0) { $0+$1.kit.triangleCount }) triangles; most in one \(contents.map { $0.crew.triangleCount+$0.kit.triangleCount+$0.stand.triangleCount }.max() ?? 0)")
                    print("pit wall: \(contents.filter { !$0.stand.isEmpty }.count) stands of \(contents.map { $0.stand.triangleCount }.max() ?? 0) triangles, fence \(PitGeneration.fence(road.geometry,pits:road.pits).triangleCount) triangles")
                }
                if garages.indices.contains(n-1) {
                    let f=garages[n-1].floor
                    let from=arguments.firstIndex(of:"--from").flatMap { $0+1<arguments.count ? Float(arguments[$0+1]):nil } ?? 11
                    let aside=arguments.firstIndex(of:"--aside").flatMap { $0+1<arguments.count ? Float(arguments[$0+1]):nil } ?? 0
                    let front=simd_normalize(SIMD3(f[0].x-f[3].x,f[0].y-f[3].y,0)),along=simd_normalize(f[1]-f[0])
                    let middle=(f[0]+f[1])/2
                    // With `--outward` the view is the other way: from that
                    // place out across the lane, at the pit wall and the track.
                    views=[arguments.contains("--outward")
                        ? RenderCamera(eye:middle+front*from+along*aside+SIMD3(0,0,1.7),target:middle+front*(from+20)+SIMD3(0,0,1.0),verticalFieldOfView:camera.verticalFieldOfView,near:0.3,far:camera.far)
                        : RenderCamera(eye:middle+front*from+along*aside+SIMD3(0,0,1.7),target:middle-front*2+SIMD3(0,0,1.5),verticalFieldOfView:camera.verticalFieldOfView,near:0.3,far:camera.far)]
                } else { print("no garage \(n): the circuit has \(garages.count)") }
            }
            // With `--orbit DEGREES[,DEGREES…]` the views are of the car
            // itself, from that far round it (0 from behind, 90 from its
            // left, 180 from in front), `--orbit-distance METRES` away (five
            // if not given) and `--orbit-height METRES` up (1.2).
            if let list=arguments.firstIndex(of:"--orbit").flatMap({ $0+1<arguments.count ? arguments[$0+1]:nil }) {
                func number(_ flag: String,_ fallback: Float) -> Float { arguments.firstIndex(of:flag).flatMap { $0+1<arguments.count ? Float(arguments[$0+1]):nil } ?? fallback }
                let distance=number("--orbit-distance",5),lift=number("--orbit-height",1.2)
                let left=simd_normalize(simd_cross(SIMD3<Float>(0,0,1),heading))
                // `--orbit-back METRES`: about a point that far behind the car, to take in a field.
                let about=subject-heading*number("--orbit-back",0)
                views=list.split(separator:",").compactMap { Float($0) }.map { degrees in
                    let a=degrees * .pi/180
                    let out = -heading*cos(a)+left*sin(a)
                    return RenderCamera(eye:about+out*distance+SIMD3(0,0,lift),target:about+SIMD3(0,0,0.25),verticalFieldOfView:30 * .pi/180,near:0.2,far:camera.far)
                }
            }
            let perView=18
            let speed=arguments.firstIndex(of:"--speed").flatMap { $0+1<arguments.count ? Float(arguments[$0+1]):nil } ?? 0
            let dump=arguments.firstIndex(of:"--dump").flatMap { $0+1<arguments.count ? URL(fileURLWithPath:arguments[$0+1],isDirectory:true):nil }
            if let dump { try FileManager.default.createDirectory(at:dump,withIntermediateDirectories:true) }
            let total=views.isEmpty ? (pace==nil ? 60:240):views.count*perView
            var next=ProcessInfo.processInfo.systemUptime
            for frame in 0..<total {
                if !views.isEmpty {
                    camera=views[frame/perView]
                    // `--speed MPS`: the viewpoint travels forward at that
                    // speed, so the frame has motion to blur as a drive does.
                    if speed != 0 {
                        let step=simd_normalize(camera.target-camera.eye)*(speed/60*Float(frame%perView))
                        camera.eye += step;camera.target += step
                    }
                    if frame%perView==0 { renderer.resetHistory() }
                }
                if let pace {
                    next += 1/pace
                    let wait=next-ProcessInfo.processInfo.systemUptime
                    if wait>0 { Thread.sleep(forTimeInterval:wait) } else { next=ProcessInfo.processInfo.systemUptime }
                }
                // `--uptime` starts time where the window's does: at the machine's uptime.
                if animate { renderer.animationTime=Double(frame)/60+(arguments.contains("--uptime") ? CACurrentMediaTime():1) }
                let pixels=try renderer.render(resources:resources.resources,instances:instances,camera:camera,lighting:lighting,width:width,height:height)
                // `--dump DIR`: the last frame of each viewpoint as a PNG, for
                // comparing the picture before and after a change to the shaders.
                if let dump,!views.isEmpty,frame%perView==perView-1 {
                    try writePNG(Data(pixels),width:width,height:height,output:dump.appendingPathComponent(String(format:"view-%02d.png",frame/perView)))
                }
                // Without `--lap` there is one view, the camera's: its last frame.
                if let dump,views.isEmpty,frame==total-1 {
                    try writePNG(Data(pixels),width:width,height:height,output:dump.appendingPathComponent("view-00.png"))
                }
                guard views.isEmpty ? frame>=total/3:frame%perView>=perView/3 else { continue }
                frames.append(renderer.lastGPUTime*1000)
                for sample in renderer.lastPassTimes {
                    if passes[sample.name]==nil { order.append(sample.name) }
                    passes[sample.name,default:[]].append(sample.seconds*1000)
                }
            }
            func median(_ values: [Double]) -> Double { let s=values.sorted();return s.isEmpty ? 0:s[s.count/2] }
            print(String(format:"frame-cost %@ %dx%d preset=%@ gpu=%.2f ms draws=%d triangles=%d",content.track.name,width,height,preset.rawValue,median(frames),renderer.lastDrawCount,renderer.lastTriangleCount))
            for name in order.sorted(by:{ median(passes[$0]!)>median(passes[$1]!) }) {
                print(String(format:"  %-30@ %6.2f ms",name as NSString,median(passes[name]!)))
            }
            exit(0)
        } catch { FileHandle.standardError.write(Data("torcs: \(error)\n".utf8));exit(2) }
    }
    static func render(_ subject: Subject,track: URL,car: URL,output: URL,width: Int,height: Int,livery: CarLivery.Design? = nil) throws {
        let content=try DrivingContent.load(track:track,car:car)
        let renderer=try ForwardRenderer()
        let resources=try SessionRenderResources(
            device:renderer.device,scenes:content.renderScenes,
            road:content.simulation.road.geometry,pits:content.simulation.road.pits,terrain:TerrainParameters(),
            materials:ModernDrivingRenderer.materialsDirectory(beside:track),
            liveries:livery.map { [SessionRenderResources.Livery(body:SessionRenderResources.bodyResource,design:$0)] } ?? [])
        let lighting=ModernDrivingRenderer.lighting(from:content.graphics)
        let pose=try VehiclePresentation(content.simulation.visualSnapshot)
        let body=pose.body
        let centre=SIMD3(body[3].x,body[3].y,body[3].z)
        let forward=simd_normalize(SIMD3(body[0].x,body[0].y,body[0].z))
        let right=simd_normalize(SIMD3(body[1].x,body[1].y,body[1].z))
        let camera: RenderCamera
        var instances=resources.staticInstances()
        switch subject {
        case .car:
            // Three-quarter front, low, the whole car in frame with air around it.
            let length=max(content.dimensions.x,3.5)
            camera=RenderCamera(eye:centre+forward*(length*1.05)+right*(length*0.82)+SIMD3(0,0,1.15),
                                target:centre+SIMD3(0,0,0.42),
                                verticalFieldOfView:30 * .pi/180,near:0.2,far:4000)
            var parts=ModernDrivingRenderer.vehicleInstances(pose,drawsDriver:true,drawsCar:true,castsShadow:true)
            if let body=resources.liveryResources.first,!parts.isEmpty { parts[0].resource=body }
            instances += parts
        case .track:
            // From the back of the grid, a little above a driver's eye,
            // looking down the start straight.
            camera=RenderCamera(eye:centre-forward*26-right*1.5+SIMD3(0,0,3.4),
                                target:centre+forward*80+SIMD3(0,0,2.2),
                                verticalFieldOfView:52 * .pi/180,near:0.5,far:6000)
        }
        // The exposure meter and the temporal passes settle over a few frames.
        var pixels: [UInt8]=[]
        let resets=renderer.resetsHistoryPerRender
        renderer.resetsHistoryPerRender=false
        renderer.resetHistory()
        for _ in 0..<24 {
            pixels=try renderer.render(resources:resources.resources,instances:instances,camera:camera,
                                       lighting:lighting,width:width,height:height)
        }
        renderer.resetsHistoryPerRender=resets
        try writePNG(Data(pixels),width:width,height:height,output:output)
        print("preview \(subject.rawValue) \(output.path) \(width)x\(height)")
    }
}
