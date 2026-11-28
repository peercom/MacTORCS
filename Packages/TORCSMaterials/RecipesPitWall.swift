// SPDX-License-Identifier: GPL-2.0-only
import Foundation
import simd

/// What stands at a pit wall: the teams' timing stands, and the debris
/// fence along its top.
extension MaterialRecipes {
    // MARK: - Timing stand

    /// Where a timing stand's sheet is divided, from the top: the roof
    /// down to the first, the board round its edge to the next, then the
    /// panels, the screens, the desk and the tread plate; the steelwork and
    /// the roof's underside share what is left. A team to a column, as the
    /// crew's sheet is (`PitFurnishing.stand`, the other half of this).
    public static let standRows: [Float] = [0.80, 0.70, 0.50, 0.30, 0.20, 0.10]

    /// A team's timing stand: the roof in its colour with its name along
    /// it, the board round the roof's edge with its sponsors, pressed
    /// panels round the platform, a row of four screens, a desk with its
    /// keyboards and papers, aluminium tread plate, galvanised steelwork
    /// and the white underside of the roof. Four teams side by side.
    static func pitStand(size: Int, seed: UInt32) -> GeneratedMaterial {
        let grain = fractalField(size: size, cells: 220, octaves: 2, seed: seed &+ 3)
        let wear = fractalField(size: size, cells: 11, octaves: 3, seed: seed &+ 5)
        let chips = fractalField(size: size, cells: 100, octaves: 2, seed: seed &+ 7)
        let teams = crewColours.count
        let dark = SIMD3<Float>(0.020, 0.020, 0.022), white = SIMD3<Float>(0.66, 0.66, 0.64)
        let aluminium = SIMD3<Float>(0.50, 0.51, 0.53)
        let lights: [SIMD3<Float>] = [SIMD3(0.05, 0.45, 0.10), SIMD3(0.40, 0.05, 0.45), SIMD3(0.55, 0.45, 0.03), SIMD3(0.52, 0.52, 0.48)]
        /// Lettering as blocks: `count` letters across `s0 ... s1`, some
        /// of them spaces, the same for the same team and line.
        func letters(_ s: Float, _ s0: Float, _ s1: Float, count: Int, team: Int, line: Int) -> Float {
            guard s > s0, s < s1 else { return 0 }
            let at = (s - s0) / (s1 - s0) * Float(count), which = Int(at), within = at - Float(which)
            guard Noise.random(which + line * 31, team, seed &+ 11) > 0.16 else { return 0 }
            return band(within, 0.14, 0.86, soft: 0.05)
        }
        var paints = [Paint](repeating: Paint(colour: dark), count: size * size)
        for y in 0 ..< size {
            for x in 0 ..< size {
                let u = (Float(x) + 0.5) / Float(size), v = 1 - (Float(y) + 0.5) / Float(size)
                let team = min(Int(u * Float(teams)), teams - 1)
                let c = crewColours[team]
                // A white team's stand is white with its trim; the others' are their colour with white.
                let body = c.suit, mark = team == 3 ? c.trim : (team == 0 ? white : c.trim)
                let s = u * Float(teams) - Float(team)
                let g = grain[x, y], w = wear[x, y]
                let scuff = smoothstep(0.62, 0.92, w)
                var p = Paint(colour: dark)
                var t: Float = 0
                if v >= standRows[0] {
                    // The roof from above: sheet in the team's colour, lapped
                    // across, the name along it, and what the weather leaves.
                    t = (v - standRows[0]) / (1 - standRows[0])
                    p = Paint(colour: body * (0.92 + g * 0.16), height: 0.5, roughness: 0.46)
                    let lap = min(abs(s - 1.0 / 3), abs(s - 2.0 / 3))
                    p.height -= (1 - smoothstep(0.004, 0.010, lap)) * 0.18
                    p.colour *= 1 - (1 - smoothstep(0.004, 0.010, lap)) * 0.35
                    p.lay(mark, band(t, 0.36, 0.64))
                    p.lay(body, band(t, 0.42, 0.58) * letters(s, 0.14, 0.86, count: 9, team: team, line: 1))
                    p.lay(SIMD3(0.12, 0.11, 0.09), smoothstep(0.5, 0.9, w) * 0.45, roughness: 0.75)
                } else if v >= standRows[1] {
                    // The board round the roof's edge: the trim's colour,
                    // three sponsors along it.
                    t = (v - standRows[1]) / (standRows[0] - standRows[1])
                    p = Paint(colour: mark * (0.94 + g * 0.12), height: 0.5, roughness: 0.44)
                    for (k, span) in [(0.05, 0.30), (0.38, 0.62), (0.70, 0.95)].enumerated() {
                        p.lay(body, band(t, 0.26, 0.74, soft: 0.03) * letters(s, Float(span.0), Float(span.1), count: 6 + k, team: team, line: 2 + k))
                    }
                    p.lay(dark, max(1 - smoothstep(0.04, 0.07, t), smoothstep(0.93, 0.96, t)) * 0.8)
                } else if v >= standRows[2] {
                    // Panels: pressed sheet in the team's colour, a joint
                    // between them, a stripe of the trim along the top.
                    t = (v - standRows[2]) / (standRows[1] - standRows[2])
                    p = Paint(colour: body * (0.92 + g * 0.16), height: 0.5, roughness: 0.42)
                    let inPanel = (s * 4).truncatingRemainder(dividingBy: 1)
                    let joint = 1 - smoothstep(0.012, 0.028, min(inPanel, 1 - inPanel))
                    let pressed = band(inPanel, 0.10, 0.90, soft: 0.02) * band(t, 0.12, 0.62, soft: 0.02)
                    p.height += pressed * 0.07 - joint * 0.2
                    p.colour *= 1 - joint * 0.45
                    p.lay(mark, band(t, 0.72, 0.90))
                    p.lay(body, band(t, 0.76, 0.86, soft: 0.01) * letters(s, 0.30, 0.70, count: 7, team: team, line: 7))
                    p.lay(SIMD3(0.07, 0.065, 0.06), (1 - smoothstep(0.0, 0.16, t)) * (0.3 + chips[x, y] * 0.5) + scuff * 0.3, roughness: 0.7)
                } else if v >= standRows[3] {
                    // Four screens in a row: the times, a lap's traces, the
                    // circuit's map, and the weather.
                    t = (v - standRows[3]) / (standRows[2] - standRows[3])
                    p = Paint(colour: SIMD3(0.014, 0.014, 0.016), height: 0.56, roughness: 0.5)
                    let which = min(Int(s * 4), 3), ss = s * 4 - Float(which)
                    let glass = panel(ss, t, 0.05, 0.95, 0.09, 0.93, soft: 0.006)
                    p.lay(SIMD3(0.006, 0.010, 0.022), glass, roughness: 0.22, height: 0.46)
                    switch which {
                    case 0, 3:
                        // Rows of times.
                        let rowAt = (0.88 - t) / 0.075, line = Int(floor(rowAt)), inRow = rowAt - floor(rowAt)
                        if line >= 0, line < 10, inRow > 0.25, inRow < 0.75 {
                            let spans: [(Float, Float, Int)] = [(0.10, 0.16, 3), (0.20, 0.44 + Noise.random(line, which, seed &+ 13) * 0.10, 3),
                                                                (0.58, 0.70, Int(Noise.random(line, 5 + which, seed &+ 13) * 2.99)),
                                                                (0.74, 0.88, Int(Noise.random(line, 9 + which, seed &+ 13) * 2.99))]
                            for span in spans where ss > span.0 && ss < span.1 { p.lay(lights[span.2], glass * (sin(ss * 260) > -0.3 ? 1 : 0.15)) }
                        }
                    case 1:
                        // Traces: speed, throttle and brake against the lap.
                        for k in 0 ..< 3 {
                            let base: Float = 0.74 - Float(k) * 0.24
                            let value = Noise.fractal(ss * 7 + Float(k) * 13, Float(team), period: 4096, octaves: 3, seed: seed &+ 17)
                            p.lay(lights[k], glass * band(t, base + (value - 0.5) * 0.20 - 0.012, base + (value - 0.5) * 0.20 + 0.012, soft: 0.008))
                        }
                        p.lay(lights[3] * 0.5, glass * (band(ss, 0.115, 0.125, soft: 0.004) + band(t, 0.145, 0.155, soft: 0.004)))
                    default:
                        // A circuit: a closed line, and the cars as points on it.
                        let dx = (ss - 0.5) / 0.34, dy = (t - 0.52) / 0.30
                        let angle = atan2(dy, dx), r = (dx * dx + dy * dy).squareRoot()
                        let shape: Float = 0.78 + 0.16 * sin(angle * 3 + 0.6) + 0.08 * sin(angle * 5)
                        p.lay(lights[3], glass * band(r, shape - 0.035, shape + 0.035, soft: 0.02))
                        for k in 0 ..< 5 {
                            let a = Noise.random(k, 21, seed &+ 19) * 2 * Float.pi
                            let rr: Float = 0.78 + 0.16 * sin(a * 3 + 0.6) + 0.08 * sin(a * 5)
                            p.lay(lights[k % 3], glass * disc(dx, dy, cos(a) * rr, sin(a) * rr, 0.09, soft: 0.03))
                        }
                    }
                } else if v >= standRows[4] {
                    // The desk from above: dark laminate, three keyboards,
                    // a board of papers, a radio's handset.
                    t = (v - standRows[4]) / (standRows[3] - standRows[4])
                    p = Paint(colour: SIMD3(0.050, 0.050, 0.054) * (0.9 + g * 0.2), height: 0.5, roughness: 0.5)
                    for k in 0 ..< 3 {
                        let s0 = 0.08 + Float(k) * 0.30
                        let board = panel(s, t, s0, s0 + 0.17, 0.16, 0.52, soft: 0.004)
                        p.lay(SIMD3(0.022, 0.022, 0.024), board, roughness: 0.6, height: 0.58)
                        let keys = (sin(s * 900) > -0.2 ? 1 : 0) * (sin(t * 70) > -0.2 ? 1 : 0)
                        p.lay(SIMD3(0.16, 0.16, 0.17), panel(s, t, s0 + 0.008, s0 + 0.162, 0.20, 0.48, soft: 0.003) * Float(keys), height: 0.62)
                    }
                    p.lay(white, panel(s, t, 0.27, 0.35, 0.56, 0.90, soft: 0.004), roughness: 0.8, height: 0.54)
                    p.lay(dark, panel(s, t, 0.28, 0.34, 0.60, 0.84, soft: 0.003) * (sin(t * 110) > 0.2 ? 0.7 : 0))
                    p.lay(white, panel(s, t, 0.60, 0.67, 0.58, 0.88, soft: 0.004), roughness: 0.8, height: 0.54)
                    p.lay(SIMD3(0.10, 0.10, 0.10), scuff * 0.4)
                } else if v >= standRows[5] {
                    // Tread plate: aluminium with raised bars, five to a
                    // group, the groups turned by turns.
                    t = (v - standRows[5]) / (standRows[4] - standRows[5])
                    let cell = SIMD2(s * 16, t * 6.4), which = (Int(cell.x) + Int(cell.y)) % 2 == 0
                    let cx = cell.x - floor(cell.x) - 0.5, cy = cell.y - floor(cell.y) - 0.5
                    let alongBar = which ? cx : cy, acrossBar = which ? cy : cx
                    let stripe = (acrossBar * 5 + 2.5).truncatingRemainder(dividingBy: 1)
                    let bar = band(stripe, 0.30, 0.70, soft: 0.12) * (1 - smoothstep(0.30, 0.40, abs(alongBar))) * (abs(acrossBar) < 0.5 ? 1 : 0)
                    p = Paint(colour: aluminium * (0.80 + g * 0.2 + bar * 0.25), height: 0.46 + bar * 0.2, roughness: 0.42 - bar * 0.1)
                    p.lay(SIMD3(0.10, 0.10, 0.10), smoothstep(0.45, 0.85, w) * 0.55 * (1 - bar * 0.6), roughness: 0.7)
                } else {
                    t = v / standRows[5]
                    if s < 0.5 {
                        // Steelwork: galvanised, spangled, rubbed bright
                        // where hands go.
                        let spangle = Noise.random(x / 3, y / 3, seed &+ 23)
                        p = Paint(colour: SIMD3(0.30, 0.31, 0.32) * (0.82 + spangle * 0.30), height: 0.5 + (g - 0.5) * 0.03, roughness: 0.52)
                        p.lay(SIMD3(0.16, 0.15, 0.13), scuff * 0.4, roughness: 0.7)
                    } else {
                        // The roof's underside: white sheet, a joint, and
                        // the strip light along its middle.
                        p = Paint(colour: SIMD3(0.58, 0.58, 0.56) * (0.94 + g * 0.10), height: 0.5, roughness: 0.6)
                        let ss = (s - 0.5) * 2
                        p.lay(SIMD3(0.80, 0.80, 0.76), panel(ss, t, 0.12, 0.88, 0.42, 0.58, soft: 0.01), roughness: 0.4, height: 0.6)
                        p.lay(SIMD3(0.30, 0.30, 0.30), max(band(ss, 0.10, 0.12), band(ss, 0.88, 0.90)) * band(t, 0.40, 0.60))
                    }
                }
                // Level at the edge of a team's column, so that no edge is
                // drawn where two meet.
                let edge = min(s, 1 - s) * Float(size / teams)
                p.height = 0.5 + (p.height - 0.5) * smoothstep(0.5, 3.5, edge)
                paints[y * size + x] = p
            }
        }
        return sheet("pit-stand", size: size, paints: paints, normalStrength: Float(size) / 100, occlusionStrength: 0.9)
    }

    // MARK: - Debris fence

    /// The debris fence on a pit wall, one panel from post to post: welded
    /// mesh in squares, a rail along the top, two cables through it and
    /// one along its foot, half a post at each edge. Galvanised, and
    /// rusted where the mesh is clipped on. The tile is square and the
    /// panel twice as long as it is high, so its squares are drawn twice
    /// as high as wide here: forty across and twenty up.
    static func debrisFence(size: Int, seed: UInt32) -> GeneratedMaterial {
        let across = 40, upward = 20
        let half: Float = 0.042                     // half a wire's width, in squares
        let dirt = fractalField(size: size, cells: 6, octaves: 3, seed: seed &+ 3)
        /// How far inside a wire, 0 at its edge and 1 on its axis, and whether it is an upright.
        func wire(_ x: Int, _ y: Int) -> (cover: Float, upright: Bool) {
            let u = Float(x) / Float(size) * Float(across), v = Float(y) / Float(size) * Float(upward)
            let a: Float = abs(u - u.rounded()), b: Float = abs(v - v.rounded())
            let ca: Float = max(0, 1 - a / half), cb: Float = max(0, 1 - b / half)
            return ca >= cb ? (ca, true) : (cb, false)
        }
        /// A tube seen side on: 1 on its axis, 0 at its edge and beyond.
        func tube(_ distance: Float, _ radius: Float) -> Float {
            let r = distance / radius
            return r < 1 ? (1 - r * r).squareRoot() : 0
        }
        func frame(_ x: Int, _ y: Int) -> Float {
            let u = Float(x) / Float(size), v = Float(y) / Float(size)
            let post = tube(min(u, 1 - u), 0.0125)                      // a 75 mm post, half each side of the wrap
            let rail = tube(abs(v - 0.022), 0.018)                      // the top rail
            let cables = max(tube(abs(v - 0.34), 0.006), tube(abs(v - 0.67), 0.006))
            let foot = tube(abs(v - 0.985), 0.008)
            return max(max(post, rail), max(cables, foot))
        }
        var height = ScalarField(size: size) { x, y in
            let w = wire(x, y)
            // Welded: the uprights lie on the levels.
            let round: Float = (w.cover * (2 - w.cover)).squareRoot() * 0.20 + (w.cover > 0 && w.upright ? 0.07 : 0)
            return max(round, frame(x, y))
        }
        height.normalise()
        var alpha = [Float](repeating: 0, count: size * size)
        for y in 0 ..< size {
            for x in 0 ..< size {
                alpha[y * size + x] = max(min(wire(x, y).cover * 3, 1), min(frame(x, y) * 6, 1))
            }
        }
        let roughness = ScalarField(size: size) { x, y in 0.60 + dirt[x, y] * 0.2 }
        let albedo = colours(size) { x, y in
            let spangle: Float = 0.86 + Noise.random(x / 2, y / 2, seed &+ 5) * 0.26
            var c = SIMD3<Float>(0.27, 0.28, 0.29) * spangle
            c = c + (SIMD3<Float>(0.18, 0.16, 0.13) - c) * smoothstep(0.5, 0.9, dirt[x, y]) * 0.4
            let v = Float(y) / Float(size)
            let tied: Float = frame(x, y) > 0 ? smoothstep(0.74, 0.9, dirt[x + size / 2, y]) * 0.5 + smoothstep(0.95, 1.0, v) * 0.4 : 0
            return c + (SIMD3<Float>(0.24, 0.11, 0.045) - c) * min(tied, 1)
        }
        let ao = ScalarField(size: size, repeating: 1)
        let normals = MaterialSynthesis.normals(from: height, strength: Float(size) / 220)
        var clamped = roughness
        clamped.map { min(max($0, 0.18), 1) }
        return GeneratedMaterial(name: "debris-fence", size: size,
                                 albedo: MaterialPacking.albedo(albedo, alpha: alpha),
                                 normal: MaterialPacking.normal(normals),
                                 orm: MaterialPacking.orm(occlusion: ao, roughness: clamped, metalness: 0),
                                 worldSize: 3)
    }
}
