import AppKit
import SceneKit
import simd

/// Little keychain friends that hang off the bag and swing on their own.
/// Plush friends, lacquered cherries, enamel flowers and a fur pompom, each
/// on a split ring.
enum Charm: String, CaseIterable, Identifiable {
    case none, cherry, bunny, bear, flowers, pom

    var id: String { rawValue }

    var name: String {
        switch self {
        case .none: "No keychain"
        case .cherry: "Cherries"
        case .bunny: "Bunny"
        case .bear: "Bear"
        case .flowers: "Flowers"
        case .pom: "Pompom"
        }
    }

    static func with(id: String?) -> Charm { Charm(rawValue: id ?? "") ?? .none }
}

/// Where a keychain clips on, in bag space (before the bag's display scale).
struct CharmMount {
    var position: SIMD3<Float>
    /// 0 = on the front (it leans out over the panel); -1 / +1 = on the
    /// left / right side (it can swing outwards but not into the bag).
    var side: Float = 0
    /// How far it leans away from the bag when hanging still (radians).
    var lean: Float = 0.3
}

// The picker and meshes stay in development builds until the keychains ship.
#if DEBUG
@MainActor
enum CharmBuilder {
    /// The whole keychain, hanging straight down from the origin (the split ring).
    /// `metal` is the bag's hardware, so the ring and chain match it.
    /// `fur` gets the bag's colour for the pompom.
    static func make(_ charm: Charm, metal: SCNMaterial, fur: SCNMaterial) -> SCNNode? {
        guard charm != .none else { return nil }
        let root = SCNNode()

        // Split ring.
        let ring = SCNTorus(ringRadius: 0.011, pipeRadius: 0.0018)
        ring.ringSegmentCount = 32
        ring.pipeSegmentCount = 8
        ring.materials = [metal]
        let ringNode = SCNNode(geometry: ring)
        ringNode.simdEulerAngles = [.pi / 2, 0, 0]
        ringNode.simdPosition = [0, -0.009, 0]
        root.addChildNode(ringNode)
        if charm == .flowers {
            flowers(root, metal: metal)
        } else {
            // A short chain of links, then the figure.
            let link = SCNTorus(ringRadius: 0.0055, pipeRadius: 0.0014)
            link.ringSegmentCount = 20
            link.pipeSegmentCount = 6
            link.materials = [metal]
            for i in 0..<5 {
                let l = SCNNode(geometry: link)
                l.simdScale = [1, 1, 1.5]
                l.simdEulerAngles = [.pi / 2, Float(i % 2) * .pi / 2, 0]
                l.simdPosition = [0, -0.024 - Float(i) * 0.0125, 0]
                root.addChildNode(l)
            }
            let figure = SCNNode()
            figure.simdPosition = [0, -0.087, 0]
            // About 7 cm tall, like a real bag charm.
            figure.simdScale = SIMD3(repeating: 1.75)
            root.addChildNode(figure)
            switch charm {
            case .none, .flowers: break
            case .cherry: cherry(figure, metal: metal)
            case .bunny: plush(CharmMeshes.bunny, in: figure)
            case .bear: plush(CharmMeshes.bear, in: figure)
            case .pom:
                // A little metal eye screwed into the fluff.
                let eye = SCNCylinder(radius: 0.0019, height: 0.01)
                eye.materials = [metal]
                let eyeNode = SCNNode(geometry: eye)
                eyeNode.simdPosition = [0, -0.003, 0]
                figure.addChildNode(eyeNode)
                // A little bell cap gathering the fur at the top.
                let bell = SCNCone(topRadius: 0.0022, bottomRadius: 0.0058, height: 0.0055)
                bell.radialSegmentCount = 32
                bell.materials = [metal]
                let bellNode = SCNNode(geometry: bell)
                bellNode.simdPosition = [0, -0.0085, 0]
                figure.addChildNode(bellNode)
                pom(figure, fur: fur)
            }
        }
        root.enumerateHierarchy { node, _ in node.castsShadow = true }
        return root
    }

    // MARK: Materials

    private static func pbr(_ c: SIMD3<Float>, roughness: Double, clearCoat: Double = 0, coatRoughness: Double = 0.05) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
        m.roughness.contents = NSNumber(value: roughness)
        m.metalness.contents = NSNumber(value: 0)
        m.clearCoat.contents = NSNumber(value: clearCoat)
        m.clearCoatRoughness.contents = NSNumber(value: coatRoughness)
        return m
    }

    /// Cotton or polyester thread: matte with a soft sheen along the strands.
    private static func thread(_ c: SIMD3<Float>) -> SCNMaterial {
        let m = pbr(c, roughness: 0.55)
        m.shaderModifiers = [.surface: """
        float rim = pow(1.0 - saturate(dot(_surface.normal, _surface.view)), 2.0);
        _surface.emission.rgb += _surface.diffuse.rgb * rim * 0.25;
        """]
        return m
    }

    private static func node(_ g: SCNGeometry, _ m: SCNMaterial, in parent: SCNNode) {
        g.materials = [m]
        parent.addChildNode(SCNNode(geometry: g))
    }

    // MARK: Plush

    private static func plush(_ p: CharmMeshes.Plush, in f: SCNNode) {
        let furMat = Fur.material(p.style, shells: p.body.count)
        node(p.body.geometry(furMat), furMat, in: f)
        for ear in p.ears {
            let m = Fur.material(ear.style, shells: ear.shells.count)
            let pivot = SCNNode()
            pivot.simdTransform = ear.transform
            f.addChildNode(pivot)
            node(ear.shells.geometry(m), m, in: pivot)
        }
        for t in p.threads { node(t.mesh.geometry(), thread(t.color), in: f) }
        for (pos, nrm) in p.safetyEyes {
            // Matte black safety eyes, half sunk into the pile.
            let eye = SCNSphere(radius: 0.0034)
            eye.segmentCount = 24
            let m = pbr([0.02, 0.018, 0.018], roughness: 0.32, clearCoat: 0.6, coatRoughness: 0.18)
            eye.materials = [m]
            let n = SCNNode(geometry: eye)
            n.simdPosition = pos + nrm * 0.0003
            n.simdOrientation = simd_quatf(from: [0, 0, 1], to: nrm)
            n.simdScale = [1, 1, 0.62]
            f.addChildNode(n)
        }
        // Twisted cord loop sewn into the top seam.
        node(p.loop.geometry(), thread(p.loopColor), in: f)
        if let bow = p.bow {
            // Satin ribbon: a soft, bright sheen.
            let satin = thread(p.bowColor)
            satin.roughness.contents = NSNumber(value: 0.38)
            satin.isDoubleSided = true
            node(bow.geometry(), satin, in: f)
        }
    }

    // MARK: Cherries

    /// Glass-like resin: dark at the core, glowing red where light passes
    /// through, lighter at the thin edges, under a crisp clear coat.
    private static func resin() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(srgbRed: 0.36, green: 0.0, blue: 0.03, alpha: 1)
        m.roughness.contents = NSNumber(value: 0.28)
        m.metalness.contents = NSNumber(value: 0)
        m.clearCoat.contents = NSNumber(value: 1)
        m.clearCoatRoughness.contents = NSNumber(value: 0.02)
        m.shaderModifiers = [.surface: """
        float3 N = _surface.normal;
        float ndv = saturate(dot(N, _surface.view));
        float3 L = normalize((scn_frame.viewTransform * float4(-0.47, 0.68, 0.56, 0.0)).xyz);
        float through = saturate(dot(-N, L) * 0.6 + 0.3);
        float edge = pow(1.0 - ndv, 2.0);
        float3 glow = float3(0.9, 0.025, 0.045);
        _surface.diffuse.rgb *= mix(0.75, 1.5, edge);
        _surface.emission.rgb += glow * (through * through * 0.6 + edge * 0.3);
        """]
        return m
    }

    private static func cherry(_ f: SCNNode, metal: SCNMaterial) {
        let parts = CharmMeshes.cherries
        let red = resin()
        for c in parts.cherries {
            let pivot = SCNNode()
            pivot.simdTransform = c
            f.addChildNode(pivot)
            node(parts.cherry.geometry(), red, in: pivot)
        }
        let stem = pbr([1, 1, 1], roughness: 0.55)
        node(parts.stems, stem, in: f)
        let leaf = pbr([0.16, 0.42, 0.15], roughness: 0.15, clearCoat: 1, coatRoughness: 0.03)
        let leafNode = SCNNode()
        leafNode.simdTransform = parts.leafTransform
        f.addChildNode(leafNode)
        node(parts.leaf.geometry(), leaf, in: leafNode)
        // A little gold cap where the stems are gathered, on a jump ring.
        node(parts.cap.geometry(), metal, in: f)
        let jump = SCNTorus(ringRadius: 0.0034, pipeRadius: 0.0007)
        jump.materials = [metal]
        let j = SCNNode(geometry: jump)
        j.simdEulerAngles = [.pi / 2, 0, 0]
        j.simdPosition = [0, 0.0062, 0]
        f.addChildNode(j)
    }

    // MARK: Flowers

    /// Three enamel flowers, each on its own short chain.
    private static func flowers(_ root: SCNNode, metal: SCNMaterial) {
        let parts = CharmMeshes.flower
        let enamel = SCNMaterial()
        enamel.lightingModel = .physicallyBased
        enamel.diffuse.contents = NSColor(srgbRed: 0.86, green: 0.84, blue: 0.8, alpha: 1)
        enamel.roughness.contents = NSNumber(value: 0.2)
        enamel.metalness.contents = NSNumber(value: 0)
        enamel.clearCoat.contents = NSNumber(value: 1)
        enamel.clearCoatRoughness.contents = NSNumber(value: 0.02)
        let link = SCNTorus(ringRadius: 0.0042, pipeRadius: 0.0011)
        link.ringSegmentCount = 16
        link.pipeSegmentCount = 6
        link.materials = [metal]
        let jump = SCNTorus(ringRadius: 0.0036, pipeRadius: 0.0009)
        jump.ringSegmentCount = 16
        jump.pipeSegmentCount = 6
        jump.materials = [metal]
        let hub: SIMD3<Float> = [0, -0.021, 0]
        for (x, y, z, tilt) in [(Float(-0.03), Float(-0.062), Float(0.006), Float(0.28)),
                                (0.032, -0.092, -0.006, -0.2), (0.004, -0.138, 0.012, 0.08)] {
            let top = SIMD3<Float>(x, y, z)
            // Links from the ring down to the jump ring on the flower.
            let d = top - hub, len = simd_length(d)
            let count = max(1, Int(len / 0.0095))
            for i in 0..<count {
                let l = SCNNode(geometry: link)
                l.simdScale = [1, 1, 1.4]
                l.simdPosition = hub + d * ((Float(i) + 0.5) / Float(count))
                l.simdOrientation = simd_quatf(from: [0, 1, 0], to: d / len)
                    * simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
                    * simd_quatf(angle: Float(i % 2) * .pi / 2, axis: [0, 0, 1])
                root.addChildNode(l)
            }
            let j = SCNNode(geometry: jump)
            j.simdPosition = top
            j.simdEulerAngles = [0, .pi / 2, 0]
            root.addChildNode(j)
            let f = SCNNode()
            // The cast bail at the tip of the top petal sits in the jump ring.
            f.simdPosition = top + SIMD3(0, -parts.bail, 0)
            f.simdEulerAngles = [0, 0, tilt]
            root.addChildNode(f)
            node(parts.metal.geometry(), metal, in: f)
            node(parts.enamel.geometry(), enamel, in: f)
        }
    }

    // MARK: Pompom

    /// A fluffy fur pompom in the bag's colour.
    private static func pom(_ f: SCNNode, fur: SCNMaterial) {
        let p = CharmMeshes.pom
        Fur.apply(p.style, shells: p.shells.count, to: fur)
        fur.roughness.contents = NSNumber(value: 0.8)
        node(p.shells.geometry(fur), fur, in: f)
    }
}

/// The heavy meshes, built once and shared by every bag after that.
enum CharmMeshes {
    typealias V = SIMD3<Float>

    struct Thread { var mesh: RawMesh; var color: SIMD3<Float> }
    struct Ear { var shells: Fur.Shells; var style: Fur.Style; var transform: simd_float4x4 }
    struct Plush {
        var body: Fur.Shells
        var style: Fur.Style
        var ears: [Ear]
        var threads: [Thread]
        var safetyEyes: [(V, V)]
        var loop: RawMesh
        var loopColor: SIMD3<Float>
        var bow: RawMesh?
        var bowColor: SIMD3<Float> = .zero
    }

    static let bunny = makeBunny()
    static let bear = makeBear()
    static let cherries = makeCherries()
    static let flower = makeFlower()
    static let pom = makePom()

    /// Builds every keychain's meshes in the background shortly after launch,
    /// so picking one never stalls a frame. (Static lets are built once,
    /// thread-safely; a pick that races this just waits for it.)
    static func prewarm(first: Charm) {
        DispatchQueue.global(qos: .utility).async {
            let all: [Charm] = [first] + Charm.allCases.filter { $0 != first }
            for c in all {
                switch c {
                case .none: break
                case .bunny: _ = bunny
                case .bear: _ = bear
                case .cherry: _ = cherries
                case .flowers: _ = flower
                case .pom: _ = pom
                }
            }
        }
    }

    // MARK: Shared pieces

    static func merge(_ meshes: [RawMesh]) -> RawMesh {
        var out = RawMesh(pos: [], nrm: [], uv: [], elements: [[]])
        for m in meshes {
            let o = UInt32(out.pos.count)
            out.pos += m.pos
            out.nrm += m.nrm
            out.uv += m.uv
            for e in m.elements { out.elements[0] += e.map { $0 + o } }
        }
        return out
    }

    static func raw(_ s: SDF.Surface) -> RawMesh {
        RawMesh(pos: s.pos, nrm: s.nrm, uv: s.pos.map { [$0.x * 40, $0.y * 40] }, elements: [s.idx])
    }

    /// A flat ribbon swept along `path`, its width along `across`.
    static func ribbon(_ path: [V], across: [V], width: [Float], thickness: Float) -> RawMesh {
        let sides = 12
        var pos: [V] = [], nrm: [V] = [], uv: [SIMD2<Float>] = []
        var length: Float = 0
        for i in path.indices {
            let t = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)])
            let w = simd_normalize(across[i] - simd_dot(across[i], t) * t)
            let n = simd_cross(t, w)
            if i > 0 { length += simd_distance(path[i], path[i - 1]) }
            for k in 0...sides {
                let a = Float(k) / Float(sides) * 2 * .pi
                let c = cos(a), s = sin(a)
                let x = spow(c, 0.25) * width[i] / 2, y = spow(s, 0.25) * thickness / 2
                pos.append(path[i] + w * x + n * y)
                // Mostly the flat faces' normals, rounding over at the edges.
                let nn = simd_normalize(w * spow(c, 3) * 0.6 + n * spow(s, 0.3))
                nrm.append(nn)
                uv.append([Float(k) / Float(sides) * 0.03, length])
            }
        }
        var idx: [UInt32] = []
        let cols = sides + 1
        for i in 0..<(path.count - 1) {
            for k in 0..<sides {
                let a = UInt32(i * cols + k), b = a + 1, c = a + UInt32(cols), d = c + 1
                idx += [a, b, c, b, d, c]
            }
        }
        Mesh.orient(&idx, pos, normals: nrm)
        return RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [idx])
    }

    /// Satin stitches filling an oval on the surface `f`: parallel threads
    /// laid side by side, each bulging a little over the padding.
    static func satin(center: V, radii: SIMD2<Float>, angle: Float = 0, shape: (Float) -> Float = { sqrt(max(0, 1 - $0 * $0)) },
                      spacing: Float, thread: Float, _ f: (V) -> Float) -> RawMesh {
        let (c, n) = SDF.project(center, f)
        var u = simd_normalize(simd_cross([0, 1, 0], n))
        var v = simd_cross(n, u)
        let ca = cos(angle), sa = sin(angle)
        (u, v) = (u * ca + v * sa, v * ca - u * sa)
        var meshes: [RawMesh] = []
        let rows = max(1, Int(2 * radii.y / spacing))
        for r in 0...rows {
            let yy = -1 + 2 * Float(r) / Float(rows)
            let half = shape(yy)
            if half < 0.08 { continue }
            var path: [V] = []
            for k in 0...8 {
                let xx = (-1 + 2 * Float(k) / 8) * half
                let p = c + u * (xx * radii.x) + v * (yy * radii.y)
                let (q, qn) = SDF.project(p, f, steps: 3)
                let bulge = thread * 0.5 + thread * 0.9 * (1 - xx * xx) * (1 - yy * yy)
                path.append(q + qn * bulge)
            }
            meshes.append(Mesh.tubeMesh(path, radius: thread, sides: 6))
        }
        return merge(meshes)
    }

    /// A single straight stitch from `a` to `b`, lying on the surface.
    static func stitch(_ a: V, _ b: V, thread: Float, _ f: (V) -> Float) -> RawMesh {
        var path: [V] = []
        for k in 0...6 {
            let t = Float(k) / 6
            let (q, n) = SDF.project(a + (b - a) * t, f, steps: 3)
            path.append(q + n * thread * (0.6 + 0.5 * sin(t * .pi)))
        }
        return Mesh.tubeMesh(path, radius: thread, sides: 6)
    }

    /// Mirrors a pelt across x (for the other ear).
    static func mirrored(_ p: Fur.Pelt) -> Fur.Pelt {
        var m = p
        m.pos = p.pos.map { [-$0.x, $0.y, $0.z] }
        m.nrm = p.nrm.map { [-$0.x, $0.y, $0.z] }
        for t in stride(from: 0, to: m.idx.count, by: 3) { m.idx.swapAt(t + 1, t + 2) }
        return m
    }

    /// The twisted cord loop the plush hangs from, sewn into the top of the
    /// head. It sits in the y-z plane, through the last chain link.
    static func hangLoop(top: Float, base: Float) -> RawMesh {
        let R: Float = 0.0016
        let cy = top - R
        var path: [V] = []
        for k in 0...6 { path.append([0, base + (cy - base) * Float(k) / 6, R]) }
        for k in 1...14 {
            let a = Float(k) / 14 * .pi
            path.append([0, cy + R * sin(a), R * cos(a)])
        }
        for k in 1...6 { path.append([0, cy - (cy - base) * Float(k) / 6, -R]) }
        // Two strands twisted round each other.
        var length: Float = 0
        var strands: [[V]] = [[], []]
        for i in path.indices {
            if i > 0 { length += simd_distance(path[i], path[i - 1]) }
            let t = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)])
            let u: V = [1, 0, 0], v = simd_cross(t, u)
            let a = length / 0.0026 * 2 * .pi
            for k in 0..<2 {
                let b = a + Float(k) * .pi
                strands[k].append(path[i] + (u * cos(b) + v * sin(b)) * 0.00044)
            }
        }
        return merge(strands.map { Mesh.tubeMesh($0, radius: 0.00052, sides: 6) })
    }

    // MARK: Bunny

    static func makeBunny() -> Plush {
        let shrink: Float = 0.0024
        let headC: V = [0, -0.026, 0.0005]
        let eyes: [V] = [[-0.0098, -0.0245, 0.03], [0.0098, -0.0245, 0.03]]
        let nose: V = [0, -0.0318, 0.03]
        let cheeks: [V] = [[-0.0175, -0.0335, 0.016], [0.0175, -0.0335, 0.016]]
        let pads: [V] = [[-0.015, -0.118, 0.026], [0.015, -0.118, 0.026]]

        func shape(_ p: V) -> Float {
            var head = SDF.ellipsoid(p, headC, [0.0272 - shrink, 0.0236 - shrink, 0.0238 - shrink])
            // Chubby cheeks and a soft brow.
            head = SDF.smin(head, SDF.ellipsoid(p, [0, -0.031, 0.006], [0.0225 - shrink, 0.0155, 0.017]), 0.008)
            var body = SDF.ellipsoid(p, [0, -0.077, -0.002], [0.0245 - shrink, 0.031 - shrink, 0.0215 - shrink])
            body = SDF.smin(body, SDF.ellipsoid(p, [0, -0.098, 0.002], [0.0275 - shrink, 0.0205 - shrink, 0.0235 - shrink]), 0.014)
            body = SDF.smin(body, SDF.ellipsoid(p, [0, -0.05, 0.0], [0.0145, 0.009, 0.0135]), 0.008)
            var d = SDF.smin(head, body, 0.006)
            for sx: Float in [-1, 1] {
                let arm = SDF.capsule(p, [sx * 0.0155, -0.0555, 0.003], [sx * 0.025, -0.08, 0.0125], 0.0064, 0.0058)
                d = SDF.smin(d, arm, 0.003)
                let foot = SDF.ellipsoid(p, [sx * 0.015, -0.117, 0.0115], [0.0094, 0.0068, 0.0138])
                d = SDF.smin(d, foot, 0.0035)
            }
            d = SDF.smin(d, SDF.sphere(p, [0, -0.099, -0.0235], 0.007), 0.0025)
            // Sewn seams: down the middle of the face and round the body's sides.
            let face = exp(-(p.x * p.x) / (0.0011 * 0.0011)) * SDF.smoothstep(-0.004, 0.012, p.z) * SDF.smoothstep(-0.052, -0.046, p.y)
            let side = exp(-((p.z + 0.002) * (p.z + 0.002)) / (0.0012 * 0.0012)) * SDF.smoothstep(-0.05, -0.056, p.y)
            d += 0.0007 * face + 0.0006 * side
            // Stuffing is never perfectly even.
            d += 0.00045 * SDF.noise(p * 95 + [3.1, 7.7, 1.3])
            return d
        }
        let surf = SDF.mesh(from: [-0.042, -0.132, -0.036], to: [0.042, 0.0, 0.034], cell: 0.0012, shape)
        var tint: [V] = [], pile: [Float] = []
        let white: V = [0.93, 0.915, 0.88], pink: V = [0.96, 0.66, 0.69]
        for p in surf.pos {
            var c = white
            var h: Float = 0.75
            for e in eyes {
                let d = simd_distance(p, e - [0, 0, 0.004])
                h *= 0.15 + 0.85 * SDF.smoothstep(0.0035, 0.0065, d)
            }
            h *= 0.3 + 0.7 * SDF.smoothstep(0.003, 0.0058, simd_distance(p, nose))
            for ch in cheeks {
                let w = exp(-simd_distance_squared(p, ch) / (0.0058 * 0.0058))
                c = c + (pink - c) * (w * 0.55)
            }
            for pd in pads {
                let w = SDF.smoothstep(0.0072, 0.0055, simd_distance(p, pd))
                c = c + ([0.95, 0.68, 0.7] - c) * w
                h *= 1 - 0.75 * w
            }
            // Seams part the pile.
            let faceSeam = SDF.smoothstep(-0.004, 0.01, p.z) * SDF.smoothstep(-0.05, -0.044, p.y)
            h *= 1 - 0.55 * faceSeam * (1 - SDF.smoothstep(0.0004, 0.0022, abs(p.x)))
            let sideSeam = SDF.smoothstep(-0.05, -0.056, p.y)
            h *= 1 - 0.5 * sideSeam * (1 - SDF.smoothstep(0.0004, 0.0024, abs(p.z + 0.002)))
            // The tail is extra fluffy.
            if simd_distance(p, [0, -0.099, -0.0235]) < 0.0095 { h = 0.99 }
            tint.append(c)
            pile.append(h)
        }
        let style = Fur.Style(length: 0.0042, fibre: 0.00075, comb: [0, -1, 0.2], lean: 0.45, root: 0.55, sheen: 0.5, thickness: 0.5)
        let body = Fur.Shells(Fur.Pelt(pos: surf.pos, nrm: surf.nrm, tint: tint.map(linear), pile: pile, idx: surf.idx), shells: 10)

        // Long floppy ears: two layers of fabric, curved and cupped.
        func ear(_ p: V) -> Float {
            var q = p
            q.z -= 3.2 * p.y * p.y
            q.z += 9 * p.x * p.x
            let taper = 0.72 + 0.28 * SDF.smoothstep(-0.002, -0.022, p.y)
            q.x /= taper
            var d = SDF.ellipsoid(q, [0, -0.027, 0], [0.0102, 0.027, 0.0018]) * min(taper, 1)
            d += 0.0002 * SDF.noise(p * 140)
            return d
        }
        let es = SDF.mesh(from: [-0.016, -0.06, -0.008], to: [0.016, 0.004, 0.014], cell: 0.00062, ear)
        var etint: [V] = [], epile: [Float] = []
        for (p, n) in zip(es.pos, es.nrm) {
            let inner = SDF.smoothstep(-0.25, 0.4, n.z) * SDF.smoothstep(0.0098, 0.006, abs(p.x) / (0.72 + 0.28 * SDF.smoothstep(-0.002, -0.022, p.y)))
                * SDF.smoothstep(-0.003, -0.01, p.y) * SDF.smoothstep(-0.053, -0.046, p.y)
            etint.append(white + ([0.96, 0.72, 0.74] - white) * inner)
            epile.append(0.62 - 0.3 * inner)
        }
        let earPelt = Fur.Pelt(pos: es.pos, nrm: es.nrm, tint: etint.map(linear), pile: epile, idx: es.idx)
        let earStyle = Fur.Style(length: 0.0036, fibre: 0.00072, comb: [0, -1, 0], lean: 0.5, root: 0.62, sheen: 0.5, thickness: 0.5)
        var ears: [Ear] = []
        for sx: Float in [-1, 1] {
            let m = simd_float4x4(translation: [sx * 0.0155, -0.0085, -0.003]) * simd_float4x4(simd_quatf(angle: sx * 1.02, axis: [0, 0, 1]))
                * simd_float4x4(simd_quatf(angle: -0.25, axis: [1, 0, 0]))
            ears.append(Ear(shells: Fur.Shells(sx < 0 ? mirrored(earPelt) : earPelt, shells: 8), style: earStyle, transform: m))
        }

        // Embroidered features, sunk a touch into the pile.
        let dark: SIMD3<Float> = [0.05, 0.035, 0.035], rose: SIMD3<Float> = [0.78, 0.38, 0.45]
        var eyeMeshes: [RawMesh] = []
        for e in eyes {
            eyeMeshes.append(satin(center: e, radii: [0.0026, 0.0034], spacing: 0.00048, thread: 0.00027, shape))
        }
        let noseMesh = satin(center: nose, radii: [0.0032, 0.0021], shape: { y in 0.2 + 0.8 * (y + 1) / 2 },
                             spacing: 0.00045, thread: 0.00026, shape)
        let m0: V = [0, -0.0334, 0.03], m1: V = [0, -0.0362, 0.03]
        let mouth = merge([stitch(m0, m1, thread: 0.00022, shape),
                           stitch(m1, [-0.0026, -0.0381, 0.03], thread: 0.00022, shape),
                           stitch(m1, [0.0026, -0.0381, 0.03], thread: 0.00022, shape)])
        return Plush(body: body, style: style, ears: ears,
                     threads: [Thread(mesh: merge(eyeMeshes), color: dark), Thread(mesh: merge([noseMesh, mouth]), color: rose)],
                     safetyEyes: [], loop: hangLoop(top: 0.0046, base: -0.0045), loopColor: [0.95, 0.93, 0.88])
    }

    // MARK: Bear

    static func makeBear() -> Plush {
        let shrink: Float = 0.0026
        let headC: V = [0, -0.028, 0]
        let muzzleC: V = [0, -0.0365, 0.0185]
        let eyes: [V] = [[-0.0108, -0.0215, 0.03], [0.0108, -0.0215, 0.03]]
        let nose: V = [0, -0.0318, 0.04]
        let earC: [V] = [[-0.0205, -0.0085, -0.002], [0.0205, -0.0085, -0.002]]
        let pads: [V] = [[-0.014, -0.114, 0.026], [0.014, -0.114, 0.026]]

        func shape(_ p: V) -> Float {
            var head = SDF.ellipsoid(p, headC, [0.0285 - shrink, 0.025 - shrink, 0.0252 - shrink])
            head = SDF.smin(head, SDF.ellipsoid(p, muzzleC, [0.0128, 0.0092, 0.0095]), 0.006)
            for c in earC {
                var ear = SDF.ellipsoid(p, c, [0.0088, 0.0086, 0.0042])
                ear = SDF.smax(ear, -SDF.sphere(p, c + [0, -0.0012, 0.0062], 0.0058), 0.0016)
                head = SDF.smin(head, ear, 0.0028)
            }
            var body = SDF.ellipsoid(p, [0, -0.079, -0.002], [0.0275 - shrink, 0.031 - shrink, 0.0245 - shrink])
            body = SDF.smin(body, SDF.ellipsoid(p, [0, -0.095, 0.0], [0.0285 - shrink, 0.02, 0.0245 - shrink]), 0.012)
            body = SDF.smin(body, SDF.ellipsoid(p, [0, -0.051, 0.0], [0.016, 0.009, 0.015]), 0.008)
            var d = SDF.smin(head, body, 0.006)
            for sx: Float in [-1, 1] {
                let arm = SDF.capsule(p, [sx * 0.018, -0.057, 0.004], [sx * 0.0285, -0.084, 0.0125], 0.0075, 0.007)
                d = SDF.smin(d, arm, 0.0025)
                let leg = SDF.ellipsoid(p, [sx * 0.014, -0.1125, 0.0095], [0.0108, 0.0088, 0.0148])
                d = SDF.smin(d, leg, 0.0035)
            }
            // Centre seam down the head gusset, the muzzle and the tummy.
            let seam = exp(-(p.x * p.x) / (0.0011 * 0.0011)) * SDF.smoothstep(-0.004, 0.012, p.z)
            let onMuzzle = SDF.smoothstep(-0.031, -0.036, p.y) * SDF.smoothstep(-0.05, -0.045, p.y)
            d += 0.0007 * seam * (1 - onMuzzle)
            let side = exp(-((p.z + 0.002) * (p.z + 0.002)) / (0.0012 * 0.0012)) * SDF.smoothstep(-0.05, -0.056, p.y)
            d += 0.0006 * side
            d += 0.0005 * SDF.noise(p * 90 + [5.1, 2.7, 9.3])
            return d
        }
        let surf = SDF.mesh(from: [-0.044, -0.128, -0.036], to: [0.044, 0.003, 0.034], cell: 0.0012, shape)
        let brown: V = [0.6, 0.42, 0.27], cream: V = [0.9, 0.8, 0.66]
        var tint: [V] = [], pile: [Float] = []
        for (p, n) in zip(surf.pos, surf.nrm) {
            var c = brown, h: Float = 0.8
            // Lighter, shorter muzzle.
            let mz = SDF.smoothstep(0.0028, 0.0005, SDF.ellipsoid(p, muzzleC + [0, 0, 0.0015], [0.0128, 0.0092, 0.0095]))
            c = c + (cream - c) * mz
            h *= 1 - 0.55 * mz
            for ec in earC {
                let inner = SDF.smoothstep(0.009, 0.0055, simd_distance(p, ec)) * SDF.smoothstep(0.1, 0.6, n.z)
                c = c + (cream - c) * inner
                h *= 1 - 0.5 * inner
            }
            for pd in pads {
                let w = SDF.smoothstep(0.0078, 0.006, simd_distance(p, pd))
                c = c + (cream - c) * w
                h *= 1 - 0.7 * w
            }
            for e in eyes {
                h *= 0.25 + 0.75 * SDF.smoothstep(0.0034, 0.006, simd_distance(p, e - [0, 0, 0.005]))
            }
            let seamZone = SDF.smoothstep(-0.004, 0.01, p.z)
            h *= 1 - 0.5 * seamZone * (1 - SDF.smoothstep(0.0004, 0.0022, abs(p.x)))
            let sideSeam = SDF.smoothstep(-0.05, -0.056, p.y)
            h *= 1 - 0.5 * sideSeam * (1 - SDF.smoothstep(0.0004, 0.0024, abs(p.z + 0.002)))
            tint.append(c)
            pile.append(h)
        }
        let style = Fur.Style(length: 0.0046, fibre: 0.00075, comb: [0, -1, 0.15], lean: 0.45, root: 0.5, sheen: 0.45, thickness: 0.5)
        let body = Fur.Shells(Fur.Pelt(pos: surf.pos, nrm: surf.nrm, tint: tint.map(linear), pile: pile, idx: surf.idx), shells: 10)

        var safety: [(V, V)] = []
        for e in eyes { safety.append(SDF.project(e, shape)) }
        let dark: SIMD3<Float> = [0.09, 0.055, 0.045]
        let noseMesh = satin(center: nose, radii: [0.0042, 0.0028], shape: { y in 0.35 + 0.65 * sqrt(max(0, 1 - y * y)) * (0.6 + 0.4 * (y + 1) / 2) },
                             spacing: 0.0005, thread: 0.00028, shape)
        let (nb, _) = SDF.project(nose + [0, -0.003, 0], shape)
        let m1: V = nb + [0, -0.0034, 0.004]
        let mouth = merge([stitch(nb, m1, thread: 0.00025, shape),
                           stitch(m1, m1 + [-0.0034, -0.0018, 0], thread: 0.00025, shape),
                           stitch(m1, m1 + [0.0034, -0.0018, 0], thread: 0.00025, shape)])

        // A satin bow under the chin.
        let (chest, cn) = SDF.project([0, -0.054, 0.04], shape)
        let bc = chest + cn * 0.0048
        var bow: [RawMesh] = []
        for sx: Float in [-1, 1] {
            // Each loop: out from the knot, round, and back behind itself.
            var path: [V] = [], across: [V] = [], width: [Float] = []
            for k in 0...28 {
                let a = Float(k) / 28 * 2 * .pi
                let x = sx * (0.0062 - 0.0062 * cos(a)) * 0.95
                let z = 0.0022 * sin(a)
                let y = 0.0012 * sin(a) * sx
                path.append(bc + [x, y, z])
                across.append([0.18 * sx * sin(a), 1, 0])
                width.append(0.0028 + 0.0042 * sin(a / 2))
            }
            bow.append(ribbon(path, across: across, width: width, thickness: 0.0004))
            // A tail hanging from the knot.
            var tail: [V] = [], tw: [Float] = []
            for k in 0...10 {
                let t = Float(k) / 10
                tail.append(bc + [sx * (0.001 + 0.0048 * t), -0.001 - 0.0085 * t, -0.0006 + 0.0012 * t])
                tw.append(0.0028 + 0.0012 * t)
            }
            bow.append(ribbon(tail, across: tail.map { _ in [1, -sx * 0.5, 0] }, width: tw, thickness: 0.00045))
        }
        // The knot.
        var knot: [V] = []
        for k in 0...16 {
            let a = Float(k) / 16 * 2 * .pi
            knot.append(bc + [0.0021 * sin(a), 0, 0.0016 * cos(a) + 0.0006])
        }
        bow.append(ribbon(knot, across: knot.map { _ in [0, 1, 0] }, width: knot.map { _ in 0.0034 }, thickness: 0.0005))

        return Plush(body: body, style: style, ears: [],
                     threads: [Thread(mesh: merge([noseMesh, mouth]), color: dark)],
                     safetyEyes: safety, loop: hangLoop(top: 0.0046, base: -0.005), loopColor: [0.55, 0.38, 0.25],
                     bow: merge(bow), bowColor: [0.93, 0.6, 0.66])
    }

    // MARK: Cherries

    struct Cherries {
        var cherry: RawMesh
        var cherries: [simd_float4x4]
        var stems: SCNGeometry
        var leaf: RawMesh
        var leafTransform: simd_float4x4
        var cap: RawMesh
    }

    static func makeCherries() -> Cherries {
        // A cherry: broad shoulders, a dimple at the stem, a faint suture.
        let R: Float = 0.0185
        func cherry(_ p: V) -> Float {
            var d = SDF.ellipsoid(p, [0, -0.0015, 0], [R * 1.02, R * 0.92, R * 0.97])
            for sx: Float in [-1, 1] {
                d = SDF.smin(d, SDF.sphere(p, [sx * 0.0068, 0.0026, 0], R * 0.78), 0.008)
            }
            // A slightly pointed bottom, for the heart shape.
            d = SDF.smin(d, SDF.ellipsoid(p, [0, -0.0062, 0.0], [R * 0.62, R * 0.8, R * 0.7]), 0.009)
            d = SDF.smax(d, -SDF.sphere(p, [0, R * 0.92 + 0.0042, 0], 0.0072), 0.004)
            let suture = exp(-(p.x * p.x) / (0.0016 * 0.0016)) * SDF.smoothstep(0.0, 0.012, p.z)
            d += 0.00028 * suture
            return d
        }
        let cs = SDF.mesh(from: [-0.026, -0.026, -0.024], to: [0.026, 0.024, 0.024], cell: 0.0006, cherry)
        let (dimple, _) = SDF.project([0, 0.03, 0], cherry)

        var transforms: [simd_float4x4] = []
        var stemPaths: [[V]] = []
        let top: V = [0, 0.0015, 0]
        for (sx, drop, z) in [(Float(-1), Float(0.062), Float(0.004)), (1, 0.073, -0.004)] {
            let c: V = [sx * 0.0175, -drop, z]
            let tilt = simd_quatf(angle: -sx * 0.22, axis: [0, 0, 1]) * simd_quatf(angle: sx * 0.6, axis: [0, 1, 0])
            transforms.append(simd_float4x4(translation: c) * simd_float4x4(tilt))
            let end = c + tilt.act(dimple + [0, 0.0006, 0])
            var path: [V] = []
            let ctrl: V = [sx * 0.004, -0.02, z * 0.4]
            for k in 0...24 {
                let t = Float(k) / 24
                let a = top + (ctrl - top) * t, b = ctrl + (end - ctrl) * t
                path.append(a + (b - a) * t)
            }
            stemPaths.append(path)
        }
        // Stems: thin, tapering, green in the middle and woody at the ends.
        var pos: [V] = [], nrm: [V] = [], col: [SIMD4<Float>] = [], idx: [UInt32] = []
        for path in stemPaths {
            let m = Mesh.tubeMesh(path, radius: 1, sides: 12)
            let o = UInt32(pos.count)
            let ring = 13
            for i in m.pos.indices {
                let r = i / ring
                let t = Float(r) / Float(path.count - 1)
                let radius: Float = 0.0019 - 0.0007 * t + 0.0003 * SDF.smoothstep(0.9, 1, t)
                pos.append(path[r] + m.nrm[i] * radius)
                nrm.append(m.nrm[i])
                let wood: SIMD3<Float> = [0.36, 0.25, 0.13], green: SIMD3<Float> = [0.34, 0.45, 0.16]
                let w = max(SDF.smoothstep(0.25, 0.0, t), SDF.smoothstep(0.82, 1.0, t))
                let c3 = green + (wood - green) * w
                col.append(SIMD4(linear(c3), 1))
            }
            idx += m.elements[0].map { $0 + o }
        }
        let stems = coloured(pos, nrm, col, idx)

        // An enamel leaf with a sunk midrib and veins.
        let L: Float = 0.024, W: Float = 0.0058
        func leaf(_ p: V) -> Float {
            let u = p.x / L
            let half = W * pow(max(0, sin(min(max(u, 0), 1) * .pi)), 0.75) * (1 - 0.25 * u)
            var q = p
            q.z -= 18 * p.y * p.y * 0.5 - 6 * p.x * p.x
            let outline = max(abs(p.y) - half, max(-p.x, p.x - L))
            let th = 0.0009 * (1 - 0.6 * u)
            var d = SDF.smax(outline, abs(q.z) - th, 0.0008)
            let rib = exp(-(p.y * p.y) / (0.00055 * 0.00055)) * (q.z > 0 ? 1 : 0)
            var veins: Float = 0
            for k in 1...4 {
                let x0 = Float(k) * 0.0045
                let dv = abs(p.x - x0 - abs(p.y) * 1.3)
                veins = max(veins, exp(-(dv * dv) / (0.0004 * 0.0004)) * SDF.smoothstep(0.0003, 0.001, abs(p.y)))
            }
            d += 0.0003 * rib + 0.00014 * veins * (q.z > 0 ? 1 : 0)
            return d
        }
        let ls = SDF.mesh(from: [-0.002, -0.009, -0.004], to: [0.027, 0.009, 0.005], cell: 0.00028, leaf)
        let leafT = simd_float4x4(translation: [0.0018, -0.004, 0.0035])
            * simd_float4x4(simd_quatf(angle: -0.5, axis: [0, 0, 1])) * simd_float4x4(simd_quatf(angle: 0.35, axis: [1, 0, 0]))

        // Gold cap gathering the stems.
        func capF(_ p: V) -> Float {
            SDF.smin(SDF.capsule(p, [0, -0.0025, 0], [0, 0.0028, 0], 0.0028, 0.0021), SDF.sphere(p, [0, 0.0042, 0], 0.0013), 0.001)
        }
        let cap = SDF.mesh(from: [-0.005, -0.007, -0.005], to: [0.005, 0.007, 0.005], cell: 0.0003, capF)
        return Cherries(cherry: raw(cs), cherries: transforms, stems: stems, leaf: raw(ls), leafTransform: leafT, cap: raw(cap))
    }

    static func coloured(_ pos: [V], _ nrm: [V], _ col: [SIMD4<Float>], _ idx: [UInt32]) -> SCNGeometry {
        let s3 = MemoryLayout<V>.stride
        return SCNGeometry(sources: [
            SCNGeometrySource(data: pos.withUnsafeBytes { Data($0) }, semantic: .vertex, vectorCount: pos.count,
                              usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: s3),
            SCNGeometrySource(data: nrm.withUnsafeBytes { Data($0) }, semantic: .normal, vectorCount: nrm.count,
                              usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: s3),
            SCNGeometrySource(data: col.withUnsafeBytes { Data($0) }, semantic: .color, vectorCount: col.count,
                              usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0,
                              dataStride: MemoryLayout<SIMD4<Float>>.stride),
        ], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }

    // MARK: Flower

    struct Flower { var metal: RawMesh; var enamel: RawMesh; var bail: Float }

    static func makeFlower() -> Flower {
        let r: Float = 0.042
        let petalR = r * 0.44, petalD = r - petalR
        // 2D outline: five round petals, one pointing up, with soft notches.
        func outline(_ x: Float, _ y: Float) -> Float {
            var d = sqrt(x * x + y * y) - r * 0.45
            for k in 0..<5 {
                let a = Float(k) * 2 * .pi / 5
                let cx = petalD * sin(a), cy = petalD * cos(a)
                d = SDF.smin(d, sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy)) - petalR, r * 0.06)
            }
            return d
        }
        // Distance to the metal ridges between petals.
        func ridges(_ x: Float, _ y: Float) -> Float {
            var d = Float.greatestFiniteMagnitude
            for k in 0..<5 {
                let a = (Float(k) + 0.5) * 2 * .pi / 5
                let dx = sin(a), dy = cos(a)
                let t = max(0, x * dx + y * dy)
                d = min(d, sqrt((x - dx * t) * (x - dx * t) + (y - dy * t) * (y - dy * t)))
            }
            return d
        }
        let back: Float = -0.0022, top: Float = 0.0016
        let rim: Float = 0.0032, depth: Float = 0.0013, bevel: Float = 0.0009
        let hubR = r * 0.2
        func cell(_ x: Float, _ y: Float) -> Float {
            // Enamel cell: inside the rim, off the ridges, outside the hub.
            let a = outline(x, y) + rim
            let b = 0.0014 - ridges(x, y)
            let c = hubR + 0.0008 - sqrt(x * x + y * y)
            return SDF.smax(SDF.smax(a, b, 0.0012), c, 0.0008)
        }
        func slab(_ d2: Float, _ z: Float, _ lo: Float, _ hi: Float, _ round: Float) -> Float {
            let mid = (lo + hi) / 2, h = (hi - lo) / 2
            let wx = d2 + round, wy = abs(z - mid) - h + round
            return min(max(wx, wy), 0) + simd_length(SIMD2(max(wx, 0), max(wy, 0))) - round
        }
        func metalF(_ p: V) -> Float {
            var d = slab(outline(p.x, p.y), p.z, back, top, bevel)
            // Recess the enamel cells.
            let pocket = slab(cell(p.x, p.y), p.z, top - depth, top + 0.004, 0.0004)
            d = SDF.smax(d, -pocket, 0.0005)
            // Domed centre.
            let hub = SDF.ellipsoid(p, [0, 0, top - 0.0004], [hubR, hubR, 0.0026])
            d = SDF.smin(d, hub, 0.0006)
            // Cast bail at the top petal's tip.
            let bailC: V = [0, r + 0.0012, (back + top) / 2]
            let ring = simd_length(SIMD2(simd_length(SIMD2(p.x - bailC.x, p.y - bailC.y)) - 0.0021, p.z - bailC.z)) - 0.0009
            d = SDF.smin(d, ring, 0.0008)
            return d
        }
        func enamelF(_ p: V) -> Float {
            let c = cell(p.x, p.y)
            let surface = top - 0.00045 + 0.0008 * SDF.smoothstep(0, 0.007, -c)
            return max(c - 0.0003, max(p.z - surface, top - depth - 0.0003 - p.z))
        }
        let lo: V = [-r - 0.002, -r - 0.002, back - 0.0015], hi: V = [r + 0.002, r + 0.006, top + 0.003]
        let metal = SDF.mesh(from: lo, to: hi, cell: 0.00042, metalF)
        let enamel = SDF.mesh(from: lo, to: [hi.x, r + 0.001, top + 0.0015], cell: 0.00042, enamelF)
        return Flower(metal: raw(metal), enamel: raw(enamel), bail: r + 0.0012 + 0.0021 + 0.0005)
    }

    // MARK: Pompom

    struct Pom { var shells: Fur.Shells; var style: Fur.Style }

    static func makePom() -> Pom {
        let c: V = [0, -0.043, 0]
        func ball(_ p: V) -> Float {
            var d = SDF.sphere(p, c, 0.0295)
            d += 0.0022 * SDF.noise((p - c) * 60 + [1.3, 4.2, 8.8])
            return d
        }
        let s = SDF.mesh(from: c - 0.036, to: c + 0.036, cell: 0.0014, ball)
        var tint: [V] = [], pile: [Float] = [], nrm: [V] = []
        for (p, n) in zip(s.pos, s.nrm) {
            let q = (p - c) * 75
            tint.append(SIMD3(repeating: 0.93 + 0.07 * SDF.noise(q * 2)))
            pile.append(0.62 + 0.37 * SDF.noise(q * 1.3 + [7, 3, 1]))
            // Hairs fall in soft clumps rather than straight out.
            let w = q * 1.6
            let swirl = V(SDF.noise(w + [11, 0, 0]), SDF.noise(w + [0, 13, 0]), SDF.noise(w + [0, 0, 17]))
            nrm.append(simd_normalize(n + swirl * 0.35))
        }
        let style = Fur.Style(length: 0.022, fibre: 0.0011, comb: [0, -1, 0], lean: 0.35, root: 0.55, sheen: 0.4, thickness: 0.46)
        return Pom(shells: Fur.Shells(Fur.Pelt(pos: s.pos, nrm: nrm, tint: tint, pile: pile, idx: s.idx), shells: 22), style: style)
    }
}

/// Vertex colours are linear; the palette here is written in sRGB.
@inline(__always) func linear(_ c: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2))
}

extension simd_float4x4 {
    init(translation t: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.3 = SIMD4(t, 1)
    }
}
#else
@MainActor
enum CharmBuilder {
    static func make(_ charm: Charm, metal: SCNMaterial, fur: SCNMaterial) -> SCNNode? { nil }
}
#endif
