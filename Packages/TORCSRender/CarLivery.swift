// SPDX-License-Identifier: GPL-2.0-only
import Foundation
import simd
import TORCSAssets

/// A car's paintwork, made again for each driver.
///
/// A TORCS car model has one painted picture, so a field of one model was
/// that many copies of one car. A livery is a second picture made from the
/// first: the paint is found by its colour, and where it was a design is
/// laid, not in the picture's own space, where a door is wherever its
/// author put it, but on the car: every texel of the picture is given the
/// place on the body it is drawn at, and a stripe is a stripe along the
/// car, a number a disc on its door. What is not paint — panel lines,
/// vents, lamps, lettering — is left as it was drawn.
public enum CarLivery {
    /// Changes whenever a livery's picture would: the pictures are kept.
    public static let version = 3

    public enum Pattern: UInt8, CaseIterable, Sendable {
        /// Two stripes over the car from nose to tail.
        case stripes
        /// The lower third in the second colour.
        case sill
        /// The rear in the second colour, the line between leaning forward.
        case sweep
        /// The nose in the second colour, swept back along the flanks.
        case nose
        /// A band round the car behind its doors.
        case hoop
        /// A belt along each side and a stripe down the middle.
        case belt
    }

    public struct Design: Hashable, Sendable {
        /// sRGB, 0 to 1.
        public var base: SIMD3<Float>, accent: SIMD3<Float>, trim: SIMD3<Float>
        public var pattern: Pattern
        /// The race number, 1 to 99; 0 for none.
        public var number: Int

        public init(base: SIMD3<Float>, accent: SIMD3<Float>, trim: SIMD3<Float>, pattern: Pattern, number: Int) {
            self.base = base; self.accent = accent; self.trim = trim
            self.pattern = pattern; self.number = number
        }

        /// A word for the design that changes whenever its picture would.
        public var signature: String {
            func hex(_ c: SIMD3<Float>) -> String {
                String(format: "%02x%02x%02x", Int((c.x * 255).rounded()), Int((c.y * 255).rounded()), Int((c.z * 255).rounded()))
            }
            return "v\(CarLivery.version)-\(hex(base))-\(hex(accent))-\(hex(trim))-\(pattern.rawValue)-\(number)"
        }
    }

    /// Team colours: body, second colour, and the colour of the fine lines.
    static let palette: [(base: SIMD3<Float>, accent: SIMD3<Float>, trim: SIMD3<Float>)] = [
        (SIMD3(0.76, 0.05, 0.04), SIMD3(0.93, 0.93, 0.91), SIMD3(0.05, 0.05, 0.05)),
        (SIMD3(0.04, 0.09, 0.30), SIMD3(0.95, 0.77, 0.07), SIMD3(0.93, 0.93, 0.91)),
        (SIMD3(0.92, 0.92, 0.90), SIMD3(0.05, 0.24, 0.62), SIMD3(0.78, 0.07, 0.05)),
        (SIMD3(0.03, 0.23, 0.12), SIMD3(0.84, 0.67, 0.20), SIMD3(0.93, 0.93, 0.91)),
        (SIMD3(0.93, 0.41, 0.03), SIMD3(0.05, 0.05, 0.05), SIMD3(0.93, 0.93, 0.91)),
        (SIMD3(0.05, 0.05, 0.055), SIMD3(0.78, 0.05, 0.05), SIMD3(0.70, 0.71, 0.72)),
        (SIMD3(0.95, 0.79, 0.04), SIMD3(0.05, 0.05, 0.05), SIMD3(0.93, 0.93, 0.91)),
        (SIMD3(0.60, 0.62, 0.64), SIMD3(0.74, 0.05, 0.05), SIMD3(0.05, 0.05, 0.05)),
        (SIMD3(0.33, 0.60, 0.84), SIMD3(0.93, 0.93, 0.91), SIMD3(0.04, 0.09, 0.30)),
        (SIMD3(0.31, 0.09, 0.46), SIMD3(0.93, 0.93, 0.91), SIMD3(0.95, 0.77, 0.07)),
        (SIMD3(0.02, 0.40, 0.40), SIMD3(0.93, 0.93, 0.91), SIMD3(0.93, 0.41, 0.03)),
        (SIMD3(0.36, 0.04, 0.08), SIMD3(0.91, 0.85, 0.69), SIMD3(0.05, 0.05, 0.05)),
        (SIMD3(0.52, 0.78, 0.09), SIMD3(0.05, 0.05, 0.05), SIMD3(0.93, 0.93, 0.91)),
        (SIMD3(0.83, 0.11, 0.40), SIMD3(0.93, 0.93, 0.91), SIMD3(0.05, 0.05, 0.05)),
    ]

    /// What the sets of colours are called, for a menu.
    public static let colourNames = [
        "Red & white", "Navy & yellow", "White & blue", "Green & gold", "Orange & black", "Black & red", "Yellow & black",
        "Silver & red", "Sky & white", "Purple & white", "Teal & white", "Maroon & cream", "Lime & black", "Pink & white",
    ]

    /// The colours of one set, for showing it: body and second colour.
    public static func colours(_ set: Int) -> (base: SIMD3<Float>, accent: SIMD3<Float>)? {
        palette.indices.contains(set) ? (palette[set].base, palette[set].accent) : nil
    }

    /// The colours no driver has, for the driver whose own the player took.
    static let reserve: (base: SIMD3<Float>, accent: SIMD3<Float>, trim: SIMD3<Float>) =
        (SIMD3(0.24, 0.26, 0.29), SIMD3(0.93, 0.41, 0.03), SIMD3(0.93, 0.93, 0.91))

    static let numbers = [7, 12, 23, 31, 44, 5, 18, 27, 63, 9, 36, 51, 16, 77, 3, 21, 88, 14, 42, 66, 2, 55, 19, 33]

    /// A design of the player's choosing: one of the sets of colours, a
    /// pattern and a number. Nil for a set there is not, which is how the
    /// car "as painted" is said.
    public static func design(colours set: Int, pattern: Pattern, number: Int) -> Design? {
        guard palette.indices.contains(set) else { return nil }
        let colours = palette[set]
        return Design(base: colours.base, accent: colours.accent, trim: colours.trim,
                      pattern: pattern, number: min(max(number, 1), 99))
    }

    /// The design an entrant races in, whatever the car: the same driver is
    /// the same colours and the same number in every race. Entrant 0 is the
    /// player, whose design is their own (`design(colours:pattern:number:)`)
    /// or none, the car as it was painted.
    ///
    /// - Parameter player: the player's design, if they chose one. The
    ///   driver whose colours those are races in the reserve colours, and
    ///   one whose number it is in 99, so the player is not taken for
    ///   anybody and nobody else's car changes.
    public static func design(entrant: Int, beside player: Design? = nil) -> Design {
        let k = max(entrant - 1, 0)
        var colours = palette[k % palette.count]
        // A second time round the colours, the pattern is another.
        let pattern = Pattern.allCases[(k * 5 + k / palette.count) % Pattern.allCases.count]
        var number = numbers[k % numbers.count]
        if let player {
            if player.base == colours.base, player.accent == colours.accent { colours = reserve }
            if player.number == number { number = player.number == 99 ? 98 : 99 }
        }
        return Design(base: colours.base, accent: colours.accent, trim: colours.trim, pattern: pattern, number: number)
    }

    // MARK: - Where each texel is on the car

    /// The picture laid out on the car: for each texel the paint is drawn
    /// with, where on the body it is and which way it faces.
    public struct Canvas: Sendable {
        public let width: Int, height: Int
        var x: [Float], y: [Float], z: [Float]
        var nx: [Int8], ny: [Int8], nz: [Int8]
        /// Bit 0: bodywork is drawn with this texel. Bit 1: so is the
        /// other side of the car, mirrored. Bit 2: beside one that is.
        /// Bit 3: another part of the car is drawn with it, and it is left.
        var flags: [UInt8]
        /// Whether a texel is the bodywork's to paint.
        func paintable(_ index: Int) -> Bool { flags[index] & 5 != 0 }
        /// Rear and nose, half the width, sill and roof, in the car's space.
        public internal(set) var rear: Float = 0, nose: Float = 1, halfWidth: Float = 1, floor: Float = 0, roof: Float = 1
        /// Metres to a texel, on average.
        public internal(set) var texel: Float = 0.01
        /// Where a number goes on a door (along the car and up it) and how
        /// big; nil if the sides are too low or drawn from one picture.
        public internal(set) var door: (centre: SIMD2<Float>, radius: Float)?
        /// Where a number goes on the bonnet, or the roof.
        public internal(set) var top: (centre: Float, radius: Float)?
        /// Texels bodywork is drawn with.
        public internal(set) var painted = 0
        /// How much of the sides is one picture for both.
        public internal(set) var sharedSides: Float = 0
    }

    /// The picture a car's bodywork is mostly drawn with.
    public static func atlas(of scene: RenderScene) -> String? {
        var area: [String: Float] = [:]
        for batch in scene.batches where batch.carPart == .paint {
            guard let texture = batch.baseTexture else { continue }
            let v = batch.mesh.vertices, i = batch.mesh.indices
            var sum: Float = 0
            for t in stride(from: 0, to: i.count - 2, by: 3) {
                let a = v[Int(i[t])].position, b = v[Int(i[t + 1])].position, c = v[Int(i[t + 2])].position
                sum += simd_length(simd_cross(b - a, c - a))
            }
            area[texture, default: 0] += sum
        }
        return area.max { $0.value < $1.value }?.key
    }

    /// Lays the picture out on the car.
    public static func canvas(_ scene: RenderScene, atlas: String, width: Int, height: Int) -> Canvas {
        let count = width * height
        var canvas = Canvas(width: width, height: height,
                            x: [Float](repeating: 0, count: count), y: [Float](repeating: 0, count: count),
                            z: [Float](repeating: 0, count: count),
                            nx: [Int8](repeating: 0, count: count), ny: [Int8](repeating: 0, count: count),
                            nz: [Int8](repeating: 0, count: count), flags: [UInt8](repeating: 0, count: count))
        var claimed = [Bool](repeating: false, count: count)
        let name = atlas.lowercased()
        let size = SIMD2(Float(width), Float(height))
        var area: Float = 0
        for batch in scene.batches where batch.baseTexture?.lowercased() == name {
            let isPaint = batch.carPart == .paint
            let vertices = batch.mesh.vertices, indices = batch.mesh.indices, transform = batch.mesh.transform
            for t in stride(from: 0, to: indices.count - 2, by: 3) {
                let v = (vertices[Int(indices[t])], vertices[Int(indices[t + 1])], vertices[Int(indices[t + 2])])
                func place(_ p: SIMD3<Float>) -> SIMD3<Float> { let w = transform * SIMD4(p, 1); return SIMD3(w.x, w.y, w.z) }
                let p = (place(v.0.position), place(v.1.position), place(v.2.position))
                var uv = (SIMD2(Float(v.0.uv0.x), Float(v.0.uv0.y)), SIMD2(Float(v.1.uv0.x), Float(v.1.uv0.y)),
                          SIMD2(Float(v.2.uv0.x), Float(v.2.uv0.y)))
                // A picture repeats: the triangle is drawn where it starts.
                let shift = simd_min(simd_min(uv.0, uv.1), uv.2).rounded(.down)
                uv.0 -= shift; uv.1 -= shift; uv.2 -= shift
                let a = uv.0 * size - 0.5, b = uv.1 * size - 0.5, c = uv.2 * size - 0.5
                let double = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                guard abs(double) > 1e-6 else { continue }
                let cross = simd_cross(p.1 - p.0, p.2 - p.0)
                let length = simd_length(cross)
                guard length > 1e-12 else { continue }
                let normal = cross / length
                if isPaint { area += length / 2 }
                let low = simd_min(simd_min(a, b), c), high = simd_max(simd_max(a, b), c)
                let i0 = Int(low.x.rounded(.up)), i1 = Int(high.x.rounded(.down))
                let j0 = Int(low.y.rounded(.up)), j1 = Int(high.y.rounded(.down))
                guard i1 >= i0, j1 >= j0, i1 - i0 < 4 * width, j1 - j0 < 4 * height else { continue }
                for j in j0 ... j1 {
                    for i in i0 ... i1 {
                        let q = SIMD2(Float(i), Float(j))
                        let w0 = ((b.x - q.x) * (c.y - q.y) - (b.y - q.y) * (c.x - q.x)) / double
                        let w1 = ((c.x - q.x) * (a.y - q.y) - (c.y - q.y) * (a.x - q.x)) / double
                        let w2 = 1 - w0 - w1
                        guard w0 >= -0.001, w1 >= -0.001, w2 >= -0.001 else { continue }
                        let index = ((j % height + height) % height) * width + (i % width + width) % width
                        guard isPaint else { claimed[index] = true; continue }
                        let at = p.0 * w0 + p.1 * w1 + p.2 * w2
                        if canvas.flags[index] & 1 != 0 {
                            let was = SIMD3(canvas.x[index], canvas.y[index], canvas.z[index])
                            if simd_distance(was, at) > 0.05 { canvas.flags[index] |= 2 }
                            continue
                        }
                        canvas.flags[index] |= 1
                        canvas.x[index] = at.x; canvas.y[index] = at.y; canvas.z[index] = at.z
                        canvas.nx[index] = Int8((normal.x * 127).rounded())
                        canvas.ny[index] = Int8((normal.y * 127).rounded())
                        canvas.nz[index] = Int8((normal.z * 127).rounded())
                    }
                }
            }
        }
        // What another part is drawn with is that part's: a lamp's lens
        // over the wing it is set in.
        for index in 0 ..< count where claimed[index] { canvas.flags[index] = 8 }
        canvas.painted = canvas.flags.reduce(0) { $0 + Int($1 & 1) }
        if canvas.painted > 0 { canvas.texel = (area / Float(canvas.painted)).squareRoot() }
        // A texture is read between its texels: the paint goes two texels
        // past each island's edge.
        for _ in 0 ..< 2 {
            let before = canvas.flags
            for j in 0 ..< height {
                for i in 0 ..< width {
                    let index = j * width + i
                    guard before[index] == 0 else { continue }
                    for (di, dj) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let ni = i + di, nj = j + dj
                        guard ni >= 0, ni < width, nj >= 0, nj < height else { continue }
                        let from = nj * width + ni
                        guard before[from] & 5 != 0 else { continue }
                        canvas.flags[index] = 4 | (before[from] & 2)
                        canvas.x[index] = canvas.x[from]; canvas.y[index] = canvas.y[from]; canvas.z[index] = canvas.z[from]
                        canvas.nx[index] = canvas.nx[from]; canvas.ny[index] = canvas.ny[from]; canvas.nz[index] = canvas.nz[from]
                        break
                    }
                }
            }
        }
        measure(&canvas)
        return canvas
    }

    /// The car's size, and where its numbers go.
    static func measure(_ canvas: inout Canvas) {
        var xs: [Float] = [], ys: [Float] = [], zs: [Float] = []
        let step = max(canvas.painted / 40_000, 1)
        var n = 0
        for index in canvas.flags.indices where canvas.flags[index] & 1 != 0 {
            n += 1
            guard n % step == 0 else { continue }
            xs.append(canvas.x[index]); ys.append(abs(canvas.y[index])); zs.append(canvas.z[index])
        }
        guard xs.count > 16 else { return }
        func at(_ values: [Float], _ share: Float) -> Float {
            let sorted = values.sorted()
            return sorted[min(max(Int(Float(sorted.count - 1) * share), 0), sorted.count - 1)]
        }
        canvas.rear = at(xs, 0.003); canvas.nose = at(xs, 0.997)
        canvas.halfWidth = max(at(ys, 0.995), 0.1)
        // A wing or an aerial is not the roof.
        canvas.floor = at(zs, 0.01); canvas.roof = at(zs, 0.985)
        let length = canvas.nose - canvas.rear

        // The doors: what faces sideways about the middle of the car.
        var doorZ: [Float] = [], shared = 0, sides = 0
        var topX: [Float] = []
        for index in canvas.flags.indices where canvas.flags[index] & 1 != 0 {
            let along = (canvas.x[index] - canvas.rear) / max(length, 0.1)
            if abs(Int(canvas.ny[index])) > 105 {
                sides += 1
                if canvas.flags[index] & 2 != 0 { shared += 1 }
                if along > 0.42, along < 0.60 { doorZ.append(canvas.z[index]) }
            }
            if canvas.nz[index] > 96, along > 0.60, along < 0.95, abs(canvas.y[index]) < 0.3 { topX.append(canvas.x[index]) }
        }
        canvas.sharedSides = sides > 0 ? Float(shared) / Float(sides) : 0
        if doorZ.count > 200, canvas.sharedSides < 0.25 {
            let low = at(doorZ, 0.08), high = at(doorZ, 0.92)
            let radius = min(0.23, (high - low) * 0.46)
            if radius > 0.11 {
                canvas.door = (SIMD2(canvas.rear + length * 0.51, (low + high) / 2), radius)
            }
        }
        if topX.count > 200 {
            let low = at(topX, 0.05), high = at(topX, 0.95)
            let radius = min(0.21, (high - low) * 0.42, canvas.halfWidth * 0.34)
            if radius > 0.11 { canvas.top = ((low + high) / 2, radius) }
        }
    }

    // MARK: - Which texels are paint

    static func luminance(_ c: SIMD3<Float>) -> Float { c.x * 0.299 + c.y * 0.587 + c.z * 0.114 }
    static func saturation(_ c: SIMD3<Float>) -> Float { (c.max() - c.min()) / max(c.max(), 1e-3) }

    /// How much lighter or darker than the paint `p` a colour is, if it is
    /// that paint at all. A coloured paint is known by its hue in light and
    /// in shade; a white, grey or black one only near its own tone, or every
    /// grey thing on the car would be bodywork.
    static func shade(of c: SIMD3<Float>, paint p: SIMD3<Float>) -> Float? {
        let s = simd_dot(c, p) / max(simd_dot(p, p), 1e-3)
        let off = simd_length(c - p * s)
        if saturation(p) > 0.22, p.max() > 0.15 {
            // Not in deep shade: what is that dark is a window's seal or a
            // grille as often as paint, and is as dark whatever its colour.
            guard s > 0.3, s < 1.7, off < 0.06 + 0.09 * simd_length(c) else { return nil }
        } else {
            guard s > 0.62, s < 1.45, off < 0.06 else { return nil }
        }
        return s
    }

    /// What share of the bodywork a patch of colour must cover to be paint.
    static let patch: Float = 0.04
    /// How much sticker to paint makes a small picture busy (`Reading.busy`).
    static let busyClutter: Float = 0.1

    /// The colours the bodywork is painted: the commonest, and any other
    /// that covers a patch of it and is a colour, not a shadow. Black is
    /// counted last: a picture's black is the car's underside and the
    /// inside of its arches before it is anybody's paint.
    static func paints(_ rgba: [UInt8], canvas: Canvas) -> [SIMD3<Float>] {
        var found: [SIMD3<Float>] = []
        var open = [Bool](repeating: false, count: canvas.flags.count)
        func texel(_ index: Int) -> SIMD3<Float> {
            let r = Float(rgba[index * 4]), g = Float(rgba[index * 4 + 1]), b = Float(rgba[index * 4 + 2])
            return SIMD3<Float>(r, g, b) / 255
        }
        var lit = 0
        for index in open.indices where canvas.flags[index] & 1 != 0 {
            open[index] = true
            if texel(index).max() > 0.07 { lit += 1 }
        }
        let total = canvas.painted
        guard total > 0 else { return [] }
        // A car that is black all over is painted black.
        let black = Float(lit) < 0.15 * Float(total)
        if !black { for index in open.indices where open[index] && texel(index).max() <= 0.07 { open[index] = false } }
        for round in 0 ..< 4 {
            var bins = [Int](repeating: 0, count: 32_768)
            for index in open.indices where open[index] {
                let r = Int(rgba[index * 4]) >> 3, g = Int(rgba[index * 4 + 1]) >> 3, b = Int(rgba[index * 4 + 2]) >> 3
                bins[r << 10 | g << 5 | b] += 1
            }
            guard let peak = bins.indices.max(by: { bins[$0] < bins[$1] }), bins[peak] > 0 else { break }
            let red = Float(peak >> 10), green = Float((peak >> 5) & 31), blue = Float(peak & 31)
            let centre: SIMD3<Float> = (SIMD3<Float>(red, green, blue) + 0.5) / 32
            var sum = SIMD3<Float>(repeating: 0), n: Float = 0
            for index in open.indices where open[index] {
                let c = texel(index)
                if simd_reduce_max(simd_abs(c - centre)) < 0.07 { sum += c; n += 1 }
            }
            guard n > 0 else { break }
            let paint = sum / n
            var covered = 0
            for index in open.indices where open[index] {
                if shade(of: texel(index), paint: paint) != nil { covered += 1; open[index] = false }
            }
            if round == 0 { found.append(paint); continue }
            // A second colour of paint is a colour or a white; a dark grey
            // that covers that much of the car is its vents and its shadows.
            guard Float(covered) >= patch * Float(black ? total : lit) else { break }
            // Nor is a grey: the 406's windows are painted on its picture
            // in grey, a twentieth of it, and were repainted with its doors.
            if saturation(paint) > 0.25 || luminance(paint) > 0.85 { found.append(paint) }
        }
        return found
    }

    /// What a texel is that is not paint: 1 dark, 2 grey, 3 white or coloured.
    static func kind(_ c: SIMD3<Float>) -> UInt8 {
        let light = luminance(c)
        return light < 0.22 ? 1 : (!coloured(c) && light < 0.8 ? 2 : 3)
    }

    /// Whether a colour is a colour and not a grey. A dark grey with a
    /// little blue in it is a grey: the texels between a black line and a
    /// pale blue door are that, and one of them, taken for a blue sticker,
    /// took the line off round it.
    static func coloured(_ c: SIMD3<Float>) -> Bool { saturation(c) >= 0.15 && c.max() - c.min() > 0.12 }

    /// Finds what was stuck on the old paint: lettering, numbers, badges
    /// and patterns, which become paint, to be painted over. A thing is a
    /// sticker if it is coloured, or white, and is not paint; and what is
    /// dark and inside one, a black figure on a white disc or the line
    /// round a white one, goes with it. Grey things and dark ones are the
    /// car's own, its grilles and vents and the lines between its panels,
    /// and so is anything on its nose or its tail, where lamps are painted.
    static func stickers(shade: [Float], source: [UInt8], canvas: Canvas) -> [Bool] {
        let width = canvas.width, height = canvas.height
        // 1 dark, 2 white or grey, 3 coloured. White and grey are gathered
        // together: a window painted on the picture runs from grey to
        // nearly white across its width, and its light edge, taken alone,
        // was a white sticker and was painted over with the line round it.
        var kinds = [UInt8](repeating: 0, count: width * height)
        var lights = [Float](repeating: 0, count: width * height)
        for index in kinds.indices where canvas.paintable(index) && shade[index] < 0 {
            let r = Float(source[index * 4]), g = Float(source[index * 4 + 1]), b = Float(source[index * 4 + 2])
            let c = SIMD3<Float>(r, g, b) / 255
            lights[index] = luminance(c)
            kinds[index] = lights[index] < 0.22 ? 1 : (coloured(c) ? 3 : 2)
        }
        var label = [Int32](repeating: 0, count: width * height)
        var stack: [Int] = []
        /// Gathers the texels of one kind joined to `start`, marking them `mark`.
        func gather(from start: Int, of wanted: UInt8, mark: Int32) -> [Int] {
            var members = [start]
            label[start] = mark
            stack.append(start)
            while let index = stack.popLast() {
                let i = index % width, j = index / width
                for dj in -1 ... 1 {
                    for di in -1 ... 1 where di != 0 || dj != 0 {
                        let ni = i + di, nj = j + dj
                        guard ni >= 0, ni < width, nj >= 0, nj < height else { continue }
                        let next = nj * width + ni
                        guard kinds[next] == wanted, label[next] == 0 else { continue }
                        label[next] = mark
                        members.append(next)
                        stack.append(next)
                    }
                }
            }
            return members
        }
        var sticker = [Bool](repeating: false, count: width * height)
        var mark: Int32 = 0
        for start in kinds.indices where kinds[start] >= 2 && label[start] == 0 {
            mark += 1
            let members = gather(from: start, of: kinds[start], mark: mark)
            // A texel or two is the picture's grain, not a thing stuck on it.
            guard members.count >= 4 else { continue }
            let ends = members.reduce(Float(0)) { $0 + abs(Float(canvas.nx[$1])) } / Float(members.count) / 127
            guard ends < 0.6 else { continue }
            // Of white and grey, only what is white is a sticker.
            if kinds[start] == 2, members.reduce(Float(0), { $0 + lights[$1] }) / Float(members.count) < 0.8 { continue }
            for index in members { sticker[index] = true }
        }
        // What is dark, small, and inside a sticker or round one.
        let limit = max(Int(Float(canvas.painted) * patch), 16)
        var inside: [Int] = []
        for start in kinds.indices where kinds[start] == 1 && label[start] == 0 {
            mark += 1
            let members = gather(from: start, of: 1, mark: mark)
            guard members.count < limit else { continue }
            var beside = 0, stuck = 0
            for index in members {
                let i = index % width, j = index / width
                for (di, dj) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    let ni = i + di, nj = j + dj
                    guard ni >= 0, ni < width, nj >= 0, nj < height else { continue }
                    let next = nj * width + ni
                    guard label[next] != mark else { continue }
                    beside += 1
                    if sticker[next] { stuck += 1 }
                }
            }
            if beside > 0, Float(stuck) > 0.3 * Float(beside) { inside += members }
        }
        for index in inside { sticker[index] = true }
        return sticker
    }

    /// For each texel nothing is drawn with, the nearest that bodywork is;
    /// below nought where there is none, or the texel is somebody's.
    static func nearest(_ canvas: Canvas) -> [Int32] {
        let width = canvas.width, height = canvas.height
        var source = [Int32](repeating: -1, count: width * height)
        for index in source.indices where canvas.paintable(index) { source[index] = Int32(index) }
        func consider(_ index: Int, _ i: Int, _ j: Int, _ di: Int, _ dj: Int) {
            let ni = i + di, nj = j + dj
            guard ni >= 0, ni < width, nj >= 0, nj < height else { return }
            let candidate = source[nj * width + ni]
            guard candidate >= 0 else { return }
            let ci = Int(candidate) % width, cj = Int(candidate) / width
            let distance = (ci - i) * (ci - i) + (cj - j) * (cj - j)
            if source[index] >= 0 {
                let oi = Int(source[index]) % width, oj = Int(source[index]) / width
                guard distance < (oi - i) * (oi - i) + (oj - j) * (oj - j) else { return }
            }
            source[index] = candidate
        }
        for j in 0 ..< height {
            for i in 0 ..< width {
                let index = j * width + i
                guard canvas.flags[index] == 0 else { continue }
                consider(index, i, j, -1, 0); consider(index, i, j, -1, -1); consider(index, i, j, 0, -1); consider(index, i, j, 1, -1)
            }
        }
        for j in stride(from: height - 1, through: 0, by: -1) {
            for i in stride(from: width - 1, through: 0, by: -1) {
                let index = j * width + i
                guard canvas.flags[index] == 0 else { continue }
                consider(index, i, j, 1, 0); consider(index, i, j, 1, 1); consider(index, i, j, 0, 1); consider(index, i, j, -1, 1)
            }
        }
        for index in source.indices where canvas.flags[index] != 0 { source[index] = -1 }
        return source
    }

    /// A car's picture read once, for every livery it will be given: how
    /// much of each texel is paint, how light the paint is there, and what
    /// else is there.
    public struct Reading: Sendable {
        public let width: Int, height: Int
        var cover: [Float]
        var shade: [Float]
        /// What is at each texel beside paint, as the picture has it.
        var other: [UInt8]
        public let paints: [SIMD3<Float>]
        /// The picture is small and crowded with stickers: a rally car's,
        /// a photograph 256 texels across. Taking them off leaves patches,
        /// so they stay, and the commonest paint under them is changed for
        /// the driver's colour and nothing laid over it.
        public let busy: Bool
        /// How much of the bodywork's texels is paint.
        public let share: Float
        /// White and coloured texels that are not paint, to each of paint.
        public let clutter: Float
    }

    public static func read(_ image: TextureImage, canvas: Canvas) -> Reading? {
        guard image.width == canvas.width, image.height == canvas.height, canvas.painted > 0 else { return nil }
        let width = canvas.width, height = canvas.height
        let source = image.rgba8
        let colours = paints(source, canvas: canvas)
        guard !colours.isEmpty else { return nil }
        func original(_ index: Int) -> SIMD3<Float> {
            let r = Float(source[index * 4]), g = Float(source[index * 4 + 1]), b = Float(source[index * 4 + 2])
            return SIMD3<Float>(r, g, b) / 255
        }
        // How light each texel of paint is, against its paint; below nought
        // for what is not paint.
        var shade = [Float](repeating: -1, count: width * height)
        var painted = 0, bright = 0
        for index in shade.indices where canvas.paintable(index) {
            let c = original(index)
            for paint in colours {
                if let s = CarLivery.shade(of: c, paint: paint) { shade[index] = s; break }
            }
            guard canvas.flags[index] & 1 != 0 else { continue }
            if shade[index] >= 0 { painted += 1 } else if kind(c) == 3 { bright += 1 }
        }
        guard painted > 0 else { return nil }
        let clutter = Float(bright) / Float(painted)
        let busy = clutter > CarLivery.busyClutter && width <= 256
        if busy {
            // Only one paint is changed, and the rest is its design: its
            // commonest colour, if it has one, before its white. A white
            // car with red chevrons in another driver's colours is that
            // car with other chevrons; with its white painted black it was
            // patches of black.
            let one = colours.first { saturation($0) > 0.25 } ?? colours[0]
            for index in shade.indices where shade[index] >= 0 {
                shade[index] = CarLivery.shade(of: original(index), paint: one) ?? -1
            }
        }
        // Where two colours of paint meet, the texels between are neither:
        // a darker yellow between yellow and black. Left as they are read,
        // each edge of the old design is a line on the new. A texel that is
        // not plainly one paint, with plenty of two about it, is such an
        // edge, and is paint. A line between panels is not: it has one
        // paint about it, and itself.
        if colours.count > 1, !busy {
            var which = [Int8](repeating: -1, count: width * height)
            for index in which.indices where shade[index] >= 0 && abs(shade[index] - 1) <= 0.08 {
                let c = original(index)
                which[index] = Int8(colours.firstIndex { CarLivery.shade(of: c, paint: $0) != nil } ?? -1)
            }
            var edges: [Int] = []
            for j in 0 ..< height {
                for i in 0 ..< width {
                    let index = j * width + i
                    guard canvas.paintable(index), which[index] < 0 else { continue }
                    if shade[index] < 0, kind(original(index)) == 3 { continue }
                    var counts = [Int](repeating: 0, count: colours.count), all = 0
                    for dj in -4 ... 4 {
                        for di in -4 ... 4 {
                            let ni = i + di, nj = j + dj
                            guard ni >= 0, ni < width, nj >= 0, nj < height else { continue }
                            let k = which[nj * width + ni]
                            if k >= 0 { counts[Int(k)] += 1; all += 1 }
                        }
                    }
                    guard all >= 30 else { continue }
                    if counts.filter({ Float($0) >= 0.3 * Float(all) }).count >= 2 { edges.append(index) }
                }
            }
            for index in edges { shade[index] = 1 }
        }
        if !busy {
            let sticker = stickers(shade: shade, source: source, canvas: canvas)
            for index in sticker.indices where sticker[index] { shade[index] = 1 }
            // Round a sticker the old paint was drawn lighter or darker
            // where it met it, and a white figure had a dark line round
            // it; left, those are the sticker's ghost.
            for index in sticker.indices where sticker[index] {
                let i = index % width, j = index / width
                for dj in -3 ... 3 {
                    for di in -3 ... 3 {
                        let ni = i + di, nj = j + dj
                        guard ni >= 0, ni < width, nj >= 0, nj < height else { continue }
                        let next = nj * width + ni
                        guard canvas.paintable(next), !sticker[next] else { continue }
                        if shade[next] >= 0 {
                            if max(abs(di), abs(dj)) <= 2 { shade[next] = 1 }
                        } else if kind(original(next)) == 1 {
                            shade[next] = 1
                        }
                    }
                }
            }
        }
        var cover = [Float](repeating: 0, count: width * height)
        var light = shade
        var other = source
        for j in 0 ..< height {
            for i in 0 ..< width {
                let index = j * width + i
                guard canvas.paintable(index) else { continue }
                if shade[index] >= 0 { cover[index] = 1; continue }
                // An edge between paint and what is drawn on it is part one
                // and part the other: the paint's part will be repainted.
                var paint = SIMD3<Float>(repeating: 0), mean: Float = 0, n: Float = 0
                let c = original(index)
                var beyond = c, far: Float = 0
                for dj in -2 ... 2 {
                    for di in -2 ... 2 {
                        let ni = i + di, nj = j + dj
                        guard ni >= 0, ni < width, nj >= 0, nj < height else { continue }
                        let from = nj * width + ni
                        if shade[from] >= 0 { paint += original(from); mean += shade[from]; n += 1 }
                    }
                }
                guard n > 0 else { light[index] = 1; continue }
                paint /= n; mean /= n
                light[index] = mean
                for dj in -2 ... 2 {
                    for di in -2 ... 2 {
                        let ni = i + di, nj = j + dj
                        guard ni >= 0, ni < width, nj >= 0, nj < height else { continue }
                        let from = nj * width + ni
                        guard shade[from] < 0, canvas.paintable(from) else { continue }
                        let k = original(from), d = simd_distance(k, paint)
                        if d > far { far = d; beyond = k }
                    }
                }
                guard far > 0.05 else { continue }
                let line = beyond - paint
                let part = min(max(simd_dot(c - paint, line) / simd_dot(line, line), 0), 1)
                guard simd_distance(c, paint + line * part) < 0.10, part < 0.97 else { continue }
                cover[index] = 1 - part
                other[index * 4] = UInt8((beyond.x * 255).rounded())
                other[index * 4 + 1] = UInt8((beyond.y * 255).rounded())
                other[index * 4 + 2] = UInt8((beyond.z * 255).rounded())
            }
        }
        // Paint beside something else is read, between texels, with it:
        // what is beside it stands for what would show through.
        let edged = other
        for j in 0 ..< height {
            for i in 0 ..< width {
                let index = j * width + i
                guard cover[index] == 1 else { continue }
                var sum = SIMD3<Float>(repeating: 0), n: Float = 0
                for dj in -1 ... 1 {
                    for di in -1 ... 1 {
                        let ni = i + di, nj = j + dj
                        guard ni >= 0, ni < width, nj >= 0, nj < height else { continue }
                        let from = nj * width + ni
                        guard cover[from] < 1, canvas.flags[from] != 0 else { continue }
                        sum += SIMD3(Float(edged[from * 4]), Float(edged[from * 4 + 1]), Float(edged[from * 4 + 2]))
                        n += 1
                    }
                }
                guard n > 0 else { continue }
                sum /= n
                other[index * 4] = UInt8(sum.x.rounded()); other[index * 4 + 1] = UInt8(sum.y.rounded()); other[index * 4 + 2] = UInt8(sum.z.rounded())
            }
        }
        // Past an island's edge the picture is read as well, between its
        // texels and in its smaller copies. What is paint there is paint,
        // and will take the edge's new colour; what is not, a black line
        // drawn round a window just outside the island that shows it, stays.
        for index in cover.indices where canvas.flags[index] == 0 {
            let c = original(index)
            guard let s = colours.lazy.compactMap({ CarLivery.shade(of: c, paint: $0) }).first else { continue }
            cover[index] = 1
            light[index] = s
        }
        return Reading(width: width, height: height, cover: cover, shade: light, other: other, paints: colours,
                       busy: busy, share: Float(painted) / Float(max(canvas.painted, 1)), clutter: clutter)
    }

    // MARK: - Figures

    /// The strokes of a figure, in a box 0.6 wide and 1 high.
    static let strokes: [[[SIMD2<Float>]]] = {
        func arc(_ cx: Float, _ cy: Float, _ rx: Float, _ ry: Float, _ from: Float, _ to: Float, _ n: Int = 14) -> [SIMD2<Float>] {
            (0 ... n).map { k in
                let a = (from + (to - from) * Float(k) / Float(n)) * .pi / 180
                return SIMD2(cx + rx * cos(a), cy + ry * sin(a))
            }
        }
        return [
            [arc(0.30, 0.50, 0.21, 0.42, 0, 360, 24)],
            [[SIMD2(0.13, 0.70), SIMD2(0.34, 0.92), SIMD2(0.34, 0.08)]],
            [arc(0.30, 0.69, 0.21, 0.23, 165, -35) + [SIMD2(0.09, 0.08), SIMD2(0.53, 0.08)]],
            [arc(0.28, 0.71, 0.20, 0.21, 150, -90), arc(0.28, 0.29, 0.23, 0.21, 90, -150)],
            [[SIMD2(0.43, 0.08), SIMD2(0.43, 0.92), SIMD2(0.07, 0.34), SIMD2(0.56, 0.34)]],
            [[SIMD2(0.50, 0.92), SIMD2(0.14, 0.92), SIMD2(0.10, 0.50)] + arc(0.28, 0.33, 0.24, 0.25, 125, -150)],
            [arc(0.30, 0.31, 0.21, 0.23, 0, 360, 20), [SIMD2(0.47, 0.90), SIMD2(0.30, 0.80), SIMD2(0.16, 0.60), SIMD2(0.09, 0.33)]],
            [[SIMD2(0.07, 0.92), SIMD2(0.53, 0.92), SIMD2(0.24, 0.08)]],
            [arc(0.30, 0.71, 0.18, 0.19, 0, 360, 20), arc(0.30, 0.30, 0.22, 0.22, 0, 360, 20)],
            [arc(0.30, 0.69, 0.21, 0.23, 0, 360, 20), [SIMD2(0.13, 0.10), SIMD2(0.30, 0.20), SIMD2(0.44, 0.40), SIMD2(0.51, 0.67)]],
        ]
    }()

    /// How far a point is from the strokes of a number, the figures one
    /// high and side by side about the origin, leaning as racing numbers do.
    static func distance(toNumber number: Int, at point: SIMD2<Float>) -> Float {
        let digits = number >= 10 ? [number / 10 % 10, number % 10] : [number % 10]
        let pitch: Float = 0.66
        let width = Float(digits.count - 1) * pitch + 0.6
        // The lean, taken out of the point.
        let p = SIMD2(point.x - point.y * 0.16, point.y)
        var best = Float.infinity
        for (k, digit) in digits.enumerated() {
            let local = SIMD2(p.x + width / 2 - Float(k) * pitch, p.y + 0.5)
            guard local.x > -0.3, local.x < 0.9 else { continue }
            for line in strokes[digit] {
                for s in 0 ..< line.count - 1 {
                    let a = line[s], b = line[s + 1]
                    let ab = b - a
                    let t = min(max(simd_dot(local - a, ab) / max(simd_dot(ab, ab), 1e-8), 0), 1)
                    best = min(best, simd_distance(local, a + ab * t))
                }
            }
        }
        return best
    }

    // MARK: - The design, on the car

    /// The colour of a design at a place on a car.
    static func colour(_ design: Design, canvas: Canvas, at p: SIMD3<Float>, facing n: SIMD3<Float>) -> SIMD3<Float> {
        let length = max(canvas.nose - canvas.rear, 0.5), tall = max(canvas.roof - canvas.floor, 0.3)
        let hw = canvas.halfWidth
        let soft = max(canvas.texel * 0.7, 0.002)
        // How much of a texel is inside an edge `d` metres away.
        func cover(_ d: Float) -> Float { min(max(d / soft * 0.5 + 0.5, 0), 1) }
        func band(_ value: Float, _ low: Float, _ high: Float) -> Float { min(cover(value - low), cover(high - value)) }
        let x = p.x - canvas.rear, z = p.z - canvas.floor, side = abs(p.y)
        var accent: Float = 0, trim: Float = 0
        switch design.pattern {
        case .stripes:
            accent = band(side, 0.12 * hw, 0.40 * hw)
            trim = band(side, 0.46 * hw, 0.46 * hw + 0.035)
        case .sill:
            accent = cover(0.30 * tall - z)
            trim = band(z, 0.30 * tall + 0.03, 0.30 * tall + 0.065)
        case .sweep:
            let s = ((x - 0.44 * length) - 0.9 * (z - 0.4 * tall)) / 1.345
            accent = cover(-s)
            trim = band(s, 0.05, 0.09)
        case .nose:
            let s = x - 0.76 * length + 0.38 * side
            accent = cover(s)
            trim = band(s, -0.09, -0.05)
        case .hoop:
            accent = band(x, 0.30 * length, 0.42 * length)
            trim = max(band(x, 0.30 * length - 0.06, 0.30 * length - 0.025), band(x, 0.42 * length + 0.025, 0.42 * length + 0.06))
        case .belt:
            let flank = min(max((abs(n.y) - 0.45) * 6, 0), 1)
            accent = max(band(z, 0.36 * tall, 0.56 * tall) * flank, band(side, -1, 0.17 * hw) * (1 - flank))
            trim = max(band(z, 0.56 * tall + 0.02, 0.56 * tall + 0.05), band(z, 0.36 * tall - 0.05, 0.36 * tall - 0.02)) * flank
        }
        var c = design.base
        c += (design.accent - c) * accent
        c += (design.trim - c) * trim
        guard design.number > 0 else { return c }
        // A number in a white disc, on each door and on the bonnet.
        var plate: (offset: SIMD2<Float>, radius: Float)?
        if let door = canvas.door, abs(n.y) > 0.5 {
            // Read from outside: on the car's left, which is its positive
            // y, the nose is to the reader's left.
            let along = p.x - door.centre.x
            plate = (SIMD2(p.y > 0 ? -along : along, p.z - door.centre.y), door.radius)
        } else if let top = canvas.top, n.z > 0.45, side < top.radius * 1.2 {
            // Read from in front of the car, as a bonnet's number is.
            plate = (SIMD2(p.y, top.centre - p.x), top.radius)
        }
        guard let plate else { return c }
        let r = simd_length(plate.offset)
        guard r < plate.radius + soft * 2 else { return c }
        let disc = cover(plate.radius - r)
        let white = SIMD3<Float>(0.93, 0.93, 0.91), black = SIMD3<Float>(0.045, 0.045, 0.05)
        c += (black - c) * disc
        c += (white - c) * cover(plate.radius - 0.016 - r)
        let high = plate.radius * 1.12
        let figures = distance(toNumber: design.number, at: plate.offset / high) * high
        c += (black - c) * cover(0.085 * high - figures) * disc
        return c
    }

    // MARK: - The picture

    /// How many times larger than its picture a livery is made: to 1024
    /// texels at least, so a number is figures and not a smudge on a car
    /// whose own picture is 256 across.
    public static func enlargement(of width: Int) -> Int {
        var k = 1
        while width * k < 1024 { k *= 2 }
        return k
    }

    /// A car made ready to be painted any number of times.
    public struct Prepared: Sendable {
        public let reading: Reading
        /// The picture laid out on the car at the size liveries are made.
        public let canvas: Canvas
        let image: TextureImage

        public init?(scene: RenderScene, atlas: String, image: TextureImage) {
            let own = CarLivery.canvas(scene, atlas: atlas, width: image.width, height: image.height)
            guard let reading = CarLivery.read(image, canvas: own) else { return nil }
            let k = CarLivery.enlargement(of: image.width)
            self.reading = reading
            self.image = image
            canvas = k == 1 ? own : CarLivery.canvas(scene, atlas: atlas, width: image.width * k, height: image.height * k)
        }

        /// The car's picture with the design in place of its paint.
        public func paint(_ design: Design) -> TextureImage? {
            CarLivery.paint(design, on: canvas, reading: reading, image: image)
        }

        /// What was made of the car, in a line: for looking at one.
        public var report: String {
            let colours = reading.paints.map { String(format: "(%.2f %.2f %.2f)", $0.x, $0.y, $0.z) }.joined(separator: " ")
            return "\(image.width)x\(image.height) to \(canvas.width) texel=\(String(format: "%.1f mm", canvas.texel * 1000))"
                + " paints=\(colours) paint=\(String(format: "%.0f%%", 100 * reading.share)) clutter=\(String(format: "%.2f", reading.clutter))\(reading.busy ? " busy" : "")"
                + " length=\(String(format: "%.2f", canvas.nose - canvas.rear)) half=\(String(format: "%.2f", canvas.halfWidth))"
                + " tall=\(String(format: "%.2f", canvas.roof - canvas.floor)) sharedSides=\(String(format: "%.0f%%", canvas.sharedSides * 100))"
                + " door=\(canvas.door.map { String(format: "r%.2f", $0.radius) } ?? "none") top=\(canvas.top.map { String(format: "r%.2f", $0.radius) } ?? "none")"
        }
    }

    static func paint(_ design: Design, on canvas: Canvas, reading: Reading, image: TextureImage) -> TextureImage? {
        let width = canvas.width, height = canvas.height
        let k = width / max(reading.width, 1)
        guard k >= 1, reading.width * k == width, reading.height * k == height, canvas.painted > 0 else { return nil }
        let source = image.rgba8
        let small = reading.width, low = reading.height
        var result = [UInt8](repeating: 255, count: width * height * 4)
        var old = [Bool](repeating: false, count: width * height)
        old.withUnsafeMutableBufferPointer { spare in
        let spare = UncheckedBuffer(spare)
        result.withUnsafeMutableBufferPointer { out in
            let out = UncheckedBuffer(out)
            DispatchQueue.concurrentPerform(iterations: height) { j in
                let fy = (Float(j) + 0.5) / Float(k) - 0.5
                let y0 = Int(fy.rounded(.down)), ty = fy - Float(y0)
                let ja = min(max(y0, 0), low - 1), jb = min(max(y0 + 1, 0), low - 1)
                for i in 0 ..< width {
                    let index = j * width + i
                    let fx = (Float(i) + 0.5) / Float(k) - 0.5
                    let x0 = Int(fx.rounded(.down)), tx = fx - Float(x0)
                    let ia = min(max(x0, 0), small - 1), ib = min(max(x0 + 1, 0), small - 1)
                    let at = (ja * small + ia, ja * small + ib, jb * small + ia, jb * small + ib)
                    let weight = ((1 - tx) * (1 - ty), tx * (1 - ty), (1 - tx) * ty, tx * ty)
                    func between(_ values: [Float]) -> Float {
                        values[at.0] * weight.0 + values[at.1] * weight.1 + values[at.2] * weight.2 + values[at.3] * weight.3
                    }
                    func between(_ bytes: [UInt8], _ channel: Int) -> Float {
                        Float(bytes[at.0 * 4 + channel]) * weight.0 + Float(bytes[at.1 * 4 + channel]) * weight.1
                            + Float(bytes[at.2 * 4 + channel]) * weight.2 + Float(bytes[at.3 * 4 + channel]) * weight.3
                    }
                    out.base[index * 4 + 3] = UInt8(min(max(between(source, 3), 0), 255).rounded())
                    guard canvas.paintable(index) else {
                        for channel in 0 ..< 3 { out.base[index * 4 + channel] = UInt8(min(max(between(source, channel), 0), 255).rounded()) }
                        // Old paint that nothing is drawn with: see below.
                        if canvas.flags[index] == 0, between(reading.cover) > 0.5 { spare.base[index] = true }
                        continue
                    }
                    let cover = between(reading.cover)
                    var colour = SIMD3(between(reading.other, 0), between(reading.other, 1), between(reading.other, 2)) / 255
                    if cover > 0.002 {
                        let place = SIMD3(canvas.x[index], canvas.y[index], canvas.z[index])
                        let facing = SIMD3(Float(canvas.nx[index]), Float(canvas.ny[index]), Float(canvas.nz[index])) / 127
                        let fresh = (reading.busy ? design.base : CarLivery.colour(design, canvas: canvas, at: place, facing: facing))
                            * min(between(reading.shade), 1.25)
                        colour += (fresh - colour) * cover
                    }
                    out.base[index * 4] = UInt8(min(max(colour.x * 255, 0), 255).rounded())
                    out.base[index * 4 + 1] = UInt8(min(max(colour.y * 255, 0), 255).rounded())
                    out.base[index * 4 + 2] = UInt8(min(max(colour.z * 255, 0), 255).rounded())
                }
            }
        }
        }
        // The smaller copies of the picture a car is drawn with from a
        // distance mix in whatever lies past each island's edge: where that
        // was the old paint, it is now the edge's own colour.
        let from = nearest(canvas)
        for index in from.indices where from[index] >= 0 && old[index] {
            let near = Int(from[index])
            result[index * 4] = result[near * 4]; result[index * 4 + 1] = result[near * 4 + 1]; result[index * 4 + 2] = result[near * 4 + 2]
        }
        return try? TextureImage(width: width, height: height, channels: 4, pixels: result)
    }
}

/// A buffer shared between the rows of a picture, each written by one task.
struct UncheckedBuffer<Element>: @unchecked Sendable {
    let base: UnsafeMutablePointer<Element>
    init(_ buffer: UnsafeMutableBufferPointer<Element>) { base = buffer.baseAddress! }
}
