// SPDX-License-Identifier: GPL-2.0-only
import Foundation
import simd

/// What is in a pit garage: the crew's overalls and helmets, the things
/// they work with, and the floor it all stands on.
///
/// The crew and the kit are sheets, not tiles: each figure and each thing
/// shows its own part (`PitFurnishing.crew`, `PitFurnishing.kitCell`, which
/// these layouts are the other half of).
extension MaterialRecipes {
    /// One texel of a sheet as it is painted: its colour, how proud it
    /// stands (0.5 is the surface) and how rough it is.
    struct Paint {
        var colour: SIMD3<Float>
        var height: Float = 0.5
        var roughness: Float = 0.8
        /// Lays a colour over this one, `amount` of it.
        mutating func lay(_ other: SIMD3<Float>, _ amount: Float, roughness r: Float? = nil, height h: Float? = nil) {
            let a = min(max(amount, 0), 1)
            colour += (other - colour) * a
            if let r { roughness += (r - roughness) * a }
            if let h { height += (h - height) * a }
        }
    }

    /// How much of a point is inside a band from `low` to `high`, with
    /// edges `soft` wide.
    static func band(_ value: Float, _ low: Float, _ high: Float, soft: Float = 0.004) -> Float {
        smoothstep(low - soft, low + soft, value) * (1 - smoothstep(high - soft, high + soft, value))
    }

    /// How much of a point is inside a rectangle.
    static func panel(_ s: Float, _ t: Float, _ s0: Float, _ s1: Float, _ t0: Float, _ t1: Float, soft: Float = 0.004) -> Float {
        band(s, s0, s1, soft: soft) * band(t, t0, t1, soft: soft)
    }

    /// How much of a point is inside a disc.
    static func disc(_ s: Float, _ t: Float, _ cs: Float, _ ct: Float, _ radius: Float, soft: Float = 0.006) -> Float {
        let d = ((s - cs) * (s - cs) + (t - ct) * (t - ct)).squareRoot()
        return 1 - smoothstep(radius - soft, radius + soft, d)
    }

    static func sheet(_ name: String, size: Int, paints: [Paint], normalStrength: Float, occlusionStrength: Float) -> GeneratedMaterial {
        let height = ScalarField(size: size) { x, y in paints[y * size + x].height }
        let roughness = ScalarField(size: size) { x, y in paints[y * size + x].roughness }
        return pack(name, size: size, height: height, occlusionRadius: max(size / 256, 2), occlusionStrength: occlusionStrength,
                    normalStrength: normalStrength, roughness: roughness, albedo: paints.map(\.colour), worldSize: 1)
    }

    // MARK: - Crew

    /// A team's colours: its overalls, its trim and its helmets.
    public static let crewColours: [(suit: SIMD3<Float>, trim: SIMD3<Float>, helmet: SIMD3<Float>)] = [
        (SIMD3(0.42, 0.025, 0.030), SIMD3(0.66, 0.66, 0.64), SIMD3(0.64, 0.64, 0.62)),
        (SIMD3(0.030, 0.085, 0.34), SIMD3(0.70, 0.52, 0.03), SIMD3(0.035, 0.10, 0.40)),
        (SIMD3(0.030, 0.031, 0.036), SIMD3(0.72, 0.24, 0.02), SIMD3(0.70, 0.22, 0.02)),
        (SIMD3(0.56, 0.56, 0.54), SIMD3(0.025, 0.30, 0.10), SIMD3(0.03, 0.34, 0.12)),
    ]

    /// Where the crew's sheet is divided: the helmet above this, the suit
    /// down to the next, and the sleeve and the leg side by side below.
    public static let crewRows: (helmet: Float, suit: Float) = (0.78, 0.40)
    /// How far up its strip a glove comes, and a boot.
    public static let crewGlove: Float = 0.24, crewBoot: Float = 0.20

    /// The crew: fireproof overalls in a team's colours, a helmet with its
    /// visor down, gloves and boots; four teams side by side.
    ///
    /// Everybody in a pit lane wears a helmet when the cars are running,
    /// which is as well: a face is the one thing a generated sheet cannot
    /// draw, and a visor needs none.
    static func pitCrew(size: Int, seed: UInt32) -> GeneratedMaterial {
        let weave = fractalField(size: size, cells: 240, octaves: 2, seed: seed &+ 3)
        let wear = fractalField(size: size, cells: 9, octaves: 3, seed: seed &+ 5)
        let teams = crewColours.count
        let black = SIMD3<Float>(0.018, 0.018, 0.020)
        /// Creases across a limb or a body: long across, short up.
        func crease(_ u: Float, _ v: Float, _ count: Float) -> Float {
            Noise.fractal(u * 24, v * count, period: 4096, octaves: 2, seed: seed &+ 7)
        }
        var paints = [Paint](repeating: Paint(colour: black), count: size * size)
        for y in 0 ..< size {
            for x in 0 ..< size {
                let u = (Float(x) + 0.5) / Float(size), v = 1 - (Float(y) + 0.5) / Float(size)
                let team = min(Int(u * Float(teams)), teams - 1)
                let c = crewColours[team]
                let cu = u * Float(teams) - Float(team)
                // Cloth: its weave, and the dirt of a working day.
                var p = Paint(colour: c.suit * (0.90 + weave[x, y] * 0.20), height: 0.5 + (weave[x, y] - 0.5) * 0.06, roughness: 0.86)
                let grime = smoothstep(0.55, 0.9, wear[x, y]) * 0.35
                if v >= crewRows.helmet {
                    // The helmet: s round it with the face at the middle, t
                    // from its foot to its crown.
                    let s = cu, t = (v - crewRows.helmet) / (1 - crewRows.helmet)
                    p = Paint(colour: c.helmet * (0.96 + wear[x, y] * 0.08), height: 0.5, roughness: 0.30)
                    // A stripe over the crown from front to back.
                    let centre = min(abs(s - 0.5), min(s, 1 - s))
                    let onBack = min(s, 1 - s) < abs(s - 0.5)
                    let stripe = (1 - smoothstep(0.035, 0.045, centre)) * (onBack ? 1 : smoothstep(0.72, 0.75, t))
                    p.lay(c.trim, stripe)
                    // The visor: dark, smooth, and set in a little.
                    let across = abs(s - 0.5) / 0.20, up = (t - 0.585) / 0.115
                    let visor = 1 - smoothstep(0.90, 1.0, pow(pow(across, 4) + pow(abs(up), 4), 0.25))
                    let rim = (1 - smoothstep(1.0, 1.12, pow(pow(across, 4) + pow(abs(up), 4), 0.25))) * (1 - visor)
                    p.lay(SIMD3(0.012, 0.014, 0.020), visor, roughness: 0.14, height: 0.42)
                    p.lay(black, rim, roughness: 0.5, height: 0.52)
                    // Vents in the chin, and the roll round the neck.
                    let vents = panel(s, t, 0.44, 0.56, 0.30, 0.37) * (sin(s * 260) > 0 ? 1 : 0)
                    p.lay(black, vents, roughness: 0.7, height: 0.40)
                    p.lay(black, 1 - smoothstep(0.10, 0.13, t), roughness: 0.85, height: 0.46)
                } else if v >= crewRows.suit {
                    // The suit: s round the body with the zip at the
                    // middle, t from the fork to the collar.
                    let s = cu, t = (v - crewRows.suit) / (crewRows.helmet - crewRows.suit)
                    let back = min(s, 1 - s)
                    let fold = crease(s, t, 34)
                    p.height += (fold - 0.5) * 0.22 * band(t, 0.20, 0.62, soft: 0.08)
                    p.colour *= 0.86 + fold * 0.28 * band(t, 0.15, 0.70, soft: 0.08) + (1 - band(t, 0.15, 0.70, soft: 0.08)) * 0.14
                    // A band of the trim round the chest, and panels of it
                    // down the sides under the arms.
                    p.lay(c.trim, band(t, 0.585, 0.725))
                    p.lay(c.trim, band(abs(s - 0.5), 0.215, 0.285) * band(t, 0.02, 0.585))
                    // The yoke over the shoulders, and the collar.
                    p.lay(c.trim, smoothstep(0.885, 0.895, t) * (1 - smoothstep(0.955, 0.965, t)) * 0.9)
                    p.lay(c.suit * 0.55, smoothstep(0.955, 0.965, t), height: 0.56)
                    // A belt of the cloth, gathered.
                    let belt = band(t, 0.335, 0.395)
                    p.lay(c.suit * 0.62, belt, height: 0.47)
                    p.height += belt * (sin(s * 150) * 0.03)
                    // The zip, and its flap.
                    p.lay(c.suit * 0.5, band(abs(s - 0.5), -1, 0.012) * band(t, 0.16, 0.96), roughness: 0.6, height: 0.44)
                    p.lay(SIMD3(0.40, 0.40, 0.42), band(abs(s - 0.5), -1, 0.004) * band(t, 0.16, 0.96), roughness: 0.4)
                    // A sponsor's patch on the chest: white, with a mark on it.
                    let patch = panel(s, t, 0.565, 0.70, 0.612, 0.700)
                    p.lay(SIMD3(0.66, 0.66, 0.64), patch)
                    p.lay(c.suit, panel(s, t, 0.585, 0.635, 0.628, 0.684) + panel(s, t, 0.648, 0.684, 0.628, 0.650, soft: 0.002)
                        + panel(s, t, 0.648, 0.684, 0.662, 0.684, soft: 0.002))
                    // A name on the other side, as a strip.
                    p.lay(SIMD3(0.66, 0.66, 0.64), panel(s, t, 0.30, 0.435, 0.640, 0.672))
                    // The team's name across the back: a white panel and
                    // its letters as blocks.
                    let plate = (1 - smoothstep(0.170, 0.178, back)) * band(t, 0.74, 0.865)
                    p.lay(SIMD3(0.66, 0.66, 0.64), plate)
                    let letter = (s < 0.5 ? s : s - 1) / 0.035
                    let cell = letter - floor(letter)
                    let inked = Noise.random(Int(floor(letter)) + 40, team, seed &+ 13) > 0.18
                    p.lay(team == 3 ? c.trim : c.suit,
                          plate * band(t, 0.765, 0.840) * band(cell, 0.14, 0.86, soft: 0.05) * (inked && abs(letter) < 4.5 ? 1 : 0))
                    p.lay(SIMD3(0.10, 0.09, 0.08), grime * 0.6)
                } else {
                    // Sleeve and leg, side by side: s round the limb, t up it.
                    let isLeg = cu >= 0.5
                    let s = (cu - (isLeg ? 0.5 : 0)) * 2, t = v / crewRows.suit
                    let foot = isLeg ? crewBoot : crewGlove
                    let fold = crease(s * 0.5, t, 46)
                    // Creases gather at the elbow and behind the knee, and
                    // over the boot.
                    let joint = isLeg ? max(band(t, 0.52, 0.70, soft: 0.06), band(t, foot, foot + 0.10, soft: 0.04)) : band(t, 0.52, 0.72, soft: 0.06)
                    p.height += (fold - 0.5) * (0.10 + 0.22 * joint)
                    p.colour *= 0.88 + fold * 0.24
                    // The trim down the outside, either side of the strip.
                    let outside = min(abs(s - 0.25), abs(s - 0.75))
                    p.lay(c.trim, (1 - smoothstep(0.045, 0.055, outside)) * smoothstep(foot + 0.03, foot + 0.04, t))
                    if isLeg {
                        // A pad on the knee.
                        p.lay(c.suit * 0.45, panel(s, t, 0.36, 0.64, 0.50, 0.68, soft: 0.012), roughness: 0.75, height: 0.58)
                    }
                    // The cuff, gathered, and below it the glove or the boot.
                    let cuff = band(t, foot, foot + 0.035)
                    p.lay(c.suit * 0.6, cuff, height: 0.56)
                    let below = 1 - smoothstep(foot - 0.006, foot, t)
                    p.lay(black * (0.9 + weave[x, y] * 0.5), below, roughness: isLeg ? 0.55 : 0.80, height: 0.5)
                    if isLeg {
                        // A boot's sole, paler, and its laces up the front.
                        p.lay(SIMD3(0.10, 0.10, 0.10), 1 - smoothstep(0.022, 0.030, t), roughness: 0.9, height: 0.44)
                        let lace = band(abs(s - 0.5), -1, 0.07) * band(t, 0.07, foot - 0.02) * (sin(t * 330) > 0.3 ? 1 : 0)
                        p.lay(SIMD3(0.16, 0.16, 0.15), lace * below, height: 0.56)
                    } else {
                        // A glove's knuckles, padded in the trim.
                        p.lay(c.trim * 0.8, panel(s, t, 0.38, 0.62, 0.10, 0.18, soft: 0.01) * below, height: 0.58)
                    }
                    p.lay(SIMD3(0.10, 0.09, 0.08), grime * (isLeg ? 0.8 : 0.5) * (1 - below))
                }
                p.colour *= 1 - grime * 0.12
                paints[y * size + x] = p
            }
        }
        return sheet("pit-crew", size: size, paints: paints, normalStrength: Float(size) / 110, occlusionStrength: 0.9)
    }

    // MARK: - Kit

    /// The kit's sheet, four cells by four, from the top left.
    public static let kitCells = ["drawers", "panel", "mat", "worktop",
                                  "bottle", "drum", "drum-top", "extinguisher",
                                  "tyre", "tyre-top", "blanket", "jack",
                                  "case", "screen", "steel", "lamp"]

    /// What a pit garage has in it, a thing to a cell: the drawers of a
    /// roller cabinet, its side and the mat on its top; a bench's top; a
    /// gas bottle, a fuel drum and its lid, an extinguisher; a slick tyre
    /// edge on and from above on its wheel, a tyre blanket; the paint of a
    /// jack; a flight case, a timing screen, plain steel, and the face of
    /// a ceiling light.
    static func pitKit(size: Int, seed: UInt32) -> GeneratedMaterial {
        let grain = fractalField(size: size, cells: 200, octaves: 2, seed: seed &+ 3)
        let wear = fractalField(size: size, cells: 14, octaves: 3, seed: seed &+ 5)
        let chips = fractalField(size: size, cells: 90, octaves: 2, seed: seed &+ 7)
        let lacquer = SIMD3<Float>(0.40, 0.022, 0.020), aluminium = SIMD3<Float>(0.52, 0.53, 0.55)
        let dark = SIMD3<Float>(0.020, 0.020, 0.022), white = SIMD3<Float>(0.66, 0.66, 0.64)
        let rubber = SIMD3<Float>(0.024, 0.024, 0.026)
        var paints = [Paint](repeating: Paint(colour: dark), count: size * size)
        for y in 0 ..< size {
            for x in 0 ..< size {
                let u = (Float(x) + 0.5) / Float(size), v = 1 - (Float(y) + 0.5) / Float(size)
                let column = min(Int(u * 4), 3), row = min(Int((1 - v) * 4), 3)
                let s = u * 4 - Float(column), t = 1 - ((1 - v) * 4 - Float(row))
                let g = grain[x, y], w = wear[x, y]
                let scuff = smoothstep(0.62, 0.92, w)
                var p = Paint(colour: dark)
                switch kitCells[row * 4 + column] {
                case "drawers":
                    // Seven drawers, shallow at the top and deep at the foot,
                    // each a little proud, with a pull along its top edge.
                    p = Paint(colour: lacquer * (0.94 + g * 0.12), height: 0.5, roughness: 0.34)
                    let edges: [Float] = [0.03, 0.22, 0.39, 0.54, 0.66, 0.77, 0.87, 0.97]
                    for k in 0 ..< edges.count - 1 {
                        let face = panel(s, t, 0.035, 0.965, edges[k] + 0.006, edges[k + 1] - 0.006, soft: 0.003)
                        p.height += face * 0.10
                        let pull = panel(s, t, 0.06, 0.94, edges[k + 1] - 0.036, edges[k + 1] - 0.012, soft: 0.003)
                        p.lay(aluminium * (0.9 + g * 0.2), pull, roughness: 0.38, height: 0.66)
                    }
                    // What is between the drawers is in shadow.
                    p.colour *= 0.35 + 0.65 * smoothstep(0.50, 0.56, p.height)
                    // The maker's badge on the top drawer, and the lock.
                    p.lay(white, panel(s, t, 0.40, 0.60, 0.895, 0.925, soft: 0.002))
                    p.lay(dark, panel(s, t, 0.43, 0.57, 0.903, 0.917, soft: 0.002) * (sin(s * 300) > 0 ? 1 : 0))
                    p.lay(aluminium, disc(s, t, 0.90, 0.905, 0.016), roughness: 0.3, height: 0.62)
                    p.lay(SIMD3(0.10, 0.02, 0.02), scuff * 0.5, roughness: 0.6)
                case "panel":
                    // A cabinet's side: a pressed panel, and a bar to push it by.
                    p = Paint(colour: lacquer * (0.94 + g * 0.12), height: 0.5, roughness: 0.34)
                    let pressed = panel(s, t, 0.08, 0.92, 0.07, 0.72, soft: 0.006)
                    p.height -= pressed * 0.07
                    p.colour *= 1 - (panel(s, t, 0.065, 0.935, 0.055, 0.735, soft: 0.006) - pressed) * 0.4
                    p.lay(aluminium, panel(s, t, 0.16, 0.84, 0.80, 0.845), roughness: 0.36, height: 0.72)
                    p.lay(dark, panel(s, t, 0.16, 0.84, 0.775, 0.80) * 0.6)
                    p.lay(SIMD3(0.10, 0.02, 0.02), scuff * 0.6, roughness: 0.62)
                case "mat":
                    // The mat on a cabinet's top: ribbed rubber in a rim of
                    // the lacquer, and the spanners left on it.
                    let inside = panel(s, t, 0.05, 0.95, 0.07, 0.93, soft: 0.004)
                    p = Paint(colour: lacquer, height: 0.56, roughness: 0.36)
                    p.lay(rubber * (0.9 + g * 0.4), inside, roughness: 0.88, height: 0.46 + sin(t * 220) * 0.03)
                    for (k, tool) in [(0.24, 0.70, 0.30, 0.20), (0.50, 0.42, 0.34, -0.35), (0.72, 0.68, 0.22, 0.9)].enumerated() {
                        // A spanner: a bar with a jaw at each end.
                        let dx = s - Float(tool.0), dy = t - Float(tool.1)
                        let c = cos(Float(tool.3)), sn = sin(Float(tool.3))
                        let alongTool = dx * c + dy * sn, acrossTool = -dx * sn + dy * c
                        let half = Float(tool.2) / 2
                        let bar = band(alongTool, -half, half, soft: 0.006) * band(acrossTool, -0.016, 0.016, soft: 0.004)
                        let jaws = max(disc(alongTool, acrossTool, half, 0, 0.034), disc(alongTool, acrossTool, -half, 0, 0.030 + Float(k) * 0.004))
                        p.lay(aluminium * 1.1, max(bar, jaws) * inside, roughness: 0.28, height: 0.70)
                    }
                case "worktop":
                    // A bench's top in beech staves, oiled and marked; its
                    // edge along the foot of the cell.
                    let stave = floor(t * 9), within = t * 9 - stave
                    let tone = Noise.random(Int(stave), 3, seed &+ 17)
                    let streak = Noise.fractal(s * 5, t * 120, period: 4096, octaves: 3, seed: seed &+ 19)
                    p = Paint(colour: SIMD3(0.46, 0.30, 0.15) * (0.80 + tone * 0.30) * (0.88 + streak * 0.24),
                              height: 0.5 - (1 - smoothstep(0.0, 0.05, min(within, 1 - within))) * 0.06 + (streak - 0.5) * 0.03, roughness: 0.52)
                    p.lay(SIMD3(0.06, 0.045, 0.03), smoothstep(0.70, 0.95, w) * 0.7, roughness: 0.35)
                    p.lay(SIMD3(0.30, 0.19, 0.09), 1 - smoothstep(0.055, 0.065, t), roughness: 0.6)
                case "bottle":
                    // A gas bottle: black, a pale shoulder, the cap over
                    // its valve, a label and the rings its trolley has rubbed.
                    p = Paint(colour: SIMD3(0.030, 0.032, 0.036) * (0.9 + g * 0.3), height: 0.5, roughness: 0.42)
                    p.lay(SIMD3(0.44, 0.46, 0.44), smoothstep(0.775, 0.785, t) * (1 - smoothstep(0.905, 0.915, t)))
                    p.lay(dark, smoothstep(0.905, 0.915, t), roughness: 0.6)
                    p.lay(white, panel(s, t, 0.36, 0.64, 0.44, 0.62, soft: 0.003))
                    // The diamond a gas carries: green, for one that does not burn.
                    let diamond = 1 - smoothstep(0.075, 0.085, abs(s - 0.5) + abs(t - 0.555) * 0.75)
                    p.lay(SIMD3(0.03, 0.30, 0.08), diamond)
                    p.lay(dark, panel(s, t, 0.40, 0.60, 0.455, 0.475, soft: 0.002) * (sin(s * 420) > -0.2 ? 1 : 0))
                    let rub = max(band(t, 0.04, 0.07, soft: 0.01), band(t, 0.66, 0.69, soft: 0.01)) * (0.4 + chips[x, y] * 0.6)
                    p.lay(SIMD3(0.20, 0.20, 0.20), rub * 0.8, roughness: 0.6)
                case "drum":
                    // A fuel drum: red, two rolling hoops, a rim top and
                    // bottom, a white label and the flame in its diamond.
                    p = Paint(colour: SIMD3(0.44, 0.035, 0.020) * (0.92 + g * 0.16), height: 0.5, roughness: 0.44)
                    let hoop = max(band(t, 0.315, 0.345, soft: 0.012), band(t, 0.655, 0.685, soft: 0.012))
                    p.height += hoop * 0.22
                    p.colour *= 1 + hoop * 0.12
                    let rim = max(1 - smoothstep(0.025, 0.035, t), smoothstep(0.965, 0.975, t))
                    p.lay(SIMD3(0.20, 0.03, 0.02), rim, roughness: 0.5, height: 0.62)
                    p.lay(white, panel(s, t, 0.30, 0.70, 0.395, 0.60, soft: 0.003))
                    let diamond = 1 - smoothstep(0.085, 0.095, abs(s - 0.40) + abs(t - 0.4975) * 0.8)
                    p.lay(SIMD3(0.60, 0.05, 0.02), diamond)
                    // The flame: a drop, wider at its foot.
                    let fy = (t - 0.47) / 0.06, fx = (s - 0.40) / 0.022
                    let flame = (fy > -0.4 && fy < 1.2) ? 1 - smoothstep(0.8, 1.0, abs(fx) / max(1.1 - fy * 0.85, 0.05)) : 0
                    p.lay(dark, flame * diamond)
                    for line in 0 ..< 4 {
                        let lt = 0.555 - Float(line) * 0.04
                        let long = 0.10 + Noise.random(line, 5, seed &+ 23) * 0.14
                        p.lay(dark, panel(s, t, 0.50, 0.50 + long, lt - 0.010, lt + 0.010, soft: 0.002))
                    }
                    let run = Noise.fractal(s * 30, 0.5, period: 4096, octaves: 2, seed: seed &+ 29)
                    p.lay(SIMD3(0.07, 0.035, 0.02), smoothstep(0.6, 0.9, run) * (1 - t) * 0.5 + scuff * 0.4, roughness: 0.6)
                case "drum-top":
                    // Its lid: the rim, a rib, and the two bungs.
                    let r = ((s - 0.5) * (s - 0.5) + (t - 0.5) * (t - 0.5)).squareRoot() * 2
                    p = Paint(colour: SIMD3(0.44, 0.035, 0.020) * (0.90 + g * 0.16), height: 0.44, roughness: 0.46)
                    p.height += smoothstep(0.88, 0.93, r) * 0.24 + band(r, 0.52, 0.58, soft: 0.02) * 0.08
                    p.lay(SIMD3(0.24, 0.03, 0.02), smoothstep(0.90, 0.94, r), roughness: 0.5)
                    p.lay(aluminium, disc(s, t, 0.5 + 0.30, 0.5, 0.062), roughness: 0.35, height: 0.62)
                    p.lay(dark, disc(s, t, 0.5 + 0.30, 0.5, 0.026), height: 0.5)
                    p.lay(aluminium, disc(s, t, 0.5 - 0.30, 0.5, 0.034), roughness: 0.35, height: 0.6)
                    p.lay(SIMD3(0.07, 0.035, 0.02), smoothstep(0.55, 0.9, w) * 0.5, roughness: 0.4)
                case "extinguisher":
                    // An extinguisher: red, its instructions, a black head.
                    p = Paint(colour: SIMD3(0.50, 0.025, 0.020) * (0.94 + g * 0.12), height: 0.5, roughness: 0.36)
                    p.lay(white, panel(s, t, 0.30, 0.70, 0.30, 0.56, soft: 0.004))
                    p.lay(SIMD3(0.03, 0.08, 0.30), panel(s, t, 0.33, 0.67, 0.47, 0.535, soft: 0.003))
                    p.lay(dark, panel(s, t, 0.34, 0.66, 0.32, 0.45, soft: 0.003) * (sin(t * 500) > 0.2 ? 1 : 0) * 0.8)
                    p.lay(dark, smoothstep(0.735, 0.745, t), roughness: 0.6)
                    p.lay(aluminium, band(t, 0.715, 0.735), roughness: 0.4)
                case "tyre":
                    // A slick edge on: the tread from shoulder to shoulder,
                    // round at each, its moulding line, the rubber it has
                    // picked up, and the chalk the tyre man has put on it.
                    let bow = pow(max(sin(t * .pi), 0), 0.45)
                    p = Paint(colour: rubber * (0.85 + g * 0.5), height: 0.22 + bow * 0.50 + (g - 0.5) * 0.03, roughness: 0.72)
                    p.height -= band(t, 0.495, 0.505, soft: 0.003) * 0.03
                    p.colour *= 0.55 + 0.45 * smoothstep(0.0, 0.22, min(t, 1 - t))
                    let pickup = smoothstep(0.55, 0.85, chips[x, y]) * band(t, 0.2, 0.8, soft: 0.05) * smoothstep(0.35, 0.7, w)
                    p.lay(SIMD3(0.060, 0.058, 0.055), pickup * 0.7, roughness: 0.9, height: p.height + 0.03)
                    // Chalk: two strokes and a cross.
                    let cx = s - 0.30, cy = t - 0.52
                    let chalk = max(band(cy - cx * 1.4, -0.012, 0.012, soft: 0.006) * band(cx, -0.07, 0.07, soft: 0.01),
                                    band(cy + cx * 1.4, -0.012, 0.012, soft: 0.006) * band(cx, -0.07, 0.07, soft: 0.01))
                    let stroke = band(t - (s - 0.62) * 0.3, 0.40, 0.424, soft: 0.006) * band(s, 0.52, 0.72, soft: 0.01)
                    p.lay(SIMD3(0.58, 0.58, 0.54), max(chalk, stroke) * (0.5 + chips[x, y] * 0.5))
                    // The maker's sticker.
                    p.lay(SIMD3(0.62, 0.50, 0.03), panel(s, t, 0.84, 0.94, 0.42, 0.60, soft: 0.003))
                case "tyre-top":
                    // The same tyre from above, on its wheel: the sidewall
                    // with the maker's name round it in yellow, the rim,
                    // five spokes and the nut.
                    let dx = s - 0.5, dy = t - 0.5
                    let r = (dx * dx + dy * dy).squareRoot() * 2, angle = atan2(dy, dx)
                    p = Paint(colour: rubber * (0.9 + g * 0.4), height: 0.5 - smoothstep(0.86, 1.0, r) * 0.25, roughness: 0.70)
                    // Lettering: blocks along two arcs of a ring.
                    let turn = (angle + .pi) / (2 * .pi)
                    let letter = turn * 44, which = Int(floor(letter)), inLetter = letter - floor(letter)
                    let onArc = (which >= 2 && which < 13) || (which >= 24 && which < 35)
                    let inked = Noise.random(which, 9, seed &+ 31) > 0.12
                    p.lay(SIMD3(0.62, 0.50, 0.03), band(r, 0.735, 0.83, soft: 0.006) * band(inLetter, 0.16, 0.84, soft: 0.06) * (onArc && inked ? 1 : 0))
                    p.lay(SIMD3(0.62, 0.50, 0.03), band(r, 0.895, 0.91, soft: 0.004) * 0.7)
                    // The wheel.
                    let wheel = 1 - smoothstep(0.585, 0.60, r)
                    p.lay(SIMD3(0.012, 0.012, 0.014), wheel, roughness: 0.6, height: 0.30)
                    let lip = band(r, 0.54, 0.60, soft: 0.006)
                    p.lay(aluminium * 1.1, lip, roughness: 0.30, height: 0.52)
                    let spokeAngle = (turn * 5).truncatingRemainder(dividingBy: 1)
                    let spoke = (1 - smoothstep(0.10, 0.14, abs(spokeAngle - 0.5) * (0.35 + r))) * (1 - smoothstep(0.54, 0.56, r))
                    p.lay(aluminium * (0.9 + g * 0.2), spoke, roughness: 0.34, height: 0.44)
                    p.lay(aluminium, 1 - smoothstep(0.17, 0.19, r), roughness: 0.34, height: 0.46)
                    p.lay(SIMD3(0.50, 0.05, 0.03), 1 - smoothstep(0.075, 0.085, r), roughness: 0.4, height: 0.50)
                    p.lay(dark, 1 - smoothstep(0.030, 0.036, r), height: 0.40)
                case "blanket":
                    // A tyre blanket: quilted, charcoal, piped in orange,
                    // its strap and its maker's label.
                    let channel = t * 7, inChannel = channel - floor(channel)
                    let puff = pow(max(sin(inChannel * .pi), 0), 0.5)
                    let ruck = Noise.fractal(s * 26, t * 7, period: 4096, octaves: 2, seed: seed &+ 37)
                    let shade: Float = (0.75 + puff * 0.35 + (ruck - 0.5) * 0.25) * (0.9 + g * 0.2)
                    let proud: Float = 0.34 + puff * 0.30 + (ruck - 0.5) * 0.10
                    p = Paint(colour: SIMD3<Float>(0.050, 0.052, 0.060) * shade, height: proud, roughness: 0.84)
                    p.lay(SIMD3(0.70, 0.22, 0.02), max(band(t, 0.060, 0.095), band(t, 0.905, 0.940)))
                    p.lay(SIMD3(0.16, 0.16, 0.17), band(s, 0.46, 0.54, soft: 0.004), roughness: 0.7, height: 0.66)
                    p.lay(aluminium, panel(s, t, 0.455, 0.545, 0.47, 0.53), roughness: 0.4, height: 0.72)
                    p.lay(white, panel(s, t, 0.12, 0.30, 0.44, 0.56, soft: 0.003))
                    p.lay(SIMD3(0.70, 0.22, 0.02), panel(s, t, 0.14, 0.28, 0.47, 0.53, soft: 0.003) * (sin(s * 380) > -0.3 ? 1 : 0))
                case "jack":
                    // A jack's paint: yellow, chipped to the steel, hazard
                    // stripes on the lower half, a black grip at the top.
                    p = Paint(colour: SIMD3(0.64, 0.44, 0.02) * (0.92 + g * 0.16), height: 0.5, roughness: 0.42)
                    let stripes = ((s + t) * 6).truncatingRemainder(dividingBy: 1)
                    p.lay(dark, (1 - smoothstep(0.48, 0.50, t)) * band(stripes, 0.5, 1.0, soft: 0.02) * 0.92)
                    p.lay(SIMD3(0.10, 0.10, 0.11), smoothstep(0.80, 0.86, chips[x, y]) * (0.5 + scuff), roughness: 0.55, height: 0.44)
                    p.lay(rubber, smoothstep(0.865, 0.875, t), roughness: 0.9, height: 0.5 + sin(t * 420) * 0.04)
                case "case":
                    // A flight case: black board in aluminium edging, ball
                    // corners, a catch, and a label.
                    let edge = min(min(s, 1 - s), min(t, 1 - t))
                    p = Paint(colour: SIMD3(0.036, 0.036, 0.040) * (0.8 + chips[x, y] * 0.5), height: 0.46 + (chips[x, y] - 0.5) * 0.03, roughness: 0.66)
                    p.lay(aluminium * (0.9 + g * 0.2), 1 - smoothstep(0.065, 0.075, edge), roughness: 0.36, height: 0.60)
                    let corner = max(max(disc(s, t, 0.07, 0.07, 0.085), disc(s, t, 0.93, 0.07, 0.085)),
                                     max(disc(s, t, 0.07, 0.93, 0.085), disc(s, t, 0.93, 0.93, 0.085)))
                    p.lay(aluminium * 1.1, corner, roughness: 0.30, height: 0.70)
                    p.lay(aluminium, panel(s, t, 0.44, 0.56, 0.80, 0.93), roughness: 0.34, height: 0.66)
                    p.lay(white, panel(s, t, 0.20, 0.56, 0.34, 0.52, soft: 0.003))
                    p.lay(dark, panel(s, t, 0.23, 0.53, 0.38, 0.48, soft: 0.003) * (sin(s * 300) > 0 ? 1 : 0) * (sin(t * 190) > -0.2 ? 1 : 0))
                    p.lay(SIMD3(0.12, 0.12, 0.12), scuff * 0.5)
                case "screen":
                    // A timing screen: a black frame, and the times in
                    // rows, each row a place, a name, and its sectors in
                    // green, purple and yellow.
                    p = Paint(colour: SIMD3(0.012, 0.012, 0.014), height: 0.56, roughness: 0.5)
                    let glass = panel(s, t, 0.045, 0.955, 0.075, 0.925, soft: 0.003)
                    p.lay(SIMD3(0.006, 0.010, 0.022), glass, roughness: 0.22, height: 0.46)
                    let rowAt = (0.90 - t) / 0.052, line = Int(floor(rowAt)), inRow = rowAt - floor(rowAt)
                    if line >= 0, line < 15, inRow > 0.22, inRow < 0.78 {
                        let lit: [(Float, Float, SIMD3<Float>)] = [
                            (0.07, 0.10, SIMD3(0.55, 0.55, 0.50)),
                            (0.13, 0.13 + 0.10 + Noise.random(line, 1, seed &+ 41) * 0.12, SIMD3(0.50, 0.50, 0.48)),
                            (0.42, 0.52, [SIMD3(0.05, 0.45, 0.10), SIMD3(0.40, 0.05, 0.45), SIMD3(0.55, 0.45, 0.03)][Int(Noise.random(line, 2, seed &+ 41) * 2.99)]),
                            (0.56, 0.66, [SIMD3(0.05, 0.45, 0.10), SIMD3(0.40, 0.05, 0.45), SIMD3(0.55, 0.45, 0.03)][Int(Noise.random(line, 3, seed &+ 41) * 2.99)]),
                            (0.70, 0.80, [SIMD3(0.05, 0.45, 0.10), SIMD3(0.40, 0.05, 0.45), SIMD3(0.55, 0.45, 0.03)][Int(Noise.random(line, 4, seed &+ 41) * 2.99)]),
                            (0.84, 0.93, SIMD3(0.55, 0.55, 0.50)),
                        ]
                        for item in lit where s > item.0 && s < item.1 {
                            // Figures, as a comb of strokes.
                            p.lay(item.2, glass * (sin(s * 520) > -0.35 ? 1 : 0.15))
                        }
                    }
                    p.lay(SIMD3(0.25, 0.25, 0.26), disc(s, t, 0.5, 0.04, 0.012))
                case "lamp":
                    // A ceiling light's face: a ribbed diffuser between two
                    // end caps.
                    p = Paint(colour: SIMD3(0.78, 0.78, 0.74), height: 0.5 + sin(t * 190) * 0.05, roughness: 0.5)
                    p.lay(SIMD3(0.40, 0.40, 0.40), max(1 - smoothstep(0.03, 0.04, s), smoothstep(0.96, 0.97, s)), height: 0.6)
                default:
                    // Plain steel, painted grey, brushed by use.
                    let brushed = Noise.fractal(s * 3, t * 90, period: 4096, octaves: 2, seed: seed &+ 43)
                    p = Paint(colour: SIMD3(0.105, 0.108, 0.115) * (0.85 + brushed * 0.3), height: 0.5 + (brushed - 0.5) * 0.03, roughness: 0.48)
                    p.lay(SIMD3(0.05, 0.05, 0.05), scuff * 0.5, roughness: 0.65)
                }
                // Level at a cell's edge, so that no edge is drawn where
                // two cells meet.
                let edge = min(min(s, 1 - s), min(t, 1 - t)) * Float(size / 4)
                p.height = 0.5 + (p.height - 0.5) * smoothstep(0.5, 3.5, edge)
                paints[y * size + x] = p
            }
        }
        return sheet("pit-kit", size: size, paints: paints, normalStrength: Float(size) / 90, occlusionStrength: 1.0)
    }

    // MARK: - Floor

    /// A garage floor: power-floated concrete under grey floor paint, worn
    /// through where the feet and the trolleys go, with the black a tyre
    /// leaves when it is turned on the spot, oil that was wiped and not
    /// lifted, and a saw cut across it. Three metres to the tile.
    static func garageFloor(size: Int, seed: UInt32) -> GeneratedMaterial {
        let grain = fractalField(size: size, cells: 180, octaves: 2, seed: seed &+ 3)
        let wornAt = fractalField(size: size, cells: 5, octaves: 4, seed: seed &+ 5)
        let dust = fractalField(size: size, cells: 22, octaves: 3, seed: seed &+ 7)
        let oil = fractalField(size: size, cells: 7, octaves: 3, seed: seed &+ 9)
        /// 1 on a tyre's mark: arcs of a few circles, each a tread wide.
        func tyreMark(_ x: Int, _ y: Int) -> Float {
            var most: Float = 0
            for k in 0 ..< 5 {
                let cx = Noise.random(k, 1, seed &+ 11), cy = Noise.random(k, 2, seed &+ 11)
                let radius = 0.10 + Noise.random(k, 3, seed &+ 11) * 0.16
                let start = Noise.random(k, 4, seed &+ 11) * 2 * Float.pi, sweep = 0.8 + Noise.random(k, 5, seed &+ 11) * 1.4
                // The nearest image of the centre: the tile repeats.
                var dx = Float(x) / Float(size) - cx, dy = Float(y) / Float(size) - cy
                dx -= dx.rounded(); dy -= dy.rounded()
                let r = (dx * dx + dy * dy).squareRoot()
                var a = atan2(dy, dx) - start
                a -= floor(a / (2 * .pi)) * 2 * .pi
                guard a < sweep else { continue }
                let fade = smoothstep(0, 0.2, a) * (1 - smoothstep(sweep - 0.3, sweep, a))
                most = max(most, band(r, radius - 0.035, radius + 0.035, soft: 0.01) * fade)
            }
            return most
        }
        func cut(_ x: Int, _ y: Int) -> Float {
            let u = (Float(x) + 0.5) / Float(size), v = (Float(y) + 0.5) / Float(size)
            return 1 - smoothstep(0.0015, 0.0035, min(min(u, 1 - u), min(v, 1 - v)))
        }
        func worn(_ x: Int, _ y: Int) -> Float { smoothstep(0.55, 0.80, wornAt[x, y]) * (0.6 + grain[x, y] * 0.4) }
        let marks = ScalarField(size: size) { x, y in tyreMark(x, y) }
        var height = ScalarField(size: size) { x, y in
            0.5 + (grain[x, y] - 0.5) * 0.05 - worn(x, y) * 0.04 - cut(x, y) * 0.35
        }
        height.normalise()
        let roughness = ScalarField(size: size) { x, y in
            0.80 + worn(x, y) * 0.10 + marks[x, y] * 0.06 - smoothstep(0.72, 0.90, oil[x, y]) * 0.16 + dust[x, y] * 0.06
        }
        let albedo = colours(size) { x, y in
            var c = SIMD3<Float>(0.235, 0.232, 0.224) * (0.94 + grain[x, y] * 0.12)
            // Where the paint is gone it is the concrete, paler and warmer.
            c = c + (SIMD3<Float>(0.34, 0.33, 0.30) - c) * worn(x, y) * 0.8
            c = c + (SIMD3<Float>(0.30, 0.29, 0.27) - c) * smoothstep(0.5, 0.9, dust[x, y]) * 0.18
            c = c + (SIMD3<Float>(0.030, 0.028, 0.026) - c) * smoothstep(0.72, 0.90, oil[x, y]) * 0.65
            c = c + (SIMD3<Float>(0.022, 0.022, 0.024) - c) * marks[x, y] * (0.55 + grain[x, y] * 0.3)
            return c * (1 - cut(x, y) * 0.7)
        }
        // A floor under a roof sees a doorway's worth of sky and no more:
        // its occlusion says so, or it is lit and mirrors as open ground
        // is, and a grey floor indoors was the blue of the sky.
        var occlusion = MaterialSynthesis.ambientOcclusion(from: height, radius: 2, strength: 0.8)
        occlusion.map { $0 * 0.45 }
        return pack("garage-floor", size: size, height: height, occlusionRadius: 2, occlusionStrength: 0.8,
                    normalStrength: Float(size) / 260, roughness: roughness, albedo: albedo, worldSize: 3, occlusion: occlusion)
    }
}
