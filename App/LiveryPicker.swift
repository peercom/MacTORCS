// SPDX-License-Identifier: GPL-2.0-only
// The player's own livery: what it is, the row on the car screen that
// chooses it, and the car's picture drawn again in it.
import AppKit
import SwiftUI
import simd
import TORCSRaceEngine
import TORCSRender

/// The livery the player races in, kept between launches: a set of colours
/// (or none, the car as it was painted), a pattern and a number.
@MainActor @Observable final class PlayerLivery {
    static let shared=PlayerLivery()
    /// Which of `CarLivery.colourNames`; below nought for the car as painted.
    private(set) var colours: Int
    private(set) var pattern: CarLivery.Pattern
    private(set) var number: Int
    init(defaults: UserDefaults = .standard) {
        // `integer(forKey:)` and not a cast: a value given on the command
        // line (`-liveryColours 3`) is a string.
        colours=defaults.object(forKey:"liveryColours") == nil ? -1:defaults.integer(forKey:"liveryColours")
        pattern=CarLivery.Pattern(rawValue:UInt8(clamping:defaults.integer(forKey:"liveryPattern"))) ?? .stripes
        number=defaults.object(forKey:"liveryNumber") == nil ? 1:min(max(defaults.integer(forKey:"liveryNumber"),1),99)
    }
    /// The design, or nil for the car as it was painted.
    var design: CarLivery.Design? { CarLivery.design(colours:colours,pattern:pattern,number:number) }
    func choose(colours: Int? = nil,pattern: CarLivery.Pattern? = nil,number: Int? = nil,defaults: UserDefaults = .standard) {
        if let colours { self.colours=colours;defaults.set(colours,forKey:"liveryColours") }
        if let pattern { self.pattern=pattern;defaults.set(Int(pattern.rawValue),forKey:"liveryPattern") }
        if let number { self.number=min(max(number,1),99);defaults.set(self.number,forKey:"liveryNumber") }
    }
    static func title(_ pattern: CarLivery.Pattern) -> String {
        switch pattern {
        case .stripes: "Stripes"
        case .sill: "Sill"
        case .sweep: "Sweep"
        case .nose: "Nose"
        case .hoop: "Hoop"
        case .belt: "Belt"
        }
    }
    var summary: String {
        colours<0 ? "As painted":"\(CarLivery.colourNames[min(colours,CarLivery.colourNames.count-1)]) · \(Self.title(pattern)) · No. \(number)"
    }
}

/// A car's menu picture in a livery. The picture is the game's own
/// rendering of the car on a grid, as the library's are, made by a second
/// copy of the game in the background (two or three seconds) and kept; the
/// menu shows the car as painted until it is there.
@MainActor @Observable final class LiveryPreview {
    static let shared=LiveryPreview()
    /// Pictures that are made, by car and design.
    private var ready: [String:URL]=[:]
    /// The last picture shown of each car, which stays up while the next
    /// is made: without it every step through the colours showed the car
    /// as painted for two seconds.
    private var last: [String:URL]=[:]
    /// A picture is being made.
    private(set) var busy=false
    private var running: Process?
    private var waiting: DispatchWorkItem?
    /// How many pictures are kept; the oldest go.
    static let kept=24
    static var directory: URL? {
        try? FileManager.default.url(for:.cachesDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("TORCSMac",isDirectory:true).appendingPathComponent("livery-previews",isDirectory:true)
    }
    static func key(_ car: CarDescriptor,_ design: CarLivery.Design) -> String { "\(car.id)-\(design.signature)" }
    /// The picture, if it has been made.
    func picture(of car: CarDescriptor,in design: CarLivery.Design?) -> URL? {
        guard let design else { return nil }
        let key=Self.key(car,design)
        if let made=ready[key] { return made }
        // One kept from another day.
        if let kept=Self.directory?.appendingPathComponent(key+".png"),FileManager.default.fileExists(atPath:kept.path) { return kept }
        return last[car.id]
    }
    /// Has the picture made, unless it is; a later request takes the place
    /// of one still waiting or being made, so stepping through the colours
    /// makes one picture, the last.
    func request(_ car: CarDescriptor,on track: URL?,livery: PlayerLivery) {
        waiting?.cancel();waiting=nil
        if let running,running.isRunning { running.terminate() }
        running=nil;busy=false
        let colours=livery.colours,pattern=livery.pattern
        guard let design=livery.design,let track,let directory=Self.directory,let game=Bundle.main.executableURL else { return }
        let key=Self.key(car,design)
        let output=directory.appendingPathComponent(key+".png")
        if ready[key]==nil,FileManager.default.fileExists(atPath:output.path) { ready[key]=output }
        if let made=ready[key] { last[car.id]=made;return }
        busy=true
        let work=DispatchWorkItem { [weak self] in
            guard let self else { return }
            try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            let partial=directory.appendingPathComponent(key+".partial.png")
            let process=Process()
            process.executableURL=game
            process.arguments=["--render-preview","car",track.path,car.directory.path,partial.path,"1280x720",
                               "--livery-colours","\(colours)","--livery-pattern","\(pattern.rawValue)","--livery-number","\(design.number)"]
            process.standardOutput=FileHandle.nullDevice;process.standardError=FileHandle.nullDevice
            process.terminationHandler={ finished in
                let made=finished.terminationStatus==0
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.running === finished { self.running=nil;self.busy=false }
                    guard made,FileManager.default.fileExists(atPath:partial.path) else {
                        try? FileManager.default.removeItem(at:partial);return
                    }
                    try? FileManager.default.removeItem(at:output)
                    guard (try? FileManager.default.moveItem(at:partial,to:output)) != nil else { return }
                    self.ready[key]=output;self.last[car.id]=output
                    Self.prune(directory,keeping:output)
                }
            }
            do { try process.run();self.running=process } catch { self.running=nil;self.busy=false }
        }
        waiting=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35,execute:work)
    }
    /// Keeps the newest pictures and removes the rest.
    static func prune(_ directory: URL,keeping: URL) {
        guard let files=try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.contentModificationDateKey]) else { return }
        let pictures=files.filter { $0.pathExtension=="png" && !$0.lastPathComponent.hasSuffix(".partial.png") }
            .sorted { (date($0) ?? .distantPast)>(date($1) ?? .distantPast) }
        for old in pictures.dropFirst(kept) where old != keeping { try? FileManager.default.removeItem(at:old) }
    }
    private static func date(_ url: URL) -> Date? { try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate }
}

/// Two colours in a disc: a set of colours, to choose it by.
private struct Swatch: View {
    let base,accent: SIMD3<Float>
    let selected: Bool
    private func colour(_ c: SIMD3<Float>) -> Color { Color(.sRGB,red:Double(c.x),green:Double(c.y),blue:Double(c.z)) }
    var body: some View {
        ZStack {
            Circle().fill(colour(base))
            Circle().trim(from:0,to:0.5).fill(colour(accent)).rotationEffect(.degrees(-45)).padding(5)
            Circle().strokeBorder(selected ? Color.white:Color.white.opacity(0.18),lineWidth:selected ? 2.5:1)
        }.frame(width:28,height:28).scaleEffect(selected ? 1.12:1)
    }
}

/// The row on the car screen where the player's livery is chosen.
struct LiveryPicker: View {
    let livery: PlayerLivery
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(alignment:.firstTextBaseline) {
                Text("YOUR LIVERY").font(GameTheme.label(12,weight:.bold)).foregroundStyle(GameTheme.accent).tracking(1.5)
                Spacer()
                Text(livery.summary).font(GameTheme.label(12,weight:.medium)).foregroundStyle(GameTheme.textSecondary).lineLimit(1)
            }
            HStack(spacing:7) {
                Button("As painted") { livery.choose(colours:-1) }.buttonStyle(ChipStyle(selected:livery.colours<0))
                ForEach(CarLivery.colourNames.indices,id:\.self) { set in
                    if let colours=CarLivery.colours(set) {
                        Button { livery.choose(colours:set) } label: { Swatch(base:colours.base,accent:colours.accent,selected:livery.colours==set) }
                            .buttonStyle(.plain).help(CarLivery.colourNames[set]).accessibilityLabel(CarLivery.colourNames[set])
                    }
                }
            }
            HStack(spacing:7) {
                ForEach(CarLivery.Pattern.allCases,id:\.rawValue) { pattern in
                    Button(PlayerLivery.title(pattern)) { livery.choose(pattern:pattern) }.buttonStyle(ChipStyle(selected:livery.colours>=0 && livery.pattern==pattern))
                }
                Spacer(minLength:8)
                Text("No.").font(GameTheme.label(13,weight:.semibold)).foregroundStyle(GameTheme.textSecondary)
                NumberStepper(value:Binding(get:{ livery.number },set:{ livery.choose(number:$0) }),range:1...99)
            }.disabled(livery.colours<0).opacity(livery.colours<0 ? 0.4:1)
        }
    }
}
