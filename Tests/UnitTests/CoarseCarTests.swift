// SPDX-License-Identifier: GPL-2.0-only
import XCTest
import simd
@testable import TORCSRender

final class CoarseCarTests: XCTestCase {
    /// A shell of the given size with `n` faces a side: six sides, each a
    /// grid, sharing their edges.
    private func shell(_ size: SIMD3<Float>, divisions n: Int) -> MeshSubdivision.Mesh {
        var positions: [SIMD3<Float>] = [], indices: [UInt32] = []
        let axes: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)), (SIMD3(-1, 0, 0), SIMD3(0, 0, 1), SIMD3(0, 1, 0)),
            (SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(1, 0, 0)), (SIMD3(0, -1, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 1)),
            (SIMD3(0, 0, 1), SIMD3(1, 0, 0), SIMD3(0, 1, 0)), (SIMD3(0, 0, -1), SIMD3(0, 1, 0), SIMD3(1, 0, 0)),
        ]
        for (out, a, b) in axes {
            let first = UInt32(positions.count)
            for j in 0 ... n {
                for i in 0 ... n {
                    let s = Float(i) / Float(n) * 2 - 1, t = Float(j) / Float(n) * 2 - 1
                    positions.append((out + a * s + b * t) * size / 2)
                }
            }
            for j in 0 ..< n {
                for i in 0 ..< n {
                    let k = first + UInt32(j * (n + 1) + i)
                    indices += [k, k + 1, k + UInt32(n + 2), k, k + UInt32(n + 2), k + UInt32(n + 1)]
                }
            }
        }
        return MeshSubdivision.Mesh(positions: positions, normals: positions.map { simd_normalize($0) },
                                    uv0: positions.map { SIMD2($0.x, $0.y) }, uv1: [], indices: indices)
    }

    private func box(_ mesh: MeshSubdivision.Mesh) -> SIMD3<Float> {
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for p in mesh.positions { low = simd_min(low, p); high = simd_max(high, p) }
        return high - low
    }

    func testACoarseCarKeepsItsShapeAndAFineOneIsRounded() {
        // A car in fifteen faces a side is fine: edges of a third of a
        // metre and less. In three, it is a rally car.
        let size = SIMD3<Float>(4.4, 1.8, 1.2)
        let fine = shell(size, divisions: 24), coarse = shell(size, divisions: 3)
        XCTAssertLessThan(MeshSubdivision.meanEdge(group: [fine]), MeshSubdivision.coarseEdge)
        XCTAssertGreaterThan(MeshSubdivision.meanEdge(group: [coarse]), MeshSubdivision.coarseEdge)

        let kept = MeshSubdivision.refine(group: [coarse], levels: 2)[0]
        XCTAssertEqual(kept.triangleCount, coarse.triangleCount, "no face is added")
        XCTAssertLessThan(simd_length(box(kept) - size), 1e-4, "and none is moved")

        let rounded = MeshSubdivision.refine(group: [fine], levels: 2)[0]
        XCTAssertGreaterThan(rounded.triangleCount, fine.triangleCount * 10)
    }

    func testACoarseCarIsShadedSmoothAcrossItsFacesAndNotAcrossItsEdges() {
        // A roof in two faces that meet at forty degrees is one surface; a
        // roof and a side at eighty are two.
        func ridge(_ degrees: Float) -> MeshSubdivision.Mesh {
            let a = degrees * .pi / 180
            let positions: [SIMD3<Float>] = [SIMD3(-1, -1, 0), SIMD3(0, -1, 0), SIMD3(0, 1, 0), SIMD3(-1, 1, 0),
                                             SIMD3(cos(a), -1, -sin(a)), SIMD3(cos(a), 1, -sin(a))]
            return MeshSubdivision.Mesh(positions: positions, normals: positions.map { _ in SIMD3(0, 0, 1) },
                                        uv0: positions.map { SIMD2($0.x, $0.y) }, uv1: [],
                                        indices: [0, 1, 2, 0, 2, 3, 1, 4, 5, 1, 5, 2])
        }
        // Shaded as one, each vertex of the ridge is one vertex with one
        // normal; as two, it is two.
        func verticesOnTheRidge(_ mesh: MeshSubdivision.Mesh) -> Int {
            mesh.positions.filter { abs($0.x) < 1e-5 }.count
        }
        XCTAssertEqual(verticesOnTheRidge(MeshSubdivision.smooth(group: [ridge(40)])[0]), 2)
        XCTAssertEqual(verticesOnTheRidge(MeshSubdivision.smooth(group: [ridge(80)])[0]), 4)
    }
}
