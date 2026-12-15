import SceneKit
import simd

/// Classic quilted double flap, medium (25.5 × 15.5 × 6.5 cm, the 11.12 shape).
///
/// Anatomy, as on the real bag:
/// - Body: a near-rectangular box with softly rounded corners, diamond
///   quilted all round (the puffs and the stitch lines are real geometry,
///   so the silhouette ripples). Lined in leather.
/// - Outer flap: the back panel carries on up, over the top and down the
///   front as one quilted piece with a soft roll at each fold and rounded
///   lower corners. The quilting runs on from the back without a break.
/// - Inner flap: a second, smooth flap under the outer one.
/// - Turn-lock: a plain rectangular plate on the flap with a slot; a
///   turning bar on the body comes through it.
/// - Strap: chain with a leather ribbon woven through, worn doubled, rising
///   from grommets on the gussets to where it's held.
/// - Back: a slip pocket with a half-moon dip in its top edge.
///
/// Opening: the bar turns, the outer flap rolls back off the top, then the
/// inner flap follows, both coming to rest standing up behind the mouth.
final class ClassicFlap: BagDesign {
    nonisolated static let W: Float = 0.85
    nonisolated static let H: Float = 0.517
    nonisolated static let D: Float = 0.217

    let hangTop: Float = 1.13
    /// The left chain grommet, on the gusset.
    var charmMount: CharmMount { CharmMount(position: [-(Self.W / 2) + 0.03, Body.eyeY + 0.02, 0.125], side: 0, lean: 0.25) }
    let displayScale: Float = 1.2
    let mouthY: Float = 0.4
    let dropStartY: Float = 1.0

    private var outerFlap: KeyedMesh!
    private var innerFlap: KeyedMesh!
    private let plate = SCNNode()
    private let knob = SCNNode()
    private let zip = SCNNode()

    // MARK: - Build

    func build(_ kit: BagKit) {
        let outer = FlapCut.outer
        let inner = FlapCut.inner
        let lockS = outer.length - FlapCut.lockSigma

        // Quilting. Diamonds a touch taller than wide; a whole number of them
        // round the body so the pattern closes on itself.
        let ring = Self.ring
        let count = (ring.perimeter / 0.19).rounded()
        let across = ring.perimeter / count
        let tall: Float = 0.213
        // The flap's quilting puts a vertex on the lock; the body's is phased
        // so the back runs straight on into the flap.
        let flapQuilt = DiamondQuilt(across: across, tall: tall, origin: [0, FlapCut.lockSigma], puff: 0.013, softness: 0.45)
        let odd = Int(count) % 2 == 1
        let y0 = outer.length + outer.anchorY - FlapCut.lockSigma - (odd ? tall / 2 : 0)
        let bodyQuilt = DiamondQuilt(across: across, tall: tall, origin: [0, y0], puff: 0.013, softness: 0.45)

        let lockClosed = outer.frame(open: 0, at: SIMD2(0, lockS))
        let body = Body(ring: ring, quilt: bodyQuilt, anchorY: outer.anchorY, lockY: lockClosed.p.y)
        buildBody(kit, body)
        buildPocket(kit, body)

        // Flaps, posed at a handful of points along their swing.
        let keys = 9
        var outerKeys: [RawMesh] = [], outerFrames: [simd_float4x4] = []
        var innerKeys: [RawMesh] = [], innerFrames: [simd_float4x4] = []
        let zipS = inner.length - 0.085
        for k in 0..<keys {
            let t = Float(k) / Float(keys - 1)
            let (m, f) = outer.mesh(open: t, quilt: flapQuilt, lockAt: lockS)
            outerKeys.append(m)
            outerFrames.append(f)
            let (im, zf) = inner.mesh(open: t, quilt: nil, lockAt: nil, frameAt: zipS)
            innerKeys.append(im)
            innerFrames.append(zf)
        }
        innerFlap = KeyedMesh(innerKeys, frames: innerFrames, materials: [kit.leather, kit.flapInterior, kit.trim, kit.thread])
        outerFlap = KeyedMesh(outerKeys, frames: outerFrames, materials: [kit.leather, kit.flapInterior, kit.trim, kit.thread])
        kit.root.addChildNode(innerFlap.node)
        kit.root.addChildNode(outerFlap.node)

        buildLock(kit, closed: lockClosed)
        buildZip(kit, width: inner.width)
        buildStrap(kit)
    }

    func pose(_ pose: BagPose) {
        let a = pose.open
        knob.simdEulerAngles = [0, 0, .pi / 2 * (1 - smoothstep(0, 0.12, a))]
        outerFlap.set(smoothstep(0.1, 0.62, a))
        innerFlap.set(smoothstep(0.36, 0.88, a))
        plate.simdTransform = outerFlap.frame
        zip.simdTransform = innerFlap.frame
    }

    // MARK: - Body

    nonisolated static let mainSection = Mesh.Section(y: 0.1, w: W, d: D, n: 13)
    nonisolated static let ring = BodyRing(mainSection)

    /// Bottom to top. The base edge rounds under; the top edge rounds in a
    /// little where the flap folds over it.
    nonisolated static let sections: [Mesh.Section] = {
        var s: [Mesh.Section] = [
            .init(y: 0, w: 0.826, d: 0.193, n: 8),
            .init(y: 0.006, w: 0.842, d: 0.207, n: 10),
            .init(y: 0.016, w: 0.848, d: 0.214, n: 12),
            .init(y: 0.03, w: W, d: D, n: 13),
        ]
        let top = H - 0.012
        let rows = Int(((top - 0.03) / 0.005).rounded())
        for i in 1...rows {
            s.append(.init(y: 0.03 + (top - 0.03) * Float(i) / Float(rows), w: W, d: D, n: 13))
        }
        s.append(.init(y: H - 0.005, w: W - 0.003, d: D - 0.006, n: 13))
        s.append(.init(y: H, w: W - 0.009, d: D - 0.014, n: 12))
        return s
    }()

    /// Where the quilting is suppressed or pressed flat, in body (u, y).
    struct Body {
        let ring: BodyRing
        let quilt: DiamondQuilt
        /// Where the flap leaves the back panel.
        let anchorY: Float
        let lockY: Float
        static let eyeY: Float = 0.47
        static let pocketHalf: Float = ClassicFlap.ring.cornerArc - 0.003
        static let pocketBottom: Float = 0.03

        var P: Float { ring.perimeter }

        static func pocketTop(_ x: Float) -> Float {
            let t = max(0, 1 - (x / 0.12) * (x / 0.12))
            return 0.335 - 0.068 * pow(t, 0.6)
        }

        /// Distance inside the pocket's outline (negative outside), x from back centre.
        static func pocketInside(_ x: Float, _ y: Float) -> Float {
            min(pocketHalf - abs(x), y - pocketBottom, pocketTop(x) - y)
        }

        /// Signed arc distance from `c`, the short way round.
        func around(_ u: Float, _ c: Float) -> Float {
            var d = ring.wrap(u) - ring.wrap(c)
            if d < -P / 2 { d += P }
            if d >= P / 2 { d -= P }
            return d
        }

        /// Signed arc distance from the back centre.
        func fromBack(_ u: Float) -> Float { around(u, P / 2) }

        /// 0 on the corner seams, 1 a centimetre away.
        func seam(_ u: Float) -> Float {
            let w = ring.wrap(u)
            var m: Float = 1
            for c in ring.corners {
                var d = abs(w - c)
                d = min(d, P - d)
                m = min(m, smoothstep(0.0, 0.013, d))
            }
            return m
        }

        /// Quilt height on the body, including every fade, plus the slight
        /// pressing-in under pieces laid on top.
        func height(_ u: Float, _ y: Float) -> Float {
            var h = quilt.height([u, y])
            h *= smoothstep(0.018, 0.04, y) * (1 - smoothstep(H - 0.032, H - 0.012, y))
            h *= seam(u)
            var press: Float = 0
            let back = fromBack(u)
            if abs(back) < ring.cornerArc + 0.02 {
                // Back pocket and the flap's start lie on top: flatten under them.
                let inside = Body.pocketInside(back, y)
                let under = smoothstep(-0.007, 0.003, inside)
                let flap = smoothstep(anchorY, anchorY + 0.01, y) * (1 - smoothstep(ring.cornerArc - 0.03, ring.cornerArc + 0.01, abs(back)))
                let cover = max(under, flap)
                h *= 1 - cover
                press = max(press, cover * 0.0025)
            }
            // The lock's base plate.
            let fu = around(u, 0)
            let lock = ((fu / 0.048) * (fu / 0.048) + ((y - lockY) / 0.031) * ((y - lockY) / 0.031)).squareRoot()
            h *= smoothstep(0.8, 1.3, lock)
            // Grommets.
            for side in [P / 4, 3 * P / 4] {
                let d = around(u, side)
                let r = ((d * d) + (y - Body.eyeY) * (y - Body.eyeY)).squareRoot()
                h *= smoothstep(0.018, 0.034, r)
            }
            return h - press
        }

        /// Whether a stitch line shows on the body here.
        func stitched(_ u: Float, _ y: Float) -> Bool {
            guard y > 0.03 && y < H - 0.026 else { return false }
            let back = fromBack(u)
            if abs(back) < ring.cornerArc + 0.02 {
                if Body.pocketInside(back, y) > -0.008 { return false }
                if y > anchorY - 0.006 && abs(back) < ring.cornerArc - 0.01 { return false }
            }
            let fu = around(u, 0)
            if abs(fu) < 0.05 && abs(y - lockY) < 0.034 { return false }
            for side in [P / 4, 3 * P / 4] {
                let d = around(u, side)
                if d * d + (y - Body.eyeY) * (y - Body.eyeY) < 0.03 * 0.03 { return false }
            }
            return true
        }
    }

    private func buildBody(_ kit: BagKit, _ body: Body) {
        let segs = 380
        let cols = segs + 1
        var mesh = Mesh.bagBodyMesh(Self.sections, segments: segs, inset: 0.014, liningFrom: Self.H - 0.3)
        let e: Float = 0.0012
        var rowY: [Float] = []
        for (r, sec) in Self.sections.enumerated() {
            rowY.append(sec.y)
            let ring = Mesh.ring(sec, segments: segs)
            // Measured from the front centre.
            let shift = ring[segs / 4].1
            for c in 0...segs {
                let k = r * cols + c
                let u = ring[c].1 - shift, y = sec.y
                let a = ring[c == 0 ? segs - 1 : c - 1].0, b = ring[c == segs ? 1 : c + 1].0
                let n0 = mesh.nrm[k]
                var tu = SIMD3<Float>(b.x - a.x, 0, b.y - a.y)
                tu = simd_normalize(tu - simd_dot(tu, n0) * n0)
                var ty = SIMD3<Float>(0, 1, 0)
                ty = simd_normalize(ty - simd_dot(ty, n0) * n0)
                let h = body.height(u, y)
                let hu = (body.height(u + e, y) - body.height(u - e, y)) / (2 * e)
                let hy = (body.height(u, y + e) - body.height(u, y - e)) / (2 * e)
                mesh.pos[k] += n0 * h
                mesh.nrm[k] = simd_normalize(n0 - hu * tu - hy * ty)
            }
        }
        let node = SCNNode(geometry: mesh.geometry())
        node.geometry?.materials = [kit.leather, kit.interior]
        kit.root.addChildNode(node)

        // Quilting stitches, sat in the creases of the shell as built.
        let ring = body.ring
        let du = ring.perimeter / Float(segs)
        let u0 = ring.u0
        func cell(_ q: SIMD2<Float>) -> SIMD2<Float> {
            var fu = (ring.wrap(q.x) - u0) / du
            if fu < 0 { fu += Float(segs) }
            var lo = 0, hi = rowY.count - 1
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if rowY[mid] <= q.y { lo = mid } else { hi = mid }
            }
            let fj = Float(lo) + (q.y - rowY[lo]) / max(1e-6, rowY[hi] - rowY[lo])
            return [fu, fj]
        }
        let lines = body.quilt.lines(from: [u0, 0], to: [u0 + ring.perimeter, Self.H]) { q in
            q.x >= u0 && q.x < u0 + ring.perimeter && body.stitched(q.x, q.y)
        }
        let stitches = Quilting.stitches(lines, grid: (mesh.pos, mesh.nrm, cols, Self.sections.count), cell: cell)
        let st = SCNNode(geometry: stitches.geometry())
        st.geometry?.materials = [kit.thread]
        kit.root.addChildNode(st)
    }

    // MARK: - Back pocket

    private func buildPocket(_ kit: BagKit, _ body: Body) {
        let ring = body.ring
        let P = ring.perimeter
        let half = Body.pocketHalf, yB = Body.pocketBottom
        let cols = 150, rows = 64
        let thick: Float = 0.006
        func edge(_ d: SIMD2<Float>) -> Float { Body.pocketInside(d.x, d.y) }
        let spec = SheetSpec(
            cols: cols, rows: rows,
            dev: { i, j in
                let x = -half + 2 * half * Float(i) / Float(cols)
                return [x, yB + (Body.pocketTop(x) - yB) * Float(j) / Float(rows)]
            },
            cell: { d in
                [(d.x + half) / (2 * half) * Float(cols), (d.y - yB) / (Body.pocketTop(d.x) - yB) * Float(rows)]
            },
            frame: { d in
                let s = ring.sample(P / 2 + d.x)
                let n = SIMD3<Float>(s.n.x, 0, s.n.y)
                return SheetFrame(p: SIMD3(s.p.x, d.y, s.p.y) - n * 0.0022, n: n,
                                  tx: SIMD3(s.t.x, 0, s.t.y), ts: [0, 1, 0])
            },
            thickness: { d in
                thick * smoothstep(-0.002, 0.03, min(half - abs(d.x), d.y - yB))
            },
            height: { d in
                body.quilt.height([P / 2 + d.x, d.y]) * smoothstep(0.004, 0.016, edge(d))
            },
            texcoord: { d in [P / 2 + d.x, d.y] },
            lines: {
                var lines = body.quilt.lines(from: [P / 2 - half, yB], to: [P / 2 + half, 0.34]) { q in
                    edge([q.x - P / 2, q.y]) > 0.012
                }.map { $0.map { SIMD2<Float>($0.x - P / 2, $0.y) } }
                // A row of top-stitching just under the opening.
                lines.append(stride(from: -half + 0.012, through: half - 0.012, by: 0.003).map { x in
                    SIMD2<Float>(x, Body.pocketTop(x) - 0.007)
                })
                return lines
            }())
        let m = Quilting.sheet(spec)
        let node = SCNNode(geometry: m.geometry())
        node.geometry?.materials = [kit.leather, kit.flapInterior, kit.trim, kit.thread]
        kit.root.addChildNode(node)
    }

    // MARK: - Turn-lock

    private func buildLock(_ kit: BagKit, closed: SheetFrame) {
        // On the flap: a plain rounded-rectangle plate with a bevelled
        // border, riding the flap.
        let platePath = NSBezierPath(roundedRect: NSRect(x: -0.05, y: -0.03, width: 0.1, height: 0.06), xRadius: 0.011, yRadius: 0.011)
        platePath.flatness = 0.0002
        let plateShape = SCNShape(path: platePath, extrusionDepth: 0.0045)
        plateShape.chamferRadius = 0.0016
        plateShape.chamferMode = .front
        plateShape.materials = [kit.metal]
        let plateNode = SCNNode(geometry: plateShape)
        plateNode.simdPosition = [0, 0, 0.00225]
        plate.addChildNode(plateNode)
        // A raised inner panel.
        let insetPath = NSBezierPath(roundedRect: NSRect(x: -0.04, y: -0.02, width: 0.08, height: 0.04), xRadius: 0.0065, yRadius: 0.0065)
        insetPath.flatness = 0.0002
        let inset = SCNShape(path: insetPath, extrusionDepth: 0.0012)
        inset.chamferRadius = 0.0005
        inset.materials = [kit.metal]
        let insetNode = SCNNode(geometry: inset)
        insetNode.simdPosition = [0, 0, 0.0048]
        plate.addChildNode(insetNode)
        kit.root.addChildNode(plate)

        // On the body: a base plate, a post through the flap, and the bar
        // that turns. Upright = locked.
        let base = SCNNode()
        base.simdPosition = [0, closed.p.y, Self.D / 2]
        kit.root.addChildNode(base)
        let basePlate = SCNBox(width: 0.07, height: 0.044, length: 0.006, chamferRadius: 0.0025)
        basePlate.chamferSegmentCount = 4
        basePlate.materials = [kit.metal]
        let bp = SCNNode(geometry: basePlate)
        bp.simdPosition = [0, 0, 0.001]
        base.addChildNode(bp)
        let front = closed.p.z + 0.0105 + 0.0054 - Self.D / 2
        let post = SCNCylinder(radius: 0.0075, height: CGFloat(front))
        post.radialSegmentCount = 28
        post.materials = [kit.metal]
        let pn = SCNNode(geometry: post)
        pn.simdEulerAngles = [.pi / 2, 0, 0]
        pn.simdPosition = [0, 0, front / 2]
        base.addChildNode(pn)
        let boss = SCNCylinder(radius: 0.012, height: 0.003)
        boss.radialSegmentCount = 36
        boss.materials = [kit.metal]
        let bn = SCNNode(geometry: boss)
        bn.simdEulerAngles = [.pi / 2, 0, 0]
        bn.simdPosition = [0, 0, front + 0.0004]
        base.addChildNode(bn)
        knob.simdPosition = [0, 0, front + 0.0052]
        base.addChildNode(knob)
        let bar = SCNBox(width: 0.048, height: 0.019, length: 0.009, chamferRadius: 0.0042)
        bar.chamferSegmentCount = 6
        bar.materials = [kit.metal]
        knob.addChildNode(SCNNode(geometry: bar))
    }

    // MARK: - Zip pocket

    /// A zipped pocket on the underside of the inner flap, seen once it's up.
    private func buildZip(_ kit: BagKit, width: Float) {
        let length = width - 0.17
        let tape = SCNMaterial()
        tape.lightingModel = .physicallyBased
        tape.diffuse.contents = NSColor(white: 0.07, alpha: 1)
        tape.roughness.contents = NSNumber(value: 0.85)
        func box(_ w: Float, _ h: Float, _ d: Float, _ r: Float, _ m: SCNMaterial, _ at: SIMD3<Float>) {
            let b = SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: CGFloat(r))
            b.materials = [m]
            let n = SCNNode(geometry: b)
            n.simdPosition = at
            zip.addChildNode(n)
        }
        // The lining side is -z.
        box(length + 0.012, 0.014, 0.0012, 0.0005, tape, [0, 0, -0.0007])
        box(length, 0.0042, 0.0016, 0.0006, kit.metal, [0, 0, -0.0016])
        // Slider and pull, at one end.
        box(0.013, 0.011, 0.004, 0.0018, kit.metal, [length / 2 - 0.012, 0, -0.0028])
        box(0.009, 0.024, 0.0018, 0.0009, kit.metal, [length / 2 - 0.012, -0.016, -0.0047])
        // Stitched frame round the zip.
        var outline: [SIMD3<Float>] = []
        let hx = length / 2 + 0.014, hy: Float = 0.013
        outline = [[-hx, -hy, -0.0004], [hx, -hy, -0.0004], [hx, hy, -0.0004], [-hx, hy, -0.0004], [-hx, -hy, -0.0004]]
        let st = Mesh.stitches(along: outline, normals: Array(repeating: [0, 0, -1], count: outline.count),
                               spacing: Quilting.stitchSpacing, length: 0.0085, width: 0.0024, height: 0.0012, slant: 0)
        st.materials = [kit.thread]
        zip.addChildNode(SCNNode(geometry: st))
        kit.root.addChildNode(zip)
    }

    // MARK: - Strap

    /// Two loops of chain, each from one grommet up over the hand and down to
    /// the other, a leather ribbon woven through every link.
    private func buildStrap(_ kit: BagKit) {
        let link = Chain.link(length: 0.043, width: 0.031, wire: 0.0042)
        var links: [RawMesh] = []
        var ribbons: [RawMesh] = []
        for strand in 0..<2 {
            let z: Float = strand == 0 ? 0.011 : -0.011
            let apex = hangTop - 0.016 - (strand == 0 ? 0 : 0.05)
            let path = Chain.strandPath(apex: apex, z: z, radius: strand == 0 ? 0.06 : 0.055)
            let (pts, tangents) = Chain.resample(path, spacing: 0.0285)
            let (l, r) = Chain.build(link: link, points: pts, tangents: tangents, phase: strand)
            links.append(l)
            ribbons.append(r)
        }
        let chain = SCNNode(geometry: Quilting.merge(links).geometry())
        chain.geometry?.materials = [kit.metal]
        kit.root.addChildNode(chain)
        let ribbon = SCNNode(geometry: Quilting.merge(ribbons).geometry())
        ribbon.geometry?.materials = [kit.trim]
        kit.root.addChildNode(ribbon)

        // Grommets on the gussets, near the top.
        for side: Float in [-1, 1] {
            let ringG = SCNTorus(ringRadius: 0.0135, pipeRadius: 0.0042)
            ringG.ringSegmentCount = 40
            ringG.pipeSegmentCount = 12
            ringG.materials = [kit.metal]
            let g = SCNNode(geometry: ringG)
            g.simdPosition = [side * (Self.W / 2 + 0.002), Body.eyeY, 0]
            g.simdEulerAngles = [0, 0, .pi / 2]
            g.simdScale = [1, 0.7, 1]
            kit.root.addChildNode(g)
            let hole = SCNCylinder(radius: 0.0095, height: 0.002)
            let dark = SCNMaterial()
            dark.diffuse.contents = NSColor(white: 0.03, alpha: 1)
            dark.lightingModel = .constant
            hole.materials = [dark]
            let hn = SCNNode(geometry: hole)
            hn.simdPosition = [side * (Self.W / 2 + 0.0002), Body.eyeY, 0]
            hn.simdEulerAngles = [0, 0, .pi / 2]
            kit.root.addChildNode(hn)
        }
    }
}

// MARK: - Flap cut

/// One flap: a strip of leather in (x across, s along from where it leaves
/// the back), bent over a profile of straight runs and folds. Opening only
/// changes how far each fold is bent.
struct FlapCut {
    var width: Float
    var corner: Float
    var thickness: Float
    /// Thickness ramps up from nothing over this much of the start.
    var taper: Float
    /// Where it starts: height and z of its inner face, heading up.
    var anchorY: Float
    var anchorZ: Float
    var rise: Float
    var backFold: Float
    var lid: Float
    var frontFold: Float
    var drop: Float
    /// Fold angles when closed and open, and how far the drop curls open.
    var lean: Float
    var openBack: Float
    var openFront: Float
    var cols: Int
    var rows: Int
    var stitchPerimeter: Bool

    var length: Float { rise + backFold + lid + frontFold + drop }

    static let lockSigma: Float = 0.024

    /// The outer, quilted flap.
    static let outer: FlapCut = {
        let H = ClassicFlap.H, D = ClassicFlap.D
        let top: Float = 0.0095, front: Float = 0.0195, c: Float = 0.025
        let rB: Float = 0.022
        let anchorY = H - 0.045
        let rise = H + top - anchorY - rB
        let lidStart = -D / 2 - 0.0002 + rB
        let rF = c + top
        let lidEnd = D / 2 + front - rF
        return FlapCut(width: 0.858, corner: 0.05, thickness: 0.0105, taper: 0.03,
                       anchorY: anchorY, anchorZ: -D / 2 - 0.0002, rise: rise,
                       backFold: rB * .pi / 2, lid: lidEnd - lidStart, frontFold: rF * .pi / 2,
                       drop: (H + top - rF) - 0.152, lean: 0.016, openBack: -0.98, openFront: 0.32,
                       cols: 144, rows: 122, stitchPerimeter: false)
    }()

    /// The inner, smooth flap: sewn inside the back wall, shorter.
    static let inner: FlapCut = {
        let H = ClassicFlap.H, D = ClassicFlap.D
        let top: Float = 0.0022, front: Float = 0.0125, c: Float = 0.025
        let rB: Float = 0.012
        let thick: Float = 0.0055
        let anchorZ = -D / 2 + 0.0145 + thick + 0.0008
        let anchorY = H - 0.032
        let rise = H + top - anchorY - rB
        let lidStart = anchorZ + rB
        let rF = c + top
        let lidEnd = D / 2 + front - rF
        return FlapCut(width: 0.836, corner: 0.035, thickness: thick, taper: 0,
                       anchorY: anchorY, anchorZ: anchorZ, rise: rise,
                       backFold: rB * .pi / 2, lid: lidEnd - lidStart, frontFold: rF * .pi / 2,
                       drop: 0.19, lean: 0.012, openBack: -0.3, openFront: 0.5,
                       cols: 96, rows: 84, stitchPerimeter: true)
    }()

    /// Fold angles at opening progress t.
    func folds(_ t: Float) -> (back: Float, front: Float, curl: Float) {
        let lift = t
        let unfold = smoothstep(0.12, 1, t)
        let back = Float.pi / 2 + (openBack - .pi / 2) * lift
        let front = (Float.pi / 2 + lean) + (openFront - .pi / 2 - lean) * unfold
        // The drop relaxes into a gentle backward curl once it's off the bag.
        return (back, front, -0.3 * smoothstep(0.4, 1, t))
    }

    /// Point on the inner face's centre line, and its heading (0 = up, π/2 = forward).
    func profile(_ s: Float, open t: Float) -> (p: SIMD2<Float>, psi: Float) {
        let f = folds(t)
        let parts: [(Float, Float)] = [(rise, 0), (backFold, f.back), (lid, 0), (frontFold, f.front), (drop, f.curl)]
        var p = SIMD2<Float>(anchorY, anchorZ)
        var psi: Float = 0
        var rest = max(0, s)
        for (i, (len, turn)) in parts.enumerated() {
            let last = i == parts.count - 1
            let step = last ? rest : min(rest, len)
            let k = turn / len
            if abs(k) < 1e-5 {
                p += SIMD2(cos(psi), sin(psi)) * step
            } else {
                let psi2 = psi + k * step
                p += SIMD2(sin(psi2) - sin(psi), cos(psi) - cos(psi2)) / k
                psi = psi2
            }
            rest -= step
            if rest <= 0 { break }
        }
        return (p, psi)
    }

    func halfWidth(_ s: Float) -> Float {
        // Where it leaves the back panel it's no wider than the panel.
        if taper > 0 && s < rise + backFold {
            let t = smoothstep(0, rise + backFold, s)
            return width / 2 - 0.016 * (1 - t)
        }
        let edge = length - corner
        guard s > edge else { return width / 2 }
        let d = min(corner, s - edge)
        return width / 2 - corner + (corner * corner - d * d).squareRoot()
    }

    func frame(open t: Float, at d: SIMD2<Float>) -> SheetFrame {
        let (p, psi) = profile(d.y, open: t)
        let n = SIMD3<Float>(0, sin(psi), -cos(psi))
        return SheetFrame(p: SIMD3(d.x, p.x, p.y), n: n, tx: [1, 0, 0], ts: [0, cos(psi), sin(psi)])
    }

    func edgeDistance(_ d: SIMD2<Float>) -> Float {
        min(halfWidth(d.y) - abs(d.x), length - d.y)
    }

    /// The mesh, and a frame on it at `frameAt` (default the lock): on the
    /// outer face for the lock, on the lining for anything else.
    func mesh(open t: Float, quilt: DiamondQuilt?, lockAt lockS: Float?, frameAt: Float? = nil) -> (RawMesh, simd_float4x4) {
        let S = length
        let lockFade: (SIMD2<Float>) -> Float = { d in
            guard let lockS else { return 1 }
            let r = ((d.x / 0.064) * (d.x / 0.064) + ((d.y - lockS) / 0.042) * ((d.y - lockS) / 0.042)).squareRoot()
            return smoothstep(0.8, 1.3, r)
        }
        var lines: [[SIMD2<Float>]] = []
        if let quilt {
            lines = quilt.lines(from: [-width / 2, 0], to: [width / 2, S]) { q in
                let d = SIMD2<Float>(q.x, S - q.y)
                guard d.y > 0.003 && edgeDistance(d) > 0.011 else { return false }
                if let lockS, abs(d.x) < 0.062 && abs(d.y - lockS) < 0.04 { return false }
                return true
            }.map { $0.map { SIMD2<Float>($0.x, S - $0.y) } }
        }
        if stitchPerimeter {
            // Edge stitching round the visible part of a smooth flap.
            let inset: Float = 0.0075
            let from = rise + backFold
            var path: [SIMD2<Float>] = []
            for s in stride(from: from, through: S - inset, by: 0.004) { path.append([-(halfWidth(s) - inset), s]) }
            for x in stride(from: -(halfWidth(S - inset) - inset), through: halfWidth(S - inset) - inset, by: 0.004) {
                path.append([x, S - inset])
            }
            for s in stride(from: S - inset, through: from, by: -0.004) { path.append([halfWidth(s) - inset, s]) }
            lines.append(path)
        }
        let spec = SheetSpec(
            cols: cols, rows: rows,
            dev: { i, j in
                let s = S * Float(j) / Float(rows)
                return [halfWidth(s) * (2 * Float(i) / Float(cols) - 1), s]
            },
            cell: { d in
                [(d.x / halfWidth(d.y) + 1) / 2 * Float(cols), d.y / S * Float(rows)]
            },
            frame: { d in frame(open: t, at: d) },
            thickness: { d in
                taper > 0 ? thickness * smoothstep(0, taper, d.y) : thickness
            },
            height: { d in
                guard let quilt else { return 0 }
                return quilt.height([d.x, S - d.y]) * smoothstep(0.003, 0.016, edgeDistance(d)) * lockFade(d)
            },
            texcoord: { d in [d.x, S - d.y] },
            lines: lines)
        let m = Quilting.sheet(spec)
        // The lock plate's seat: on the outer face, x across, y up the drop.
        let f = frame(open: t, at: [0, frameAt ?? lockS ?? S])
        let p = frameAt == nil ? f.p + f.n * thickness : f.p
        let up = -f.ts
        let m4 = simd_float4x4(columns: (SIMD4(f.tx, 0), SIMD4(up, 0), SIMD4(f.n, 0), SIMD4(p, 1)))
        return (m, m4)
    }
}

// MARK: - Quilting

/// Diamond quilting: two families of stitch lines crossing, each diamond
/// puffed up between them. Coordinates are true size on the leather.
struct DiamondQuilt {
    /// Diamond width and height (point to point).
    var across: Float
    var tall: Float
    /// A diamond vertex.
    var origin: SIMD2<Float>
    var puff: Float
    /// Lower is puffier with sharper creases.
    var softness: Float

    func lattice(_ p: SIMD2<Float>) -> SIMD2<Float> {
        let d = p - origin
        let a = d.x / across, b = d.y / tall
        return [a + b, a - b]
    }

    func point(_ a: Float, _ b: Float) -> SIMD2<Float> {
        origin + SIMD2((a + b) / 2 * across, (a - b) / 2 * tall)
    }

    func height(_ p: SIMD2<Float>) -> Float {
        let l = lattice(p)
        return puff * pillow(l.x) * pillow(l.y)
    }

    private func pillow(_ v: Float) -> Float {
        let f = v - v.rounded(.down)
        return pow(max(0, 4 * f * (1 - f)), softness)
    }

    /// The stitch lines crossing a rectangle, cut into runs where `keep` holds.
    func lines(from lo: SIMD2<Float>, to hi: SIMD2<Float>, keep: (SIMD2<Float>) -> Bool) -> [[SIMD2<Float>]] {
        let corners = [lo, hi, SIMD2(lo.x, hi.y), SIMD2(hi.x, lo.y)].map(lattice)
        let aLo = corners.map(\.x).min()!, aHi = corners.map(\.x).max()!
        let bLo = corners.map(\.y).min()!, bHi = corners.map(\.y).max()!
        let side = ((across / 2) * (across / 2) + (tall / 2) * (tall / 2)).squareRoot()
        let dt = 0.003 / side
        var out: [[SIMD2<Float>]] = []
        func trace(_ at: (Float) -> SIMD2<Float>, _ t0: Float, _ t1: Float) {
            var run: [SIMD2<Float>] = []
            var t = t0
            while t <= t1 {
                let p = at(t)
                if p.x >= lo.x && p.x <= hi.x && p.y >= lo.y && p.y <= hi.y && keep(p) {
                    run.append(p)
                } else {
                    if run.count > 3 { out.append(run) }
                    run = []
                }
                t += dt
            }
            if run.count > 3 { out.append(run) }
        }
        for k in Int(aLo.rounded(.up))...Int(aHi.rounded(.down)) {
            trace({ point(Float(k), $0) }, bLo, bHi)
        }
        for k in Int(bLo.rounded(.up))...Int(bHi.rounded(.down)) {
            trace({ point($0, Float(k)) }, aLo, aHi)
        }
        return out
    }
}

struct SheetFrame {
    var p: SIMD3<Float>
    /// Outward from the outer face.
    var n: SIMD3<Float>
    var tx: SIMD3<Float>
    var ts: SIMD3<Float>
}

/// A piece of leather laid over a surface: outer face (thickness plus
/// quilting), inner face, a rolled edge all round, and quilting stitches.
struct SheetSpec {
    var cols: Int
    var rows: Int
    /// Grid vertex → developed (true-size) coordinates.
    var dev: (Int, Int) -> SIMD2<Float>
    /// Developed coordinates → fractional grid position.
    var cell: (SIMD2<Float>) -> SIMD2<Float>
    var frame: (SIMD2<Float>) -> SheetFrame
    var thickness: (SIMD2<Float>) -> Float
    var height: (SIMD2<Float>) -> Float
    var texcoord: (SIMD2<Float>) -> SIMD2<Float>
    var lines: [[SIMD2<Float>]]
}

enum Quilting {
    static let stitchSpacing: Float = 0.0128

    /// Elements: outer face, inner face, rolled edge, stitches.
    static func sheet(_ s: SheetSpec) -> RawMesh {
        let C = s.cols + 1, R = s.rows + 1
        var devs: [SIMD2<Float>] = []
        devs.reserveCapacity(C * R)
        for j in 0..<R { for i in 0..<C { devs.append(s.dev(i, j)) } }
        let frames = devs.map(s.frame)
        let N = devs.count
        var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        pos.reserveCapacity(N * 2)
        let e: Float = 0.0012
        func g(_ q: SIMD2<Float>) -> Float { s.thickness(q) + s.height(q) }
        for k in 0..<N {
            let d = devs[k], f = frames[k]
            let gx = (g(d + SIMD2(e, 0)) - g(d - SIMD2(e, 0))) / (2 * e)
            let gs = (g(d + SIMD2(0, e)) - g(d - SIMD2(0, e))) / (2 * e)
            pos.append(f.p + f.n * g(d))
            nrm.append(simd_normalize(f.n - gx * f.tx - gs * f.ts))
            uv.append(s.texcoord(d))
        }
        for k in 0..<N {
            pos.append(frames[k].p)
            nrm.append(-frames[k].n)
            uv.append(devs[k])
        }
        func grid(_ off: Int) -> [UInt32] {
            var idx: [UInt32] = []
            idx.reserveCapacity(s.rows * s.cols * 6)
            for j in 0..<s.rows {
                for i in 0..<s.cols {
                    let a = UInt32(off + j * C + i), b = a + 1, c = a + UInt32(C), d = c + 1
                    idx += [a, b, c, b, d, c]
                }
            }
            return idx
        }
        var outer = grid(0)
        Mesh.orient(&outer, pos, normals: nrm)
        var inner = grid(N)
        Mesh.orient(&inner, pos, normals: nrm)

        // Rolled edge: a half-round from the outer face to the inner one.
        var loop: [(Int, Int)] = []
        for i in 0..<C { loop.append((i, 0)) }
        for j in 1..<R { loop.append((C - 1, j)) }
        for i in stride(from: C - 2, through: 0, by: -1) { loop.append((i, R - 1)) }
        for j in stride(from: R - 2, through: 1, by: -1) { loop.append((0, j)) }
        let M = 6
        let rollStart = pos.count
        var arc: Float = 0
        for (li, (i, j)) in loop.enumerated() {
            let k = j * C + i
            let prev = loop[(li + loop.count - 1) % loop.count], next = loop[(li + 1) % loop.count]
            let t = devs[next.1 * C + next.0] - devs[prev.1 * C + prev.0]
            var perp = simd_length(t) > 1e-7 ? simd_normalize(SIMD2(t.y, -t.x)) : SIMD2<Float>(0, 1)
            let ii = min(max(i, 1), C - 2), jj = min(max(j, 1), R - 2)
            if simd_dot(perp, devs[k] - devs[jj * C + ii]) < 0 { perp = -perp }
            let f = frames[k]
            let E = simd_normalize(perp.x * f.tx + perp.y * f.ts)
            let O = pos[k], I = pos[N + k]
            let r = simd_distance(O, I) / 2
            let A = r > 1e-6 ? (O - I) / (2 * r) : f.n
            let mid = (O + I) / 2
            if li > 0 { arc += simd_distance(O, pos[prev.1 * C + prev.0]) }
            for m in 0...M {
                let phi = Float.pi * Float(m) / Float(M)
                let dir = cos(phi) * A + sin(phi) * E
                pos.append(mid + r * dir)
                nrm.append(dir)
                uv.append([arc, phi * r])
            }
        }
        var roll: [UInt32] = []
        for li in 0..<loop.count {
            let a = UInt32(rollStart + li * (M + 1)), b = UInt32(rollStart + ((li + 1) % loop.count) * (M + 1))
            for m in 0..<UInt32(M) {
                roll += [a + m, b + m, a + m + 1, b + m, b + m + 1, a + m + 1]
            }
        }
        Mesh.orient(&roll, pos, normals: nrm)

        var mesh = RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [outer, inner, roll])
        let st = stitches(s.lines, grid: (Array(pos[0..<N]), Array(nrm[0..<N]), C, R), cell: s.cell)
        let base = UInt32(mesh.pos.count)
        mesh.pos += st.pos
        mesh.nrm += st.nrm
        mesh.uv += st.uv
        mesh.elements.append(st.elements[0].map { $0 + base })
        return mesh
    }

    /// Stitches along lines given in a grid's own coordinates, sat on the
    /// grid's surface as built (so they lie in the creases, not under them).
    static func stitches(_ lines: [[SIMD2<Float>]], grid: ([SIMD3<Float>], [SIMD3<Float>], Int, Int),
                         cell: (SIMD2<Float>) -> SIMD2<Float>) -> RawMesh {
        let (gp, gn, C, R) = grid
        var parts: [RawMesh] = []
        for line in lines where line.count >= 2 {
            var path: [SIMD3<Float>] = [], norms: [SIMD3<Float>] = []
            var length: Float = 0
            for (i, d) in line.enumerated() {
                if i > 0 { length += simd_distance(d, line[i - 1]) }
                let c = cell(d)
                let fi = min(max(c.x, 0), Float(C - 1) - 1e-3), fj = min(max(c.y, 0), Float(R - 1) - 1e-3)
                let i0 = Int(fi), j0 = Int(fj)
                let wi = fi - Float(i0), wj = fj - Float(j0)
                let k00 = j0 * C + i0, k10 = k00 + 1, k01 = k00 + C, k11 = k01 + 1
                func mix(_ v: [SIMD3<Float>]) -> SIMD3<Float> {
                    let lo: SIMD3<Float> = simd_mix(v[k00], v[k10], SIMD3(repeating: wi))
                    let hi: SIMD3<Float> = simd_mix(v[k01], v[k11], SIMD3(repeating: wi))
                    return simd_mix(lo, hi, SIMD3(repeating: wj))
                }
                let p = mix(gp)
                let n = simd_normalize(mix(gn))
                path.append(p + n * 0.0006)
                norms.append(n)
            }
            let count = max(1, Int((length / stitchSpacing).rounded()))
            parts.append(Mesh.stitchesMesh(along: path, normals: norms, spacing: stitchSpacing, length: 0.0088,
                                           width: 0.0024, height: 0.0014, slant: 0, count: count))
        }
        return merge(parts)
    }

    /// Everything in one element.
    static func merge(_ parts: [RawMesh]) -> RawMesh {
        var out = RawMesh(pos: [], nrm: [], uv: [], elements: [[]])
        for p in parts {
            let base = UInt32(out.pos.count)
            out.pos += p.pos
            out.nrm += p.nrm
            out.uv += p.uv
            for el in p.elements { out.elements[0] += el.map { $0 + base } }
        }
        return out
    }
}

// MARK: - Body ring

/// The body's cross-section, evenly spaced by arc length. u is the arc
/// distance from the front centre (towards −x), as `Mesh.ring` measures it.
struct BodyRing {
    let pts: [SIMD2<Float>]
    let u0: Float
    let du: Float
    let perimeter: Float
    /// u of the four corner seams.
    let corners: [Float]
    /// Arc from a panel's centre to its corner seam.
    let cornerArc: Float

    init(_ s: Mesh.Section, samples: Int = 1440) {
        let r = Mesh.ring(s, segments: samples)
        pts = r.map(\.0)
        u0 = r[0].1 - r[samples / 4].1
        perimeter = r[samples].1 - r[0].1
        du = perimeter / Float(samples)
        // The seam is where the outline turns 45°.
        var best: (Float, Float) = (1e9, 0)
        for (p, u) in r.map({ ($0.0, $0.1 - r[samples / 4].1) }) where p.x > 0 && p.y > 0 {
            let d = abs(p.x / (s.w / 2) - p.y / (s.d / 2))
            if d < best.0 { best = (d, u) }
        }
        let c = abs(best.1)
        cornerArc = c
        let P = perimeter
        corners = [-c, c, P / 2 - c, P / 2 + c].map { u in
            var w = u
            let lo = r[0].1 - r[samples / 4].1
            while w < lo { w += P }
            while w >= lo + P { w -= P }
            return w
        }
    }

    func wrap(_ u: Float) -> Float {
        var w = (u - u0).truncatingRemainder(dividingBy: perimeter)
        if w < 0 { w += perimeter }
        return w + u0
    }

    func sample(_ u: Float) -> (p: SIMD2<Float>, t: SIMD2<Float>, n: SIMD2<Float>) {
        let f = (wrap(u) - u0) / du
        let n = pts.count - 1
        let i = min(n - 1, max(0, Int(f)))
        let w = f - Float(i)
        let p = pts[i] + (pts[i + 1] - pts[i]) * w
        let t = simd_normalize(pts[i + 1] - pts[i])
        var nn = SIMD2<Float>(t.y, -t.x)
        if simd_dot(nn, p) < 0 { nn = -nn }
        return (p, t, nn)
    }
}

// MARK: - Keyed mesh

/// Like `BlendedMesh`, but through a run of shapes: each frame blends the
/// two nearest. Only rebuilt while the weight changes (opening, closing).
final class KeyedMesh {
    /// Positions and normals of each key (texture coordinates are shared).
    private let keys: [(pos: [SIMD3<Float>], nrm: [SIMD3<Float>])]
    private let frames: [simd_float4x4]
    private let elements: [SCNGeometryElement]
    private let texcoords: SCNGeometrySource
    private let materials: [SCNMaterial]
    let node = SCNNode()
    private(set) var frame = matrix_identity_float4x4
    private var at: Float = -1

    init(_ keys: [RawMesh], frames: [simd_float4x4] = [], materials: [SCNMaterial]) {
        self.keys = keys.map { ($0.pos, $0.nrm) }
        self.frames = frames
        self.materials = materials
        let a = keys[0]
        elements = a.elements.map { SCNGeometryElement(indices: $0, primitiveType: .triangles) }
        texcoords = SCNGeometrySource(
            data: a.uv.withUnsafeBytes { Data($0) }, semantic: .texcoord, vectorCount: a.uv.count,
            usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4,
            dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride)
        set(0)
    }

    func set(_ t: Float) {
        let t = min(1, max(0, t))
        guard abs(t - at) > 1e-4 else { return }
        at = t
        let f = t * Float(keys.count - 1)
        let i = min(keys.count - 2, Int(f))
        let w = f - Float(i)
        let a = keys[i], b = keys[i + 1]
        var pos = a.pos, nrm = a.nrm
        if w > 1e-4 {
            pos.withUnsafeMutableBufferPointer { p in
                b.pos.withUnsafeBufferPointer { q in
                    for k in p.indices { p[k] += (q[k] - p[k]) * w }
                }
            }
            nrm.withUnsafeMutableBufferPointer { p in
                b.nrm.withUnsafeBufferPointer { q in
                    for k in p.indices { p[k] = simd_normalize(p[k] + (q[k] - p[k]) * w) }
                }
            }
        }
        if !frames.isEmpty {
            let fa = frames[i], fb = frames[i + 1]
            let qa = simd_quatf(fa), qb = simd_quatf(fb)
            var m = simd_float4x4(simd_slerp(qa, qb, w))
            m.columns.3 = fa.columns.3 + (fb.columns.3 - fa.columns.3) * w
            frame = m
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

// MARK: - Chain

enum Chain {
    /// A flat oval link (stadium-shaped wire loop), long axis x, flat in xy.
    static func link(length: Float, width: Float, wire: Float) -> RawMesh {
        let r = width / 2 - wire
        let straight = length - width
        // Centre line with its in-plane outward direction.
        var loop: [(SIMD2<Float>, SIMD2<Float>)] = []
        let n = 12
        for i in 0..<n {
            let a = -Float.pi / 2 + Float.pi * Float(i) / Float(n)
            loop.append((SIMD2(straight / 2 + r * cos(a), r * sin(a)), SIMD2(cos(a), sin(a))))
        }
        for i in 0..<n {
            let a = Float.pi / 2 + Float.pi * Float(i) / Float(n)
            loop.append((SIMD2(-straight / 2 + r * cos(a), r * sin(a)), SIMD2(cos(a), sin(a))))
        }
        let sides = 8
        let flat: Float = 0.62
        var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = []
        for (c, m) in loop {
            for k in 0..<sides {
                let phi = 2 * Float.pi * Float(k) / Float(sides)
                let dir = SIMD3<Float>(cos(phi) * m.x, cos(phi) * m.y, sin(phi))
                pos.append([c.x + wire * dir.x, c.y + wire * dir.y, wire * dir.z * flat])
                nrm.append(simd_normalize(SIMD3(dir.x, dir.y, dir.z / flat)))
            }
        }
        var idx: [UInt32] = []
        let L = loop.count
        for i in 0..<L {
            for k in 0..<sides {
                let a = UInt32(i * sides + k), b = UInt32(i * sides + (k + 1) % sides)
                let c = UInt32(((i + 1) % L) * sides + k), d = UInt32(((i + 1) % L) * sides + (k + 1) % sides)
                idx += [a, b, c, b, d, c]
            }
        }
        Mesh.orient(&idx, pos, normals: nrm)
        return RawMesh(pos: pos, nrm: nrm, uv: Array(repeating: .zero, count: pos.count), elements: [idx])
    }

    /// From one grommet, up the gusset, over the flap's corner, round the
    /// hand and down to the other grommet.
    static func strandPath(apex: Float, z: Float, radius R: Float) -> [SIMD3<Float>] {
        let W = ClassicFlap.W, H = ClassicFlap.H
        let eye = SIMD2<Float>(W / 2 + 0.0165, ClassicFlap.Body.eyeY + 0.03)
        let hook = SIMD2<Float>(W / 2 + 0.003, ClassicFlap.Body.eyeY + 0.004)
        let corner = SIMD2<Float>(W / 2 + 0.019, H + 0.034)
        let centre = SIMD2<Float>(0, apex - R)
        // Tangent from the corner to the top circle, on the outside.
        let q = SIMD2<Float>(-corner.x, corner.y) - centre
        let d = simd_length(q)
        let alpha = acos(min(1, R / d))
        let theta = atan2(q.y, q.x)
        var tangentAngle = theta - alpha
        if tangentAngle < -.pi { tangentAngle += 2 * .pi }
        var left: [SIMD2<Float>] = []
        let e = SIMD2<Float>(-eye.x, eye.y), c = SIMD2<Float>(-corner.x, corner.y)
        let tp = centre + R * SIMD2(cos(tangentAngle), sin(tangentAngle))
        // Eyelet → corner, rounded over the corner with a quadratic.
        let fillet: Float = 0.045
        let inDir = simd_normalize(c - e), outDir = simd_normalize(tp - c)
        let p0 = c - inDir * fillet, p2 = c + outDir * fillet
        let h = SIMD2<Float>(-hook.x, hook.y)
        for i in 0..<6 { left.append(h + (e - h) * Float(i) / 6) }
        for i in 0...20 { left.append(e + (p0 - e) * Float(i) / 20) }
        for i in 1...16 {
            let t = Float(i) / 16
            left.append((1 - t) * (1 - t) * p0 + 2 * (1 - t) * t * c + t * t * p2)
        }
        let straight = Int(simd_distance(p2, tp) / 0.004)
        for i in 1...max(1, straight) { left.append(p2 + (tp - p2) * Float(i) / Float(max(1, straight))) }
        // Over the top.
        var top: [SIMD2<Float>] = []
        let steps = 60
        for i in 1..<steps {
            let ang = tangentAngle + (Float.pi - 2 * tangentAngle) * Float(i) / Float(steps)
            top.append(centre + R * SIMD2(cos(ang), sin(ang)))
        }
        let right = left.reversed().map { SIMD2<Float>(-$0.x, $0.y) }
        let all = left + top + right
        // Strands sit a little apart in depth, closing in at the grommets.
        return all.map { p in
            let near = smoothstep(ClassicFlap.H + 0.02, ClassicFlap.Body.eyeY + 0.01, p.y)
            return SIMD3<Float>(p.x, p.y, z * (1 - 0.6 * near))
        }
    }

    static func resample(_ path: [SIMD3<Float>], spacing: Float) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        var lengths: [Float] = [0]
        for i in 1..<path.count { lengths.append(lengths[i - 1] + simd_distance(path[i], path[i - 1])) }
        let total = lengths.last!
        let n = Int(total / spacing)
        let step = total / Float(n)
        var pts: [SIMD3<Float>] = [], tans: [SIMD3<Float>] = []
        var j = 0
        for k in 0...n {
            let target = Float(k) * step
            while j < path.count - 2 && lengths[j + 1] < target { j += 1 }
            let f = (target - lengths[j]) / max(1e-6, lengths[j + 1] - lengths[j])
            pts.append(path[j] + (path[j + 1] - path[j]) * min(1, max(0, f)))
            tans.append(simd_normalize(path[j + 1] - path[j]))
        }
        // Smooth tangents a little so links follow the curve.
        var smooth = tans
        for i in 1..<(tans.count - 1) { smooth[i] = simd_normalize(tans[i - 1] + 2 * tans[i] + tans[i + 1]) }
        return (pts, smooth)
    }

    /// Links at every point, alternately tilted like a pressed curb chain,
    /// and the leather ribbon threaded through them.
    static func build(link: RawMesh, points: [SIMD3<Float>], tangents: [SIMD3<Float>], phase: Int) -> (RawMesh, RawMesh) {
        var links: [RawMesh] = []
        let facing = SIMD3<Float>(0, 0, 1)
        for (i, (c, t)) in zip(points, tangents).enumerated() {
            let w = simd_normalize(simd_cross(facing, t))
            let n = simd_cross(t, w)
            let tilt: Float = (i + phase) % 2 == 0 ? 0.5 : -0.5
            let w2 = cos(tilt) * w + sin(tilt) * n
            let n2 = -sin(tilt) * w + cos(tilt) * n
            var m = link
            for k in m.pos.indices {
                let p = m.pos[k], q = m.nrm[k]
                m.pos[k] = c + t * p.x + w2 * p.y + n2 * p.z
                m.nrm[k] = simd_normalize(t * q.x + w2 * q.y + n2 * q.z)
            }
            links.append(m)
        }
        // Ribbon: in through one link, out through the next.
        var path: [SIMD3<Float>] = [], norms: [SIMD3<Float>] = []
        for i in 0..<points.count {
            let t = tangents[i]
            let w = simd_normalize(simd_cross(facing, t))
            let n = simd_cross(t, w)
            path.append(points[i])
            norms.append(n)
            if i + 1 < points.count {
                let side: Float = (i + phase) % 2 == 0 ? 1 : -1
                path.append((points[i] + points[i + 1]) / 2 + n * side * 0.0026)
                norms.append(n)
            }
        }
        return (merge(links), ribbon(path, normals: norms, width: 0.019, thickness: 0.0034))
    }

    static func merge(_ parts: [RawMesh]) -> RawMesh { Quilting.merge(parts) }

    /// A flat strip with a rectangular section swept along a path.
    static func ribbon(_ path: [SIMD3<Float>], normals: [SIMD3<Float>], width: Float, thickness: Float) -> RawMesh {
        var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        var idx: [UInt32] = []
        var length: Float = 0
        let n = path.count
        var frames: [(SIMD3<Float>, SIMD3<Float>)] = []
        for i in 0..<n {
            let t = simd_normalize(path[min(n - 1, i + 1)] - path[max(0, i - 1)])
            var up = normals[i]
            up = simd_normalize(up - simd_dot(up, t) * t)
            frames.append((up, simd_cross(t, up)))
        }
        // Four faces: front, back, two edges.
        let faces: [(Float, Float, Bool)] = [(1, 0, true), (-1, 0, true), (0, 1, false), (0, -1, false)]
        for (fu, fs, broad) in faces {
            let start = pos.count
            length = 0
            for i in 0..<n {
                if i > 0 { length += simd_distance(path[i], path[i - 1]) }
                let (up, side) = frames[i]
                let normal = fu * up + fs * side
                let centre = path[i] + normal * (broad ? thickness / 2 : width / 2)
                let across = broad ? side * (width / 2) : up * (thickness / 2)
                pos.append(centre - across); nrm.append(normal); uv.append([length, 0])
                pos.append(centre + across); nrm.append(normal); uv.append([length, broad ? width : thickness])
            }
            for i in 0..<(n - 1) {
                let a = UInt32(start + i * 2)
                idx += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
            }
        }
        Mesh.orient(&idx, pos, normals: nrm)
        return RawMesh(pos: pos, nrm: nrm, uv: uv, elements: [idx])
    }
}
