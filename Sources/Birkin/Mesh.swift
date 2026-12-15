import SceneKit
import simd

@inline(__always) func spow(_ v: Float, _ e: Float) -> Float {
    v < 0 ? -pow(-v, e) : pow(v, e)
}

/// Small mesh toolkit: lofted superellipse bodies and swept tubes.
enum Mesh {
    struct Section {
        var y: Float
        var w: Float
        var d: Float
        var n: Float = 5
        /// Pulls the middle of each side inward, like a Birkin's gussets folding in.
        var pinch: Float = 0
        /// Front and back panels bow outwards by this much in the middle.
        var bulge: Float = 0

        /// Point on this section's outline at unit direction `dir` (before pinching).
        func point(_ t: Float) -> SIMD2<Float> {
            let e = 2 / n
            return [w / 2 * spow(cos(t), e), d / 2 * spow(sin(t), e)]
        }

        func pinched(_ p: SIMD2<Float>) -> SIMD2<Float> {
            var p = p
            if bulge > 0 {
                let across = min(1, abs(p.x) / (w / 2))
                let facing = min(1, abs(p.y) / (d / 2))
                p.y += (p.y < 0 ? -1 : 1) * bulge * (1 - pow(across, 4)) * smoothstep(0.5, 0.9, facing)
            }
            guard pinch > 0 else { return p }
            let zf = min(1, abs(p.y) / (d / 2))
            let fold = pow(max(0, 1 - zf * zf), 1.5)
            return [p.x * (1 - pinch * fold), p.y]
        }
    }

    /// Lofts superellipse cross-sections into a closed body.
    /// Element 0 is the outside (sides + bottom), element 1 the top cap.
    static func loft(_ sections: [Section], segments: Int, uvScale: Float = 1) -> SCNGeometry {
        var pos: [SIMD3<Float>] = []
        var uv: [SIMD2<Float>] = []
        let cols = segments + 1

        for s in sections {
            // Sample the superellipse densely, then place vertices at even arc
            // lengths so flat faces get as many vertices (and as even a texture) as corners.
            let dense = 720
            var ring: [SIMD2<Float>] = []
            var lengths: [Float] = [0]
            for i in 0...dense {
                let t = Float(i) / Float(dense) * 2 * .pi
                ring.append(s.pinched(s.point(t)))
                if i > 0 { lengths.append(lengths[i - 1] + simd_distance(ring[i], ring[i - 1])) }
            }
            let perimeter = lengths[dense]
            var j = 0
            for c in 0...segments {
                let target = Float(c) / Float(segments) * perimeter
                while j < dense - 1 && lengths[j + 1] < target { j += 1 }
                let span = max(1e-6, lengths[j + 1] - lengths[j])
                let f = min(1, max(0, (target - lengths[j]) / span))
                let p = ring[j] + (ring[j + 1] - ring[j]) * f
                pos.append([p.x, s.y, p.y])
                uv.append([target * uvScale, s.y * uvScale])
            }
        }

        var side: [UInt32] = []
        for r in 0..<(sections.count - 1) {
            for c in 0..<segments {
                let a = UInt32(r * cols + c), b = a + 1
                let c2 = a + UInt32(cols), d = c2 + 1
                side += [a, b, c2, b, d, c2]
            }
        }
        orient(&side, pos) { p in SIMD3(p.x, 0, p.z) }
        var nrm = smoothNormals(pos, side)

        func cap(ring: Int, up: Float) -> [UInt32] {
            let s = sections[ring]
            let center = UInt32(pos.count)
            pos.append([0, s.y, 0]); nrm.append([0, up, 0]); uv.append([0, 0])
            let start = pos.count
            for c in 0...segments {
                let p = pos[ring * cols + c]
                pos.append(p); nrm.append([0, up, 0]); uv.append([p.x * uvScale, p.z * uvScale])
            }
            var idx: [UInt32] = []
            for c in 0..<segments {
                idx += [center, UInt32(start + c), UInt32(start + c + 1)]
            }
            orient(&idx, pos) { _ in [0, up, 0] }
            return idx
        }

        let bottom = cap(ring: 0, up: -1)
        let top = cap(ring: sections.count - 1, up: 1)
        return geometry(pos, nrm, uv, [side + bottom, top])
    }

    /// Even, arc-length spaced points around a section (x, z) with their arc length.
    static func ring(_ s: Section, segments: Int) -> [(SIMD2<Float>, Float)] {
        let dense = 720
        var pts: [SIMD2<Float>] = []
        var lengths: [Float] = [0]
        for i in 0...dense {
            // Close the ring exactly: sin(2π) isn't exactly 0 in floating point,
            // and the superellipse power amplifies that into a visible seam.
            pts.append(i == dense ? pts[0] : s.pinched(s.point(Float(i) / Float(dense) * 2 * .pi)))
            if i > 0 { lengths.append(lengths[i - 1] + simd_distance(pts[i], pts[i - 1])) }
        }
        let perimeter = lengths[dense]
        var out: [(SIMD2<Float>, Float)] = []
        var j = 0
        for c in 0...segments {
            let target = Float(c) / Float(segments) * perimeter
            while j < dense - 1 && lengths[j + 1] < target { j += 1 }
            let f = min(1, max(0, (target - lengths[j]) / max(1e-6, lengths[j + 1] - lengths[j])))
            // Texture runs from the middle of the front panel, so folds in the
            // gussets don't shear it.
            out.append((pts[j] + (pts[j + 1] - pts[j]) * f, target - lengths[dense / 4]))
        }
        return out
    }

    /// The bag body: outer shell, plus an open top with a rim, lined walls and a floor.
    /// Element 0 is the outside leather, element 1 the inside.
    /// Built from the same parameters every time, so closed and open shapes
    /// share topology and can be blended with a morpher.
    /// Texture U laid flat on each face (across the front and back, straight
    /// back along the sides) and blended through the rounded corners, so a
    /// tapering gusset doesn't shear the grain. Continuous all the way round
    /// except at the ring's own seam (side centre, x > 0, z = 0).
    static func panelU(x: Float, z: Float, halfWidth: Float) -> Float {
        let D: Float = 0.3, W: Float = 0.5
        let front = D + W - x
        let back = 3 * D + 2 * W + x + W
        let panel = z >= 0 ? front : back
        let side: Float
        if x >= 0 { side = z >= 0 ? z : 4 * D + 4 * W + z } else { side = 2 * D + 2 * W - z }
        let t = min(1, max(0, (abs(x) / max(1e-4, halfWidth) - 0.8) / 0.17))
        let w = t * t * (3 - 2 * t)
        return panel + (side - panel) * w
    }

    static func bagBodyMesh(_ sections: [Section], segments: Int, inset: Float, liningFrom: Float,
                            relief: ((SIMD3<Float>) -> SIMD3<Float>)? = nil,
                            warp: ((SIMD3<Float>) -> SIMD3<Float>)? = nil) -> RawMesh {
        let cols = segments + 1
        var pos: [SIMD3<Float>] = []
        var uv: [SIMD2<Float>] = []

        func addRings(_ list: [Section]) -> Int {
            let start = pos.count
            for s in list {
                for (p, _) in ring(s, segments: segments) {
                    pos.append([p.x, s.y, p.y])
                    uv.append([panelU(x: p.x, z: p.y, halfWidth: s.w / 2), s.y])
                }
            }
            return start
        }
        func grid(start: Int, rows: Int) -> [UInt32] {
            var idx: [UInt32] = []
            for r in 0..<(rows - 1) {
                for c in 0..<segments {
                    let a = UInt32(start + r * cols + c), b = a + 1
                    let c2 = a + UInt32(cols), d = c2 + 1
                    idx += [a, b, c2, b, d, c2]
                }
            }
            return idx
        }

        // Outer shell.
        let outerStart = addRings(sections)
        if let relief { for i in outerStart..<pos.count { pos[i] = relief(pos[i]) } }
        var outer = grid(start: outerStart, rows: sections.count)
        orient(&outer, pos) { p in [p.x, 0, p.z] }

        // Lining, inset from the shell.
        let lining = sections.filter { $0.y >= liningFrom }.map {
            Section(y: $0.y, w: $0.w - 2 * inset, d: $0.d - 2 * inset, n: $0.n, pinch: $0.pinch)
        }
        let liningStart = addRings(lining)
        // A shape change that moves shell and lining together.
        if let warp { for i in outerStart..<pos.count { pos[i] = warp(pos[i]) } }
        var inner = grid(start: liningStart, rows: lining.count)
        orient(&inner, pos) { p in [-p.x, 0, -p.z] }

        var nrm = [SIMD3<Float>](repeating: [0, 1, 0], count: pos.count)
        let outerN = smoothNormals(pos, outer)
        let innerN = smoothNormals(pos, inner)
        for i in outerStart..<liningStart { nrm[i] = outerN[i] }
        for i in liningStart..<pos.count { nrm[i] = innerN[i] }

        // Flat pieces: bottom, rim, lining floor.
        func copyRing(from start: Int, normal: SIMD3<Float>) -> Int {
            let s = pos.count
            for c in 0...segments {
                pos.append(pos[start + c]); uv.append([pos[start + c].x, pos[start + c].z]); nrm.append(normal)
            }
            return s
        }
        func fan(ringStart: Int, normal: SIMD3<Float>) -> [UInt32] {
            let center = UInt32(pos.count)
            pos.append([0, pos[ringStart].y, 0]); uv.append([0, 0]); nrm.append(normal)
            var idx: [UInt32] = []
            for c in 0..<segments { idx += [center, UInt32(ringStart + c), UInt32(ringStart + c + 1)] }
            orient(&idx, pos) { _ in normal }
            return idx
        }

        let bottom = fan(ringStart: copyRing(from: outerStart, normal: [0, -1, 0]), normal: [0, -1, 0])

        let rimOuter = copyRing(from: outerStart + (sections.count - 1) * cols, normal: [0, 1, 0])
        let rimInner = copyRing(from: liningStart + (lining.count - 1) * cols, normal: [0, 1, 0])
        var rim: [UInt32] = []
        for c in 0..<segments {
            let a = UInt32(rimOuter + c), b = a + 1, i = UInt32(rimInner + c), j = i + 1
            rim += [a, b, i, b, j, i]
        }
        orient(&rim, pos) { _ in [0, 1, 0] }

        let floor = fan(ringStart: copyRing(from: liningStart, normal: [0, 1, 0]), normal: [0, 1, 0])

        return RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [outer + bottom, rim + inner + floor])
    }

    /// Saddle stitching: a row of tiny slanted raised stitches following a path.
    /// `normals` gives the surface normal at each path point.
    static func stitches(along path: [SIMD3<Float>], normals: [SIMD3<Float>],
                         spacing: Float = 0.013, length: Float = 0.0105,
                         width: Float = 0.0038, height: Float = 0.003, slant: Float = 0.4) -> SCNGeometry {
        stitchesMesh(along: path, normals: normals, spacing: spacing, length: length,
                     width: width, height: height, slant: slant).geometry()
    }

    /// `count` fixes the number of stitches (so two shapes can be blended).
    static func stitchesMesh(along path: [SIMD3<Float>], normals: [SIMD3<Float>],
                             spacing: Float = 0.013, length: Float = 0.0105,
                             width: Float = 0.0038, height: Float = 0.003, slant: Float = 0.4,
                             count fixedCount: Int? = nil) -> RawMesh {
        var pos: [SIMD3<Float>] = []
        var nrm: [SIMD3<Float>] = []
        var idx: [UInt32] = []

        var lengths: [Float] = [0]
        for i in 1..<path.count { lengths.append(lengths[i - 1] + simd_distance(path[i], path[i - 1])) }
        let total = lengths.last ?? 0
        let count = fixedCount ?? max(1, Int(total / spacing))
        var seg = 0
        for k in 0..<count {
            let target = (Float(k) + 0.5) * total / Float(count)
            while seg < path.count - 2 && lengths[seg + 1] < target { seg += 1 }
            let span = max(1e-6, lengths[seg + 1] - lengths[seg])
            let f = (target - lengths[seg]) / span
            let p = path[seg] + (path[seg + 1] - path[seg]) * f
            let n = simd_normalize(normals[seg] + (normals[seg + 1] - normals[seg]) * f)
            var t = simd_normalize(path[seg + 1] - path[seg])
            t = simd_normalize(t - simd_dot(t, n) * n)
            let b = simd_cross(n, t)
            let d = cos(slant) * t + sin(slant) * b
            let side = simd_cross(n, d)

            let base = UInt32(pos.count)
            let halfD: SIMD3<Float> = d * (length / 2)
            let halfS: SIMD3<Float> = side * (width / 2)
            let top: SIMD3<Float> = n * height
            let points: [SIMD3<Float>] = [p - halfD, p - halfS, p + halfD, p + halfS, p + top]
            let dirs: [SIMD3<Float>] = [-d, -side, d, side, n]
            for (q, dir) in zip(points, dirs) {
                pos.append(q)
                nrm.append(simd_normalize(n * 0.6 + dir))
            }
            let b1 = base + 1, b2 = base + 2, b3 = base + 3, b4 = base + 4
            var tri: [UInt32] = [base, b1, b4, b1, b2, b4, b2, b3, b4, b3, base, b4]
            orient(&tri, pos, normals: nrm)
            idx += tri
        }
        let uv = [SIMD2<Float>](repeating: .zero, count: pos.count)
        return RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [idx])
    }

    /// Sweeps a circle along a path (used for the rolled handles).
    static func tube(_ path: [SIMD3<Float>], radius: Float, sides: Int, uvScale: Float = 1) -> SCNGeometry {
        tubeMesh(path, radius: radius, sides: sides, uvScale: uvScale).geometry()
    }

    static func tubeMesh(_ path: [SIMD3<Float>], radius: Float, sides: Int, uvScale: Float = 1) -> RawMesh {
        var pos: [SIMD3<Float>] = []
        var nrm: [SIMD3<Float>] = []
        var uv: [SIMD2<Float>] = []
        let n = path.count

        var tangents: [SIMD3<Float>] = []
        for i in 0..<n {
            let a = path[max(0, i - 1)], b = path[min(n - 1, i + 1)]
            tangents.append(simd_normalize(b - a))
        }
        var normal = simd_normalize(simd_cross(tangents[0], abs(tangents[0].z) < 0.9 ? [0, 0, 1] : [1, 0, 0]))
        var length: Float = 0

        for i in 0..<n {
            let t = tangents[i]
            normal = simd_normalize(normal - simd_dot(normal, t) * t)
            let binormal = simd_cross(t, normal)
            if i > 0 { length += simd_distance(path[i], path[i - 1]) }
            for k in 0...sides {
                let a = Float(k) / Float(sides) * 2 * .pi
                let dir = cos(a) * normal + sin(a) * binormal
                pos.append(path[i] + radius * dir)
                nrm.append(dir)
                uv.append([length * uvScale, Float(k) / Float(sides) * radius * 6.3 * uvScale])
            }
        }

        var idx: [UInt32] = []
        let cols = sides + 1
        for i in 0..<(n - 1) {
            for k in 0..<sides {
                let a = UInt32(i * cols + k), b = a + 1
                let c = a + UInt32(cols), d = c + 1
                idx += [a, b, c, b, d, c]
            }
        }
        orient(&idx, pos, normals: nrm)
        return RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [idx])
    }

    // MARK: - Helpers

    static func orient(_ idx: inout [UInt32], _ pos: [SIMD3<Float>], outward: (SIMD3<Float>) -> SIMD3<Float>) {
        for t in stride(from: 0, to: idx.count, by: 3) {
            let a = pos[Int(idx[t])], b = pos[Int(idx[t + 1])], c = pos[Int(idx[t + 2])]
            if simd_dot(simd_cross(b - a, c - a), outward((a + b + c) / 3)) < 0 {
                idx.swapAt(t + 1, t + 2)
            }
        }
    }

    static func orient(_ idx: inout [UInt32], _ pos: [SIMD3<Float>], normals: [SIMD3<Float>]) {
        for t in stride(from: 0, to: idx.count, by: 3) {
            let ia = Int(idx[t]), ib = Int(idx[t + 1]), ic = Int(idx[t + 2])
            let face = simd_cross(pos[ib] - pos[ia], pos[ic] - pos[ia])
            if simd_dot(face, normals[ia] + normals[ib] + normals[ic]) < 0 {
                idx.swapAt(t + 1, t + 2)
            }
        }
    }

    /// Area-weighted smooth normals, welded across seams by position.
    static func smoothNormals(_ pos: [SIMD3<Float>], _ idx: [UInt32]) -> [SIMD3<Float>] {
        var acc = [SIMD3<Float>](repeating: .zero, count: pos.count)
        for t in stride(from: 0, to: idx.count, by: 3) {
            let a = Int(idx[t]), b = Int(idx[t + 1]), c = Int(idx[t + 2])
            let n = simd_cross(pos[b] - pos[a], pos[c] - pos[a])
            acc[a] += n; acc[b] += n; acc[c] += n
        }
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>((p * 20000).rounded(.toNearestOrAwayFromZero)) }
        var welded: [SIMD3<Int32>: SIMD3<Float>] = [:]
        for i in pos.indices { welded[key(pos[i]), default: .zero] += acc[i] }
        return pos.map { p in
            let n = welded[key(p)] ?? .zero
            return simd_length(n) > 1e-9 ? simd_normalize(n) : [0, 1, 0]
        }
    }

    /// Triangle list from any element (strips and polygons included).
    static func triangles(_ e: SCNGeometryElement) -> [UInt32] {
        let size = e.bytesPerIndex
        let indices: [UInt32] = e.data.withUnsafeBytes { raw in
            (0..<(raw.count / size)).map { i in
                switch size {
                case 1: UInt32(raw.load(fromByteOffset: i, as: UInt8.self))
                case 2: UInt32(raw.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self))
                default: raw.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)
                }
            }
        }
        switch e.primitiveType {
        case .triangles:
            return Array(indices.prefix(e.primitiveCount * 3))
        case .triangleStrip:
            var out: [UInt32] = []
            for i in 0..<max(0, indices.count - 2) {
                let (a, b, c) = (indices[i], indices[i + 1], indices[i + 2])
                if a == b || b == c || a == c { continue }
                out += i % 2 == 0 ? [a, b, c] : [b, a, c]
            }
            return out
        case .polygon:
            // Vertex counts first, then each polygon's indices.
            let counts = indices.prefix(e.primitiveCount).map(Int.init)
            var cursor = e.primitiveCount, out: [UInt32] = []
            for n in counts {
                guard cursor + n <= indices.count else { break }
                for k in 1..<max(1, n - 1) { out += [indices[cursor], indices[cursor + k], indices[cursor + k + 1]] }
                cursor += n
            }
            return out
        default:
            return []
        }
    }

    static func geometry(_ pos: [SIMD3<Float>], _ nrm: [SIMD3<Float>], _ uv: [SIMD2<Float>],
                         _ elements: [[UInt32]], colors: [SIMD4<Float>] = []) -> SCNGeometry {
        let stride3 = MemoryLayout<SIMD3<Float>>.stride
        let stride2 = MemoryLayout<SIMD2<Float>>.stride
        let vertices = SCNGeometrySource(
            data: pos.withUnsafeBytes { Data($0) }, semantic: .vertex, vectorCount: pos.count,
            usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
            dataOffset: 0, dataStride: stride3)
        let normals = SCNGeometrySource(
            data: nrm.withUnsafeBytes { Data($0) }, semantic: .normal, vectorCount: nrm.count,
            usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
            dataOffset: 0, dataStride: stride3)
        let texcoords = SCNGeometrySource(
            data: uv.withUnsafeBytes { Data($0) }, semantic: .texcoord, vectorCount: uv.count,
            usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4,
            dataOffset: 0, dataStride: stride2)
        let els = elements.map { SCNGeometryElement(indices: $0, primitiveType: .triangles) }
        var sources = [vertices, normals, texcoords]
        if !colors.isEmpty {
            precondition(colors.count == pos.count)
            sources.append(SCNGeometrySource(
                data: colors.withUnsafeBytes { Data($0) }, semantic: .color, vectorCount: colors.count,
                usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4,
                dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride))
        }
        return SCNGeometry(sources: sources, elements: els)
    }
}


/// Mesh data before it becomes an SCNGeometry.
struct RawMesh {
    var pos: [SIMD3<Float>]
    var nrm: [SIMD3<Float>]
    var uv: [SIMD2<Float>]
    var elements: [[UInt32]]
    var colors: [SIMD4<Float>] = []

    func geometry() -> SCNGeometry {
        Mesh.geometry(pos, nrm, uv, elements, colors: colors)
    }
}

/// Blends between two meshes with the same topology (closed and open bag).
/// Done on the CPU, and only when the weight changes, which is just while the
/// bag opens or closes.
final class BlendedMesh {
    private let a: RawMesh
    private let b: RawMesh
    /// Optional third shape (the bag stuffed full), added on top.
    private let c: RawMesh?
    private let elements: [SCNGeometryElement]
    private let texcoords: SCNGeometrySource
    private let materials: [SCNMaterial]
    let node = SCNNode()
    private var weight: Float = -1
    private var fullness: Float = -1

    init(_ a: RawMesh, _ b: RawMesh, full c: RawMesh? = nil, materials: [SCNMaterial]) {
        precondition(a.pos.count == b.pos.count && (c?.pos.count ?? a.pos.count) == a.pos.count,
                     "Blended meshes need matching topology")
        self.a = a
        self.b = b
        self.c = c
        self.materials = materials
        elements = a.elements.map { SCNGeometryElement(indices: $0, primitiveType: .triangles) }
        texcoords = SCNGeometrySource(
            data: a.uv.withUnsafeBytes { Data($0) }, semantic: .texcoord, vectorCount: a.uv.count,
            usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4,
            dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride)
        set(0)
    }

    func set(_ w: Float, full f: Float = 0) {
        let f = c == nil ? 0 : f
        guard abs(w - weight) > 1e-4 || abs(f - fullness) > 1e-4 else { return }
        weight = w
        fullness = f
        var pos: [SIMD3<Float>]
        var nrm: [SIMD3<Float>]
        if w <= 0 {
            pos = a.pos; nrm = a.nrm
        } else if w >= 1 {
            pos = b.pos; nrm = b.nrm
        } else {
            pos = zip(a.pos, b.pos).map { $0 + ($1 - $0) * w }
            nrm = zip(a.nrm, b.nrm).map { $0 + ($1 - $0) * w }
        }
        if let c, f > 0 {
            for i in pos.indices {
                pos[i] += (c.pos[i] - a.pos[i]) * f
                nrm[i] += (c.nrm[i] - a.nrm[i]) * f
            }
        }
        if w > 0 && w < 1 || f > 0 {
            nrm = nrm.map { simd_length($0) > 1e-6 ? simd_normalize($0) : $0 }
        }
        let stride = MemoryLayout<SIMD3<Float>>.stride
        let vertices = SCNGeometrySource(
            data: pos.withUnsafeBytes { Data($0) }, semantic: .vertex, vectorCount: pos.count,
            usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
            dataOffset: 0, dataStride: stride)
        let normals = SCNGeometrySource(
            data: nrm.withUnsafeBytes { Data($0) }, semantic: .normal, vectorCount: nrm.count,
            usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
            dataOffset: 0, dataStride: stride)
        let geometry = SCNGeometry(sources: [vertices, normals, texcoords], elements: elements)
        geometry.materials = materials
        node.geometry = geometry
    }
}

/// Like `BlendedMesh`, but blended on the GPU by SceneKit's morpher: each
/// target is an offset from the base, added with its weight, so setting the
/// weights costs nothing on the main thread. Weights may be any value.
final class MorphedMesh {
    let node: SCNNode
    private let morpher = SCNMorpher()
    private var weights: [Float]

    convenience init(_ base: RawMesh, targets: [RawMesh], materials: [SCNMaterial]) {
        self.init(base, offsets: targets.map { t in
            precondition(t.pos.count == base.pos.count, "Morph targets need matching topology")
            return (zip(t.pos, base.pos).map { $0 - $1 }, zip(t.nrm, base.nrm).map { $0 - $1 })
        }, materials: materials)
    }

    init(_ base: RawMesh, offsets: [(pos: [SIMD3<Float>], nrm: [SIMD3<Float>])], materials: [SCNMaterial]) {
        let geometry = base.geometry()
        geometry.materials = materials
        node = SCNNode(geometry: geometry)
        weights = Array(repeating: 0, count: offsets.count)
        morpher.calculationMode = .additive
        morpher.unifiesNormals = false
        morpher.targets = offsets.map { offset in
            let stride = MemoryLayout<SIMD3<Float>>.stride
            func source(_ v: [SIMD3<Float>], _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource {
                SCNGeometrySource(data: v.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: v.count,
                                  usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
                                  dataOffset: 0, dataStride: stride)
            }
            return SCNGeometry(sources: [source(offset.pos, .vertex), source(offset.nrm, .normal)],
                               elements: geometry.elements)
        }
        node.morpher = morpher
    }

    /// Sets the weights in target order (missing ones stay as they are).
    func set(_ values: Float...) {
        for (i, w) in values.enumerated() where i < weights.count && abs(w - weights[i]) > 1e-5 {
            weights[i] = w
            morpher.setWeight(CGFloat(w), forTargetAt: i)
        }
    }
}
