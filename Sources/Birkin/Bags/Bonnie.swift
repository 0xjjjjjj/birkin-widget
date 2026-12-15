import SceneKit
import simd

/// Bonnie small handbag (26 × 17 × 10 cm), in soft glossy calf.
///
/// Anatomy, as on the real bag:
/// - Body: a soft, slouchy pouch. Front and back panels run nearly upright,
///   then dome over into a zipped top; the gussets belly out low and are
///   gathered by a drawstring knotted on each side.
/// - Laces: from each knot two thin leather laces hang well past the base,
///   with knotted tips.
/// - Belt: a slim strap circles the bag just under the zip, held by
///   keepers, with two metal buckles on the front.
/// - Handle: one flat strap with painted edges, an 18 cm drop, looped
///   through a metal ring at each end; each ring hangs from a leather tab
///   sewn into the top of the gusset.
/// - Front and back: a stitched centre seam and curved overlay pieces at the
///   lower corners. Piped top edges and base.
///
/// Opening slides the zip pull along and the lips part into an almond mouth.
final class Bonnie: BagDesign {
    let hangTop: Float = BonnieShape.handleTop
    /// The left handle ring, at the top corner.
    var charmMount: CharmMount { CharmMount(position: [-BonnieShape.ringX + 0.03, BonnieShape.ringY - BonnieShape.ringR, 0.07], side: 0, lean: 0.5) }
    let displayScale: Float = 1.18
    let mouthY: Float = 0.47
    let dropStartY: Float = 1.25

    private var blended: [BlendedMesh] = []
    /// Hinged about the axis through both rings, so the handle flops forward.
    private let handleHinge = SCNNode()
    private var laces: [(knot: SCNNode, pivot: SCNNode, side: Float, rest: SIMD3<Float>, full: SIMD3<Float>)] = []
    private let slider = SCNNode()
    private let pullTab = SCNNode()

    typealias S = BonnieShape

    func build(_ kit: BagKit) {
        // Body.
        let body = BlendedMesh(S.body(S.closed), S.body(S.opened), full: S.body(S.stuffed),
                               materials: [kit.leather, kit.interior])
        kit.root.addChildNode(body.node)
        blended.append(body)

        // Everything that lies on the body follows it as it opens or fills.
        let parts = [S.details(S.closed), S.details(S.opened), S.details(S.stuffed)]
        let materials: [String: [SCNMaterial]] = [
            "strap": [kit.trim, kit.edge], "edge": [kit.edge], "metal": [kit.metal],
            "thread": [kit.thread], "tape": [kit.interior], "roll": [kit.trim],
        ]
        for key in parts[0].keys.sorted() {
            guard let a = parts[0][key], let b = parts[1][key], let c = parts[2][key], !a.pos.isEmpty else { continue }
            let mesh = BlendedMesh(a, b, full: c, materials: materials[key] ?? [kit.trim])
            kit.root.addChildNode(mesh.node)
            blended.append(mesh)
        }

        buildHandle(kit)
        buildLaces(kit)
        buildZipPull(kit)
    }

    func pose(_ pose: BagPose) {
        for mesh in blended { mesh.set(pose.open, full: pose.full) }
        handleHinge.simdEulerAngles = [pose.frontHandleTilt, 0, 0]

        for lace in laces {
            lace.knot.simdPosition = lace.rest + (lace.full - lace.rest) * pose.full
            let pendulum = lace.side < 0 ? pose.lockAngle : pose.clocheAngle
            let lift = lace.side < 0 ? pose.lockLift : pose.clocheLift
            // Laces swing freely outward, but can't swing in through the gusset.
            var outward = lace.side * (pendulum - pose.roll) + lift
            if outward < 0 { outward = -0.08 * tanh(-outward / 0.08) }
            lace.pivot.simdOrientation = simd_quatf(angle: lace.side * outward, axis: [0, 0, 1])
        }

        // The pull runs from one end of the zip to the other; at the far end
        // its tab droops over the top of the gusset.
        let travel = smoothstep(0, 0.85, pose.open)
        slider.simdPosition = S.sliderClosed + (S.sliderOpen - S.sliderClosed) * travel
        pullTab.simdEulerAngles = [0, 0, -1.05 * smoothstep(0.75, 1, pose.open)]
    }

    // MARK: - Handle

    private func buildHandle(_ kit: BagKit) {
        let ringCentre = SIMD3<Float>(0, S.ringY, 0)
        handleHinge.simdPosition = ringCentre
        kit.root.addChildNode(handleHinge)
        let inner = SCNNode()
        inner.simdPosition = -ringCentre
        handleHinge.addChildNode(inner)

        let (path, outs, widths) = S.handlePath()
        let strap = S.strap(path, outs: outs, widths: widths, thickness: S.handleT)
        let node = SCNNode(geometry: strap.geometry())
        node.geometry?.materials = [kit.handleLeather, kit.edge]
        inner.addChildNode(node)

        // Rings, and the tabs they hang from (sewn into the top of each gusset).
        var metal: [RawMesh] = [], tabs: [RawMesh] = []
        for sx: Float in [-1, 1] {
            let c = SIMD3<Float>(sx * S.ringX, S.ringY, 0)
            let circle: [SIMD3<Float>] = (0...48).map { i in
                let a = Float(i) / 48 * 2 * .pi
                return c + SIMD3(0, S.ringR * cos(a), S.ringR * sin(a))
            }
            metal.append(S.tube(circle, radii: Array(repeating: S.ringPipe, count: circle.count), sides: 12))
            let (tp, to) = S.tabPath(side: sx)
            tabs.append(S.strap(tp, outs: to, widths: Array(repeating: 0.03, count: tp.count), thickness: 0.006))
            // Two stitched rows hold the tab to the gusset.
            var row: [SIMD3<Float>] = [], rn: [SIMD3<Float>] = []
            for dz: Float in [-0.0095, 0.0095] {
                row = [S.deform([sx * (S.gussetX(S.H - 0.04) + 0.0066), S.H - 0.04, dz], S.closed),
                       S.deform([sx * (S.gussetX(S.H - 0.012) + 0.0066), S.H - 0.012, dz], S.closed)]
                rn = [[sx, 0, 0], [sx, 0, 0]]
                tabs.append(S.recolour(Mesh.stitchesMesh(along: row, normals: rn, spacing: 0.009, length: 0.0065,
                                                         width: 0.0028, height: 0.002), elements: 2, into: 0))
            }
        }
        let rings = SCNNode(geometry: S.merge(metal).geometry())
        rings.geometry?.materials = [kit.metal]
        kit.root.addChildNode(rings)
        // Tabs: leather faces + painted edges; the stitches were merged in on
        // the face element, so give them their own node instead.
        let tabGeometry = S.merge(tabs.filter { $0.elements.count == 2 && !$0.elements[1].isEmpty }).geometry()
        tabGeometry.materials = [kit.trim, kit.edge]
        kit.root.addChildNode(SCNNode(geometry: tabGeometry))
        let tabStitches = S.merge(tabs.filter { $0.elements[1].isEmpty }.map { RawMesh(pos: $0.pos, nrm: $0.nrm, uv: $0.uv, elements: [$0.elements[0]]) })
        let tabStitchNode = SCNNode(geometry: tabStitches.geometry())
        tabStitchNode.geometry?.materials = [kit.thread]
        kit.root.addChildNode(tabStitchNode)
    }

    // MARK: - Laces

    private func buildLaces(_ kit: BagKit) {
        for sx: Float in [-1, 1] {
            let rest = S.knotPoint(side: sx, S.closed)
            let full = S.knotPoint(side: sx, S.stuffed)
            let knot = SCNNode()
            knot.simdPosition = rest
            kit.root.addChildNode(knot)

            // The knot: a lumpy overhand of lace sitting on the gusset.
            var path: [SIMD3<Float>] = []
            for i in 0...120 {
                let t = Float(i) / 120 * 2 * .pi
                let k = SIMD3<Float>(sin(t) + 2 * sin(2 * t), cos(t) - 2 * cos(2 * t), -sin(3 * t))
                // Trefoil drawn in the plane of the gusset, its depth outward.
                path.append(SIMD3(sx * (0.006 * k.z + 0.008), 0.0058 * k.y, 0.0058 * k.x))
            }
            let knotMesh = S.tube(path, radii: Array(repeating: 0.0062, count: path.count), sides: 12)
            let knotNode = SCNNode(geometry: knotMesh.geometry())
            knotNode.geometry?.materials = [kit.trim]
            knot.addChildNode(knotNode)

            let pivot = SCNNode()
            pivot.simdPosition = [sx * 0.012, -0.012, 0]
            knot.addChildNode(pivot)
            // Two laces, one flaring out more than the other, each ending in a
            // little knot and a cut tip.
            let specs: [(len: Float, flare: Float, drift: Float, z: Float)] = [
                (0.48, 0.055, 0.3, 0.008), (0.43, 0.04, 0.13, -0.01),
            ]
            var meshes: [RawMesh] = [], knots: [RawMesh] = []
            for spec in specs {
                var p: [SIMD3<Float>] = [], w: [Float] = []
                let count = 70
                for i in 0...count {
                    let u = Float(i) / Float(count)
                    let s = u * spec.len
                    let x = spec.flare * (1 - exp(-s / 0.07)) + spec.drift * s * s / spec.len
                    p.append([sx * x, -s, spec.z * (1 + 0.6 * u)])
                    // Cut to a point at the tip.
                    w.append(0.014 * (u > 0.97 ? max(0.15, 1 - (u - 0.97) / 0.03) : 1))
                }
                // Flat lace, its face turned out from the bag, with a slight twist.
                var outs: [SIMD3<Float>] = []
                for i in p.indices {
                    let t = simd_normalize(p[min(p.count - 1, i + 1)] - p[max(0, i - 1)])
                    let twist = 0.7 * sin(Float(i) / Float(count) * 3.4 + spec.z * 200)
                    let want = SIMD3<Float>(sx * cos(twist), 0, sin(twist))
                    outs.append(simd_normalize(want - simd_dot(want, t) * t))
                }
                meshes.append(S.strap(p, outs: outs, widths: w, thickness: 0.0042))
                // A knot tied a little above the tip.
                let k = Int(Float(count) * 0.93)
                let knotPath = Array(p[(k - 2)...(k + 2)])
                knots.append(S.tube(knotPath, radii: [0.0045, 0.0085, 0.0095, 0.0085, 0.0045], sides: 10))
            }
            let knotTips = SCNNode(geometry: S.merge(knots).geometry())
            knotTips.geometry?.materials = [kit.trim]
            pivot.addChildNode(knotTips)
            let laceNode = SCNNode(geometry: S.merge(meshes).geometry())
            laceNode.geometry?.materials = [kit.trim, kit.edge]
            pivot.addChildNode(laceNode)
            laces.append((knot, pivot, sx, rest, full))
        }
    }

    // MARK: - Zip pull

    private func buildZipPull(_ kit: BagKit) {
        kit.root.addChildNode(slider)
        slider.simdPosition = S.sliderClosed
        // Slider body.
        let body = S.box([0, 0.002, 0], axes: [[1, 0, 0], [0, 1, 0], [0, 0, 1]], half: [0.013, 0.0042, 0.0085], round: true)
        let bodyNode = SCNNode(geometry: body.geometry())
        bodyNode.geometry?.materials = [kit.metal]
        slider.addChildNode(bodyNode)
        // A small ring, then a leather pull tab lying along the zip.
        pullTab.simdPosition = [0.012, 0.0055, 0]
        slider.addChildNode(pullTab)
        let loop: [SIMD3<Float>] = (0...24).map { i in
            let a = Float(i) / 24 * 2 * .pi
            return [0.006 + 0.006 * cos(a), 0, 0.0045 * sin(a)]
        }
        let loopNode = SCNNode(geometry: S.tube(loop, radii: Array(repeating: 0.0016, count: loop.count), sides: 8).geometry())
        loopNode.geometry?.materials = [kit.metal]
        pullTab.addChildNode(loopNode)
        var p: [SIMD3<Float>] = [], o: [SIMD3<Float>] = [], w: [Float] = []
        for i in 0...16 {
            let u = Float(i) / 16
            p.append([0.009 + 0.046 * u, 0.0008, 0])
            o.append([0, 1, 0])
            // Rounded tip.
            w.append(0.019 * (u > 0.85 ? sqrt(max(0.05, 1 - pow((u - 0.85) / 0.15, 2))) : 1))
        }
        let tab = S.strap(p, outs: o, widths: w, thickness: 0.005)
        let tabNode = SCNNode(geometry: tab.geometry())
        tabNode.geometry?.materials = [kit.trim, kit.edge]
        pullTab.addChildNode(tabNode)
    }
}

/// The Bonnie's shape and the geometry built from it. Plain functions of the
/// opening/fullness, so closed, open and full meshes share topology.
enum BonnieShape {
    struct State { var open: Float = 0; var full: Float = 0 }
    static let closed = State(), opened = State(open: 1), stuffed = State(full: 1)

    /// 17 cm high, 26 wide, 10 deep (1 unit = 30 cm).
    static let H: Float = 0.567
    static let beltY: Float = 0.567 - 0.086
    static let knotY: Float = 0.37
    static let inset: Float = 0.012
    static let segments = 320

    // Belt.
    static let beltW: Float = 0.036
    static let beltT: Float = 0.0062
    // Handle and rings.
    static let handleTop: Float = 1.17
    static let handleT: Float = 0.009
    static let ringX: Float = 0.404
    static let ringY: Float = 0.567 + 0.026
    static let ringR: Float = 0.026
    static let ringPipe: Float = 0.0045

    static let zipHalf: Float = 0.385
    static let sliderClosed = SIMD3<Float>(-0.355, 0.567 + 0.0085, 0)
    static let sliderOpen = SIMD3<Float>(0.384, 0.567 + 0.0085, 0)

    // MARK: Shape

    /// Cross-section at height y.
    static func section(_ y: Float, _ s: State) -> Mesh.Section {
        let t = min(1, max(0, y / H))
        // Rounded base edge.
        let r: Float = 0.036
        let shrink: Float = y < r ? r - sqrt(max(0, r * r - (r - y) * (r - y))) : 0
        // Domed top: the panels run up nearly upright, then roll over into the zip.
        let f = min(1, max(0, (t - 0.3) / 0.7))
        let dMax: Float = 0.322, dTop: Float = 0.07
        var d = dTop + (dMax - dTop) * pow(max(0, 1 - f * f), 0.7)
        // Soft leather slumps: widest a third of the way up, narrower at the zip.
        let w = 0.835 + 0.035 * sin(.pi * min(1, (t + 0.15) / 0.95)) - 0.03 * smoothstep(0.6, 1, t)
            + 0.012 * sin(.pi * min(1, t / 0.85)) * s.full
        var n = 4.2 - 1.6 * smoothstep(0.5, 1, t)
        // The drawstring gathers the gussets in around the knot.
        var pinch: Float = 0.034 * exp(-pow((y - knotY) / 0.075, 2))
        var bulge: Float = 0.011 * (1 - smoothstep(0.7, 1, t))

        if s.open > 0 {
            // The lips part into an almond: the top widens, the walls stand up,
            // and the gussets fold in to sharp ends.
            let g = smoothstep(0.62, 1, t)
            let dOpen = d + (0.27 - d) * pow(g, 0.8)
            d += (dOpen - d) * s.open
            n += (1.7 - n) * g * s.open
            pinch *= 1 - 0.3 * s.open
        }
        if s.full > 0 {
            let swell = sin(.pi * min(1, t / 0.85))
            d += 0.05 * swell * s.full
            bulge += 0.014 * swell * s.full
            pinch *= 1 - 0.4 * s.full
        }
        return Mesh.Section(y: y, w: w - 2 * shrink, d: d - 2 * shrink, n: n, pinch: pinch, bulge: bulge)
    }

    static func sections(_ s: State) -> [Mesh.Section] {
        var ys: [Float] = [0, 0.003, 0.008, 0.015, 0.024, 0.035, 0.048]
        var y: Float = 0.06
        while y < H - 0.006 { ys.append(y); y += 0.012 }
        // Tighter rows into the top, where it rolls over.
        ys += [H - 0.004, H]
        return ys.map { section($0, s) }
    }

    static func body(_ s: State) -> RawMesh {
        var m = Mesh.bagBodyMesh(sections(s), segments: segments, inset: inset, liningFrom: 0.2, relief: relief)
        m.pos = m.pos.map { deform($0, s) }
        let outer = Mesh.smoothNormals(m.pos, m.elements[0])
        let inner = Mesh.smoothNormals(m.pos, m.elements[1])
        var isOuter = [Bool](repeating: false, count: m.pos.count)
        for i in m.elements[0] { isOuter[Int(i)] = true }
        m.nrm = m.pos.indices.map { isOuter[$0] ? outer[$0] : inner[$0] }
        return m
    }

    /// How far the top of each gusset sits below the zip: rounded shoulders.
    static let shoulderDrop: Float = 0.014

    /// Bends the finished shape: the shoulders round off, and as the zip
    /// opens the soft lips fall open and outward in the middle.
    static func deform(_ p: SIMD3<Float>, _ s: State) -> SIMD3<Float> {
        var q = p
        let ax = min(1, abs(p.x) / 0.41)
        q.y -= shoulderDrop * smoothstep(H - 0.07, H, p.y) * pow(ax, 6)
        if s.open > 0 {
            let k = smoothstep(H - 0.2, H + 0.01, p.y)
            let across = 1 - ax * ax
            q.y -= 0.04 * s.open * k * k * across
            q.z += (p.z < 0 ? -1 : 1) * 0.03 * s.open * k * k * across
        }
        return q
    }

    /// Hand-drawn creases in the soft calf: (x, y, angle, length, width, depth).
    static let creases: [[(Float, Float, Float, Float, Float, Float)]] = [
        // Back.
        [(0.22, 0.31, 0.25, 0.11, 0.014, 0.0024), (-0.16, 0.25, -0.35, 0.12, 0.016, 0.0026),
         (-0.03, 0.15, 0.08, 0.15, 0.02, -0.0018), (0.13, 0.41, 1.35, 0.06, 0.013, 0.002),
         (-0.29, 0.37, 1.15, 0.07, 0.012, 0.002), (0.31, 0.17, 0.95, 0.08, 0.014, -0.0016),
         (-0.1, 0.42, -0.15, 0.09, 0.012, 0.0016), (0.15, 0.24, 0, 0.12, 0.08, -0.0028),
         (-0.22, 0.32, 0, 0.1, 0.07, 0.0022)],
        // Front.
        [(-0.25, 0.3, 0.3, 0.1, 0.014, 0.0025), (0.18, 0.26, -0.4, 0.12, 0.016, 0.0028),
         (0.05, 0.15, 0.1, 0.15, 0.02, -0.002), (-0.12, 0.4, 1.4, 0.06, 0.013, 0.002),
         (0.3, 0.38, 1.2, 0.07, 0.012, 0.0022), (-0.32, 0.18, 1.0, 0.08, 0.014, -0.0018),
         (0.12, 0.42, -0.2, 0.09, 0.012, 0.0018), (-0.05, 0.08, -0.15, 0.12, 0.018, 0.0015),
         (0.28, 0.12, 0.7, 0.07, 0.014, 0.0015), (0.15, 0.25, 0, 0.12, 0.08, -0.003),
         (-0.2, 0.33, 0, 0.1, 0.07, 0.0025)],
    ]

    /// Soft leather, baked into the shell: creases and dents in the panels, a
    /// groove down the centre seam, the belt drawing the leather in, raised
    /// corner pieces, and the gussets bellied low and gathered round the knot.
    static func relief(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let y = p.y
        guard y > 0.02 && y < H - 0.008 else { return p }
        let edge = smoothstep(0.02, 0.06, y) * (1 - smoothstep(H - 0.045, H - 0.008, y))
        let sec = section(y, closed)
        let hw = sec.w / 2, hd = sec.d / 2
        let ax = abs(p.x) / hw
        let sx: Float = p.x < 0 ? -1 : 1, sz: Float = p.z < 0 ? -1 : 1
        let sideness = smoothstep(0.8, 0.95, ax)
        var q = p
        if sideness > 0 {
            let dy = y - knotY, dz = p.z
            let r = sqrt(dy * dy + dz * dz)
            let th = atan2(dy, dz)
            // Folds radiating from the knot where the drawstring gathers the leather.
            let rays = cos(9 * th + 0.8 * sin(2 * th + sx))
            let gather = 0.0058 * rays * smoothstep(0.01, 0.035, r) * exp(-r / 0.07)
            let cinch = -0.009 * exp(-r * r / (0.028 * 0.028))
            let low = y < knotY ? sin(.pi * y / knotY) : 0
            let belly = 0.007 * low * (1 - pow(min(1, abs(dz) / hd), 2))
            q.x += sx * sideness * edge * (gather + cinch + belly)
        }
        let panel = 1 - sideness
        if panel > 0 {
            var h: Float = 0
            // Centre seam, below the belt.
            h -= 0.0017 * exp(-pow(p.x / 0.009, 2)) * (1 - smoothstep(beltY - 0.05, beltY - 0.025, y))
            // The belt draws the leather in a touch.
            h -= 0.003 * exp(-pow((y - beltY) / 0.034, 2))
            for (cx, cy, a, len, wid, amp) in creases[sz > 0 ? 1 : 0] {
                let dx = p.x - cx, dy = y - cy
                let u = dx * cos(a) + dy * sin(a), v = -dx * sin(a) + dy * cos(a)
                h += amp * exp(-(u * u) / (len * len) - (v * v) / (wid * wid))
            }
            // Raised overlay pieces at the lower corners.
            // Small puckers just under the belt, where it gathers the leather.
            let pucker = sin(p.x * 46 + sz * 1.3) * sin(p.x * 17 - 0.6)
            h += 0.0011 * pucker * exp(-pow((y - beltY + 0.04) / 0.02, 2))
            let rc = sqrt(pow(abs(p.x) - 0.44, 2) + y * y)
            h += 0.0012 * (1 - smoothstep(0.205, 0.218, rc))
            q.z += sz * panel * edge * h * (1 - smoothstep(0.85, 0.97, ax))
        }
        return q
    }

    /// Point on the outline of a section at a given x, on the front (sz > 0)
    /// or back, before relief.
    static func outlineZ(_ sec: Mesh.Section, _ x: Float) -> Float {
        guard abs(x) < sec.w / 2 else { return 0 }
        var lo: Float = 0.0001, hi: Float = .pi - 0.0001
        for _ in 0..<40 {
            let mid = (lo + hi) / 2
            if sec.pinched(sec.point(mid)).x > x { lo = mid } else { hi = mid }
        }
        return sec.pinched(sec.point((lo + hi) / 2)).y
    }

    static func panelPoint(_ x: Float, _ y: Float, _ sz: Float, _ s: State) -> SIMD3<Float> {
        let sec = section(y, s)
        var lo: Float = 0.0001, hi: Float = .pi - 0.0001
        for _ in 0..<40 {
            let mid = (lo + hi) / 2
            if sec.pinched(sec.point(mid)).x > x { lo = mid } else { hi = mid }
        }
        let q = sec.pinched(sec.point((lo + hi) / 2))
        return relief([q.x, y, sz * q.y])
    }

    static func panelNormal(_ x: Float, _ y: Float, _ sz: Float, _ s: State) -> SIMD3<Float> {
        let e: Float = 0.004
        let a = panelPoint(x + e, y, sz, s) - panelPoint(x - e, y, sz, s)
        let b = panelPoint(x, y + e, sz, s) - panelPoint(x, y - e, sz, s)
        var n = simd_normalize(simd_cross(a, b))
        if n.z * sz < 0 { n = -n }
        return n
    }

    /// A ring round the body at height y, with outward surface normals.
    static func ring(_ y: Float, _ s: State, count: Int, offsetY: Float = 0.01) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        func pts(_ yy: Float) -> [SIMD3<Float>] {
            Mesh.ring(section(yy, s), segments: count).dropLast().map { relief([$0.0.x, yy, $0.0.y]) }
        }
        let mid = pts(y), up = pts(y + offsetY), down = pts(y - offsetY)
        var normals: [SIMD3<Float>] = []
        for i in mid.indices {
            let tangent = mid[(i + 1) % count] - mid[(i + count - 1) % count]
            let vertical = up[i] - down[i]
            var n = simd_normalize(simd_cross(tangent, vertical))
            if simd_dot(n, SIMD3(mid[i].x, 0, mid[i].z)) < 0 { n = -n }
            normals.append(n)
        }
        // Smooth out the creases' wobble so straps lying on top stay flat.
        let smoothed: [SIMD3<Float>] = normals.indices.map { i in
            var sum = SIMD3<Float>.zero
            for k in -3...3 { sum += normals[(i + k + count) % count] }
            return simd_normalize(sum)
        }
        return (mid, smoothed)
    }

    /// The outside of a gusset at its centre line.
    static func gussetX(_ y: Float, _ s: State = closed) -> Float {
        let sec = section(y, s)
        return relief([sec.pinched(sec.point(0)).x, y, 0]).x
    }

    static func knotPoint(side sx: Float, _ s: State) -> SIMD3<Float> {
        [sx * (gussetX(knotY, s) + 0.004), knotY, 0]
    }

    // MARK: Details on the body

    /// Everything stitched or strapped onto the body, keyed by material.
    static func details(_ s: State) -> [String: RawMesh] {
        var strap: [RawMesh] = [], edge: [RawMesh] = [], metal: [RawMesh] = []
        var thread: [RawMesh] = [], tape: [RawMesh] = [], roll: [RawMesh] = []
        func closedLoop(_ a: [SIMD3<Float>]) -> [SIMD3<Float>] { a + [a[0]] }

        // Piping round the top lips and the base.
        let (lip, lipN) = ring(H, s, count: 260)
        let lipPath = zip(lip, lipN).map { p, n in p - SIMD3(n.x, 0, n.z) * 0.0025 + SIMD3(0, 0.001, 0) }
        edge.append(tube(closedLoop(lipPath), radii: Array(repeating: 0.0056, count: lipPath.count + 1), sides: 10))
        let (base, _) = ring(0.013, s, count: 240)
        edge.append(tube(closedLoop(base), radii: Array(repeating: 0.0048, count: base.count + 1), sides: 10))
        // Topstitching under the lip.
        let (under, underN) = ring(H - 0.017, s, count: 240)
        thread.append(Mesh.stitchesMesh(along: closedLoop(zip(under, underN).map { $0 + $1 * 0.0006 }),
                                        normals: closedLoop(underN), spacing: 0.011, length: 0.0082,
                                        width: 0.003, height: 0.0024, count: 200))

        // Welted seams where the panels meet the gussets, with stitching on the panel.
        for sx: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                var path: [SIMD3<Float>] = [], radii: [Float] = []
                let rows = 50
                for i in 0...rows {
                    let y = 0.03 + (H - 0.016 - 0.03) * Float(i) / Float(rows)
                    let sec = section(y, s)
                    let q = sec.pinched(sec.point(atan2(sz, sx)))
                    let p = relief([q.x, y, q.y])
                    let out = simd_normalize(SIMD3<Float>(p.x, 0, p.z))
                    path.append(p + out * 0.0015)
                    radii.append(0.003)
                }
                edge.append(tube(path, radii: radii, sides: 8))
            }
        }

        // Centre seam: two rows either side of the groove, below the belt.
        for sz: Float in [-1, 1] {
            for dx: Float in [-0.0105, 0.0105] {
                var p: [SIMD3<Float>] = [], n: [SIMD3<Float>] = []
                for i in 0...20 {
                    let y = 0.034 + (beltY - 0.07 - 0.034) * Float(i) / 20
                    let nn = panelNormal(dx, y, sz, s)
                    p.append(panelPoint(dx, y, sz, s) + nn * 0.0006)
                    n.append(nn)
                }
                thread.append(Mesh.stitchesMesh(along: p, normals: n, spacing: 0.011, length: 0.0082,
                                                width: 0.003, height: 0.0024, count: 33))
            }
        }

        // Curved overlay pieces at the lower corners: a rolled edge, a row
        // of stitching inside it, and a short stitched dart into the corner.
        for sx: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                func curve(_ radius: Float, _ lift: Float, _ count: Int) -> ([SIMD3<Float>], [SIMD3<Float>]) {
                    var p: [SIMD3<Float>] = [], n: [SIMD3<Float>] = []
                    for i in 0...count {
                        let phi = 0.09 + (1.13 - 0.09) * Float(i) / Float(count)
                        let x = sx * (0.44 - radius * cos(phi)), y = radius * sin(phi)
                        let nn = panelNormal(x, y, sz, s)
                        p.append(panelPoint(x, y, sz, s) + nn * lift)
                        n.append(nn)
                    }
                    return (p, n)
                }
                let (edgeP, _) = curve(0.212, 0.0012, 30)
                roll.append(tube(edgeP, radii: Array(repeating: 0.0024, count: edgeP.count), sides: 8))
                let (st, stN) = curve(0.2, 0.0016, 30)
                thread.append(Mesh.stitchesMesh(along: st, normals: stN, spacing: 0.011, length: 0.0082,
                                                width: 0.003, height: 0.0024, count: 24))
                var dart: [SIMD3<Float>] = [], dartN: [SIMD3<Float>] = []
                for i in 0...6 {
                    let r = 0.075 + 0.055 * Float(i) / 6
                    let x = sx * (0.44 - r * cos(0.62)), y = r * sin(0.62)
                    let nn = panelNormal(x, y, sz, s)
                    dart.append(panelPoint(x, y, sz, s) + nn * 0.0016)
                    dartN.append(nn)
                }
                thread.append(Mesh.stitchesMesh(along: dart, normals: dartN, spacing: 0.011, length: 0.0082,
                                                width: 0.003, height: 0.0024, count: 5))
            }
        }

        // Belt right round the bag, stitched along both edges.
        let (beltRing, beltN) = ring(beltY, s, count: 260)
        let beltPath = zip(beltRing, beltN).map { $0 + $1 * (beltT / 2 + 0.0022) }
        strap.append(Self.strap(closedLoop(beltPath), outs: closedLoop(beltN),
                                widths: Array(repeating: beltW, count: beltPath.count + 1), thickness: beltT, caps: false))

        // A short run of the belt across the front or back panel, `layer`
        // thicknesses out from the leather.
        func run(_ x0: Float, _ x1: Float, _ sz: Float, layer: Float, count: Int = 10) -> ([SIMD3<Float>], [SIMD3<Float>]) {
            var p: [SIMD3<Float>] = [], n: [SIMD3<Float>] = []
            for i in 0...count {
                let x = x0 + (x1 - x0) * Float(i) / Float(count)
                let nn = panelNormal(x, beltY, sz, s)
                p.append(panelPoint(x, beltY, sz, s) + nn * (beltT * layer + 0.0008 * layer + 0.0016))
                n.append(nn)
            }
            return (p, n)
        }

        // Buckles on the front: the belt's tail runs out through the outer keeper.
        for sx: Float in [-1, 1] {
            let bx = sx * 0.245
            let (tail, tailN) = run(bx, sx * 0.352, 1, layer: 1.5, count: 12)
            var widths = Array(repeating: beltW * 0.94, count: tail.count)
            widths[widths.count - 1] *= 0.5
            widths[widths.count - 2] *= 0.85
            strap.append(Self.strap(tail, outs: tailN, widths: widths, thickness: beltT))
            // Buckle: a rounded rectangular frame with a centre bar and prong.
            let c0 = panelPoint(bx, beltY, 1, s), n = panelNormal(bx, beltY, 1, s)
            let along = simd_normalize(panelPoint(bx + 0.01, beltY, 1, s) - panelPoint(bx - 0.01, beltY, 1, s))
            let up = simd_normalize(simd_cross(n, along))
            let c = c0 + n * (beltT * 2 + 0.005)
            let a: Float = 0.017, b: Float = 0.029, cr: Float = 0.006
            var frame: [SIMD3<Float>] = []
            let corners: [(Float, Float, Float)] = [(a - cr, b - cr, 0), (-a + cr, b - cr, .pi / 2),
                                                    (-a + cr, -b + cr, .pi), (a - cr, -b + cr, 1.5 * .pi)]
            for (cx, cy, start) in corners {
                for k in 0...6 {
                    let ang = start + Float(k) / 6 * .pi / 2
                    frame.append(c + along * (cx + cr * cos(ang)) + up * (cy + cr * sin(ang)))
                }
            }
            frame.append(frame[0])
            metal.append(tube(frame, radii: Array(repeating: 0.0033, count: frame.count), sides: 10))
            let bar = [c - up * (b - 0.001), c + up * (b - 0.001)]
            metal.append(tube(bar, radii: [0.0026, 0.0026], sides: 8))
            // The prong lies along the tail, dipping to the belt.
            let p1: SIMD3<Float> = c + along * (sx * a * 0.6) - n * 0.0012
            let p2: SIMD3<Float> = c + along * (sx * (a + 0.004)) - n * 0.0028
            let prong = [c, p1, p2]
            metal.append(tube(prong, radii: [0.0021, 0.0021, 0.0017], sides: 8))
        }

        // Keepers: front pair beside each buckle (the outer ones over the tail too), and the back.
        for sz: Float in [-1, 1] {
            for x: Float in [-0.31, -0.17, 0.17, 0.31] {
                let layer: Float = sz > 0 && abs(x) > 0.3 ? 2.5 : 1.5
                let (p, n) = run(x - 0.014, x + 0.014, sz, layer: layer, count: 8)
                strap.append(Self.strap(p, outs: n, widths: Array(repeating: beltW + 0.01, count: p.count), thickness: 0.0055))
            }
        }

        // Zip: two tapes meeting down the middle with interlocking teeth.
        // Open, each tape stands along the inside of its lip.
        let top = section(H, s)
        let lining = Mesh.Section(y: H, w: top.w - 2 * inset, d: top.d - 2 * inset, n: top.n, pinch: top.pinch)
        let open = s.open
        let columns = 64
        for sz: Float in [-1, 1] {
            var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
            for k in 0...columns {
                let x = -zipHalf - 0.012 + (2 * zipHalf + 0.024) * Float(k) / Float(columns)
                let zo = outlineZ(top, x), zi = outlineZ(lining, x)
                let closedOuter = SIMD3<Float>(x, H + 0.0016, sz * max(zo - 0.003, 0.0046))
                let closedInner = SIMD3<Float>(x, H + 0.0026, sz * 0.0034)
                let openOuter = SIMD3<Float>(x, H - 0.003, sz * (zi + 0.0012))
                let openInner = SIMD3<Float>(x, H + 0.0055, sz * max(zi - 0.0035, 0.0034))
                pos.append(closedOuter + (openOuter - closedOuter) * open)
                pos.append(closedInner + (openInner - closedInner) * open)
                uv.append([x, 0]); uv.append([x, 0.012])
            }
            var idx: [UInt32] = []
            for k in 0..<columns {
                let a = UInt32(k * 2)
                idx += [a, a + 2, a + 1, a + 1, a + 2, a + 3]
            }
            Mesh.orient(&idx, pos) { _ in [0, 1, 0] }
            let nrm = Mesh.smoothNormals(pos, idx)
            tape.append(RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [idx]))

            // Teeth, offset half a pitch between the two sides so they mesh.
            let count = 60
            let pitch = 2 * zipHalf / Float(count)
            for i in 0..<count {
                let x = -zipHalf + (Float(i) + (sz > 0 ? 0.25 : 0.75)) * pitch
                let zi = outlineZ(lining, x)
                let closedC = SIMD3<Float>(x, H + 0.0044, sz * 0.0011)
                let openC = SIMD3<Float>(x, H + 0.0068, sz * max(zi - 0.0062, 0.001))
                let c = closedC + (openC - closedC) * open
                metal.append(box(c, axes: [[1, 0, 0], [0, 1, 0], [0, 0, 1]], half: [pitch * 0.3, 0.0021, 0.0047]))
            }
        }

        var out = ["strap": merge(strap), "edge": merge(edge), "metal": merge(metal),
                   "thread": merge(thread), "tape": merge(tape), "roll": merge(roll)]
        for key in Array(out.keys) {
            guard var m = out[key] else { continue }
            m.pos = m.pos.map { deform($0, s) }
            out[key] = m
        }
        return out
    }

    // MARK: Handle

    /// Centre line of the handle: one flat strap looped through each ring,
    /// with its face normals and widths. Also records which points are the arch.
    static func handlePath() -> ([SIMD3<Float>], [SIMD3<Float>], [Float]) {
        let wrapR = ringPipe + handleT / 2 + 0.0006
        let barY = ringY + ringR
        let X = ringX + wrapR
        let yTop = handleTop - handleT / 2
        let y0 = barY
        var right: [SIMD3<Float>] = []
        // Tail: lies against the inside of the strap, then curls under the bar.
        let tailTop = barY + 0.05
        for i in 0...6 {
            let u = Float(i) / 6
            let x = (X - handleT - 0.0006) + (ringX - wrapR - (X - handleT - 0.0006)) * smoothstep(0.4, 1, u)
            right.append([x, tailTop - (tailTop - barY) * u, 0])
        }
        // Under the bar.
        for i in 1...9 {
            let a = Float.pi + Float(i) / 10 * .pi
            right.append([ringX + wrapR * cos(a), barY + wrapR * sin(a), 0])
        }
        // The arch, rising straight off the ring and rounding over the top.
        let steps = 90
        var arch: [SIMD3<Float>] = []
        for i in 0...steps {
            let a = Float(i) / Float(steps) * .pi
            let x = X * spow(cos(a), 0.82)
            let y = y0 + (yTop - y0) * spow(sin(a), 0.56)
            arch.append([x, y, 0])
        }
        // Mirror the right end for the left.
        let left = right.reversed().map { SIMD3<Float>(-$0.x, $0.y, $0.z) }
        let path = right + arch + left

        var outs: [SIMD3<Float>] = []
        for i in path.indices {
            let t = simd_normalize(path[min(path.count - 1, i + 1)] - path[max(0, i - 1)])
            outs.append(simd_normalize(simd_cross(t, [0, 0, 1])))
        }
        // Narrower where it passes through the rings.
        let widths: [Float] = path.map { p in
            let near = 1 - smoothstep(barY + 0.012, barY + 0.06, p.y)
            return 0.048 - 0.014 * near
        }
        return (path, outs, widths)
    }

    /// Tab sewn into the top of the gusset, looped over the ring's lower bar.
    static func tabPath(side sx: Float) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        let bar = ringY - ringR
        let r = ringPipe + 0.0036
        var p: [SIMD3<Float>] = []
        // Up the outside of the gusset...
        for i in 0...7 {
            let y = H - 0.045 + 0.04 * Float(i) / 7
            p.append(deform([sx * (gussetX(y) + 0.0034), y, 0], closed))
        }
        // ...rising off the shoulder to the ring...
        let lastLeg = p[p.count - 1]
        for i in 1...3 {
            let u = Float(i) / 4
            let target = SIMD3<Float>(sx * (ringX + r), bar, 0)
            p.append(lastLeg + (target - lastLeg) * u)
        }
        // ...over the bar...
        for i in 0...10 {
            let a = Float(i) / 10 * .pi
            p.append([sx * (ringX + r * cos(a)), bar + r * sin(a), 0])
        }
        // ...and down into the seam at the top of the gusset.
        for i in 1...4 {
            let y = bar - 0.016 * Float(i) / 4
            p.append([sx * (ringX - r), y, 0])
        }
        var outs: [SIMD3<Float>] = []
        for i in p.indices {
            let t = simd_normalize(p[min(p.count - 1, i + 1)] - p[max(0, i - 1)])
            outs.append(simd_normalize(simd_cross(t, [0, 0, 1])))
        }
        // Face normals point out of the loop.
        if outs[0].x * sx < 0 { outs = outs.map { -$0 } }
        return (p, outs)
    }

    // MARK: Geometry helpers

    static func strapSides(_ path: [SIMD3<Float>], outs: [SIMD3<Float>]) -> [SIMD3<Float>] {
        path.indices.map { i in
            let t = simd_normalize(path[min(path.count - 1, i + 1)] - path[max(0, i - 1)])
            return simd_normalize(simd_cross(outs[i], t))
        }
    }

    /// A flat strap with rounded, painted edges swept along a path.
    /// Element 0 is the two leather faces, element 1 the edges (and cut ends).
    static func strap(_ path: [SIMD3<Float>], outs: [SIMD3<Float>], widths: [Float], thickness: Float,
                      caps: Bool = true) -> RawMesh {
        var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        var faces: [UInt32] = [], edges: [UInt32] = []
        let sides = strapSides(path, outs: outs)
        var length: [Float] = [0]
        for i in 1..<path.count { length.append(length[i - 1] + simd_distance(path[i], path[i - 1])) }
        let r = thickness / 2

        // Profile strips across the strap: (s, o, normal s, normal o), per width.
        func profile(_ w: Float) -> [(pts: [(Float, Float, Float, Float)], edge: Bool)] {
            let a = max(0.0005, w / 2 - r)
            var right: [(Float, Float, Float, Float)] = [], left: [(Float, Float, Float, Float)] = []
            for k in 0...6 {
                let phi = Float.pi / 2 - Float(k) / 6 * .pi
                right.append((a + r * cos(phi), r * sin(phi), cos(phi), sin(phi)))
                left.append((-a - r * cos(phi), -r * sin(phi), -cos(phi), -sin(phi)))
            }
            return [([(-a, r, 0, 1), (0, r, 0, 1), (a, r, 0, 1)], false), (right, true),
                    ([(a, -r, 0, -1), (0, -r, 0, -1), (-a, -r, 0, -1)], false), (left, true)]
        }
        let profiles = widths.map(profile)
        for strip in profiles[0].indices {
            let base = pos.count
            let cols = profiles[0][strip].pts.count
            for i in path.indices {
                for (k, q) in profiles[i][strip].pts.enumerated() {
                    pos.append(path[i] + sides[i] * q.0 + outs[i] * q.1)
                    nrm.append(simd_normalize(sides[i] * q.2 + outs[i] * q.3))
                    uv.append([length[i], q.0 + (profiles[0][strip].edge ? q.1 : 0) + Float(k) * 0])
                }
            }
            var idx: [UInt32] = []
            for i in 0..<(path.count - 1) {
                for k in 0..<(cols - 1) {
                    let a = UInt32(base + i * cols + k), b = a + 1
                    let c = a + UInt32(cols), d = c + 1
                    idx += [a, b, c, b, d, c]
                }
            }
            Mesh.orient(&idx, pos, normals: nrm)
            if profiles[0][strip].edge { edges += idx } else { faces += idx }
        }
        if caps {
            for (i, sign) in [(0, Float(-1)), (path.count - 1, Float(1))] {
                let t = simd_normalize(path[min(path.count - 1, i + 1)] - path[max(0, i - 1)]) * sign
                let centre = UInt32(pos.count)
                pos.append(path[i]); nrm.append(t); uv.append([0, 0])
                let start = pos.count
                var ring: [SIMD3<Float>] = []
                for strip in profiles[i] { for q in strip.pts { ring.append(path[i] + sides[i] * q.0 + outs[i] * q.1) } }
                for q in ring { pos.append(q); nrm.append(t); uv.append([q.x, q.y]) }
                var idx: [UInt32] = []
                for k in 0..<ring.count {
                    idx += [centre, UInt32(start + k), UInt32(start + (k + 1) % ring.count)]
                }
                Mesh.orient(&idx, pos) { _ in t }
                edges += idx
            }
        }
        return RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [faces, edges])
    }

    /// A round tube whose radius varies along the path. UVs in real units.
    static func tube(_ path: [SIMD3<Float>], radii: [Float], sides: Int) -> RawMesh {
        var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        let n = path.count
        var tangents: [SIMD3<Float>] = []
        for i in 0..<n {
            tangents.append(simd_normalize(path[min(n - 1, i + 1)] - path[max(0, i - 1)]))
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
                pos.append(path[i] + radii[i] * dir)
                nrm.append(dir)
                uv.append([length, Float(k) / Float(sides) * radii[i] * 6.3])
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
        Mesh.orient(&idx, pos, normals: nrm)
        return RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [idx])
    }

    /// A small box with flat faces (zip teeth, the slider). `round` softens
    /// it by blending the normals towards the centre.
    static func box(_ c: SIMD3<Float>, axes: [SIMD3<Float>], half: SIMD3<Float>, round: Bool = false) -> RawMesh {
        var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], idx: [UInt32] = []
        for axis in 0..<3 {
            for sign: Float in [-1, 1] {
                let n = axes[axis] * sign
                let u = axes[(axis + 1) % 3], v = axes[(axis + 2) % 3]
                let hu = half[(axis + 1) % 3], hv = half[(axis + 2) % 3]
                let centre = c + n * half[axis]
                let base = UInt32(pos.count)
                for (su, sv) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
                    let p = centre + u * su * hu + v * sv * hv
                    pos.append(p)
                    nrm.append(round ? simd_normalize(n * 1.6 + simd_normalize(p - c)) : n)
                }
                var tri: [UInt32] = [base, base + 1, base + 2, base, base + 2, base + 3]
                Mesh.orient(&tri, pos) { _ in n }
                idx += tri
            }
        }
        return RawMesh(pos: pos, nrm: nrm, uv: pos.map { [$0.x, $0.y] }, elements: [idx])
    }

    /// Combines meshes that have the same number of elements.
    static func merge(_ meshes: [RawMesh]) -> RawMesh {
        let count = meshes.first?.elements.count ?? 1
        var out = RawMesh(pos: [], nrm: [], uv: [], elements: Array(repeating: [], count: count))
        for m in meshes {
            let base = UInt32(out.pos.count)
            out.pos += m.pos; out.nrm += m.nrm; out.uv += m.uv
            for e in 0..<min(count, m.elements.count) { out.elements[e] += m.elements[e].map { $0 + base } }
        }
        return out
    }

    /// Gives a one-element mesh `elements` elements, its triangles in `into`.
    static func recolour(_ m: RawMesh, elements: Int, into: Int) -> RawMesh {
        var els = Array(repeating: [UInt32](), count: elements)
        els[into] = m.elements[0]
        return RawMesh(pos: m.pos, nrm: m.nrm, uv: m.uv, elements: els)
    }
}
