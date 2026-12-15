import SceneKit
import simd

/// The pillow shoulder bag, 26 cm (about 26.7 × 14.6 × 7.6 cm with the puff):
/// a soft box of padded nappa, a fat cushion of a flap folding over the top
/// and down the front, a magnetic snap under it, a plain metal bar plaque on
/// the flap, and a short padded strap clipped to rings on the side gussets.
///
/// Opening: the magnet lets go, the cushion lifts and unrolls back behind the
/// bag (soft leather: it straightens as it goes and droops a little at the
/// end), then the mouth widens.
final class Tabby: BagDesign {
    let hangTop: Float = TabbyShape.strapApex
    /// The left strap ring, on the gusset.
    var charmMount: CharmMount { CharmMount(position: TabbyShape.ringBase(-1) + SIMD3(0.035, -0.01, 0.12), side: 0, lean: 0.3) }
    let displayScale: Float = 1.2
    let mouthY: Float = 0.27
    let dropStartY: Float = 0.95

    private var bodyParts: [BlendedMesh] = []
    private var flapParts: [BlendedMesh] = []
    private let flap = SCNNode()
    private let plaque = SCNNode()
    private let turnPiece = SCNNode()
    private var plaqueFrames: [simd_float4x4] = []

    func build(_ kit: BagKit) {
        buildBody(kit)
        buildFlap(kit)
        buildStrap(kit)
    }

    func pose(_ pose: BagPose) {
        let a = pose.open
        let lift = smoothstep(0.04, 0.62, a)
        let mouth = smoothstep(0.4, 1, a)
        // The magnet lets go with a small pop before the flap rises.
        let pop = smoothstep(0, 0.08, a) * (1 - smoothstep(0.08, 0.3, a))
        for part in bodyParts { part.set(mouth, full: pose.full) }
        let bend = 4 * lift * (1 - lift)
        for part in flapParts { part.set(lift, full: bend) }
        flap.simdPosition = TabbyShape.hinge + SIMD3(0, 0.004 * pop, -TabbyShape.hingeSpread * mouth + 0.006 * pop)
        // Closed, the flap breathes a little when the bag is jerked (the magnet
        // lets it lift, never sink), and rides up over a stuffed bag.
        let rise = min(0, pose.flapFlex) * 0.6 - 0.2 * pose.full
        flap.simdEulerAngles = [rise * (1 - lift), 0, 0]
        plaque.simdTransform = TabbyShape.blendFrame(plaqueFrames, lift)
        // The turn-piece swings upright to release.
        turnPiece.simdEulerAngles = [0, 0, .pi / 2 * smoothstep(0, 0.1, a)]
    }

    // MARK: - Body

    private func buildBody(_ kit: BagKit) {
        let states: [TabbyShape.State] = [.closed, .open, .full]
        let meshes = states.map { state in
            Mesh.bagBodyMesh(TabbyShape.sections(state), segments: 176, inset: 0.024, liningFrom: 0.12,
                             relief: { TabbyShape.relief($0, state) })
        }
        let body = BlendedMesh(meshes[0], meshes[1], full: meshes[2], materials: [kit.leather, kit.interior])
        kit.root.addChildNode(body.node)
        bodyParts.append(body)

        // Front and back panels are set into a gusset that runs down one side,
        // under the base and up the other: a rolled seam all round, with a row
        // of saddle stitching on the panel just inside it.
        for sz: Float in [-1, 1] {
            for (inset, isStitch) in [(Float(0), false), (Float(0.014), true)] {
                let parts = states.map { state -> RawMesh in
                    let (path, normals) = TabbyShape.panelSeam(sz: sz, inset: inset, state)
                    if isStitch {
                        let lifted = zip(path, normals).map { $0 + $1 * 0.0006 }
                        return Mesh.stitchesMesh(along: lifted, normals: normals, spacing: 0.012,
                                                 length: 0.0095, width: 0.0036, height: 0.0028, count: 120)
                    }
                    let out = zip(path, normals).map { $0 + $1 * 0.0018 }
                    return Mesh.tubeMesh(out, radius: 0.0048, sides: 10)
                }
                let seam = BlendedMesh(parts[0], parts[1], full: parts[2],
                                       materials: [isStitch ? kit.thread : kit.edge])
                kit.root.addChildNode(seam.node)
                bodyParts.append(seam)
            }
        }

        // Padded lip round the mouth.
        let lips = states.map { state -> RawMesh in
            Mesh.tubeMesh(TabbyShape.rimPath(state), radius: 0.011, sides: 14)
        }
        let lip = BlendedMesh(lips[0], lips[1], full: lips[2], materials: [kit.trim])
        kit.root.addChildNode(lip.node)
        bodyParts.append(lip)

        // The magnetic snap: a domed disc on the front panel, under the flap.
        let snapY = TabbyShape.flapEndY + 0.045
        let snapZ = TabbyShape.frontZ(x: 0, y: snapY, .closed)
        let disc = SCNCylinder(radius: 0.017, height: 0.005)
        disc.radialSegmentCount = 40
        disc.materials = [kit.metal]
        let discNode = SCNNode(geometry: disc)
        discNode.simdPosition = [0, snapY, snapZ + 0.002]
        discNode.simdEulerAngles = [.pi / 2, 0, 0]
        kit.root.addChildNode(discNode)
        let boss = SCNSphere(radius: 0.009)
        boss.segmentCount = 20
        boss.materials = [kit.metal]
        let bossNode = SCNNode(geometry: boss)
        bossNode.simdPosition = [0, snapY, snapZ + 0.005]
        bossNode.simdScale = [1, 1, 0.45]
        kit.root.addChildNode(bossNode)
    }

    // MARK: - Flap

    private func buildFlap(_ kit: BagKit) {
        flap.simdPosition = TabbyShape.hinge
        kit.root.addChildNode(flap)

        let poses = TabbyShape.FlapPose.allCases
        func blend(_ make: (TabbyShape.FlapPose) -> RawMesh, _ materials: [SCNMaterial]) {
            let shapes = poses.map(make)
            let mesh = BlendedMesh(shapes[0], shapes[2], full: TabbyShape.midCorrection(shapes[0], shapes[1], shapes[2]),
                                   materials: materials)
            flap.addChildNode(mesh.node)
            flapParts.append(mesh)
        }
        blend({ TabbyShape.cushion($0) }, [kit.leather, kit.flapInterior])
        blend({ pose in
            let (path, _) = TabbyShape.flapOutline(pose, inset: 0, layer: 0)
            return Mesh.tubeMesh(path, radius: 0.0052, sides: 10)
        }, [kit.edge])
        blend({ pose in
            let (path, normals) = TabbyShape.flapOutline(pose, inset: 0.016, layer: 1)
            let lifted = zip(path, normals).map { $0 + $1 * 0.0006 }
            return Mesh.stitchesMesh(along: lifted, normals: normals, spacing: 0.012, length: 0.0095,
                                     width: 0.0036, height: 0.0028, count: 150)
        }, [kit.thread])

        // The plaque: a plain polished pill-shaped plate with a small
        // turn-piece, on the flap's lower edge, pressing a slight dip into the padding.
        plaqueFrames = poses.map { TabbyShape.flapFrame($0, u: 0, v: TabbyShape.plaqueV) }
        let outline = NSBezierPath(roundedRect: NSRect(x: -0.056, y: -0.022, width: 0.112, height: 0.044),
                                   xRadius: 0.022, yRadius: 0.022)
        outline.flatness = 0.0005
        let plate = SCNShape(path: outline, extrusionDepth: 0.007)
        plate.chamferRadius = 0.003
        plate.materials = [kit.metal]
        let plateNode = SCNNode(geometry: plate)
        plateNode.simdPosition = [0, 0, 0.001]
        plaque.addChildNode(plateNode)
        let boss = SCNCylinder(radius: 0.0125, height: 0.004)
        boss.radialSegmentCount = 40
        boss.materials = [kit.metal]
        let bossNode = SCNNode(geometry: boss)
        bossNode.simdPosition = [0, 0, 0.0055]
        bossNode.simdEulerAngles = [.pi / 2, 0, 0]
        plaque.addChildNode(bossNode)
        turnPiece.simdPosition = [0, 0, 0.0085]
        plaque.addChildNode(turnPiece)
        let bar = SCNCapsule(capRadius: 0.0062, height: 0.046)
        bar.radialSegmentCount = 24
        bar.capSegmentCount = 12
        bar.materials = [kit.metal]
        let barNode = SCNNode(geometry: bar)
        barNode.simdEulerAngles = [0, 0, .pi / 2]
        barNode.simdScale = [1, 1, 0.75]
        turnPiece.addChildNode(barNode)
        flap.addChildNode(plaque)
    }

    // MARK: - Strap

    private func buildStrap(_ kit: BagKit) {
        let s = TabbyShape.self
        // Leather tabs on the gussets, each holding a ring.
        for side: Float in [-1, 1] {
            let tab = SCNBox(width: 0.012, height: 0.06, length: 0.048, chamferRadius: 0.005)
            tab.chamferSegmentCount = 4
            tab.materials = [kit.trim]
            let tabNode = SCNNode(geometry: tab)
            tabNode.simdPosition = s.tabCentre(side)
            tabNode.simdEulerAngles = [0, 0, side * 0.08]
            kit.root.addChildNode(tabNode)
            let st = Mesh.stitches(
                along: [[-0.016, -0.02, 0], [-0.016, 0.022, 0]].map { SIMD3<Float>(side * 0.0062, $0[1], $0[0]) }
                    + [[0.016, 0.022, 0], [0.016, -0.02, 0]].map { SIMD3<Float>(side * 0.0062, $0[1], $0[0]) },
                normals: Array(repeating: [side, 0, 0], count: 4), spacing: 0.009, length: 0.0065)
            st.materials = [kit.thread]
            tabNode.addChildNode(SCNNode(geometry: st))

            let ring = Mesh.tube(s.ringPath(side), radius: 0.0042, sides: 12)
            ring.materials = [kit.metal]
            kit.root.addChildNode(SCNNode(geometry: ring))

            // Dog-leash clip: a loop hooked through the ring, a swivel and a
            // flat body the strap end is folded round.
            let e = s.ringUp(side)
            let top = s.ringTop(side)
            let hook = Mesh.tube(s.hookPath(side), radius: 0.0036, sides: 10)
            hook.materials = [kit.metal]
            kit.root.addChildNode(SCNNode(geometry: hook))
            let frame = s.clipFrame(side)
            let barrel = SCNCylinder(radius: 0.0065, height: 0.014)
            barrel.radialSegmentCount = 20
            barrel.materials = [kit.metal]
            let barrelNode = SCNNode(geometry: barrel)
            barrelNode.simdTransform = frame
            barrelNode.simdPosition = top + e * 0.022
            kit.root.addChildNode(barrelNode)
            let body = SCNBox(width: 0.046, height: 0.05, length: 0.016, chamferRadius: 0.006)
            body.chamferSegmentCount = 8
            body.materials = [kit.metal]
            let bodyNode = SCNNode(geometry: body)
            bodyNode.simdTransform = frame
            bodyNode.simdPosition = top + e * 0.054
            kit.root.addChildNode(bodyNode)
            let gate = SCNBox(width: 0.024, height: 0.03, length: 0.003, chamferRadius: 0.0012)
            gate.materials = [kit.metal]
            let gateNode = SCNNode(geometry: gate)
            gateNode.simdPosition = [0, -0.003, 0.0075]
            bodyNode.addChildNode(gateNode)
        }

        let strap = s.strapMesh()
        let node = SCNNode(geometry: strap.geometry())
        node.geometry?.materials = [kit.trim]
        kit.root.addChildNode(node)
        for (path, normals) in s.strapStitches() {
            let st = Mesh.stitches(along: path, normals: normals, spacing: 0.012, length: 0.0095)
            st.materials = [kit.thread]
            kit.root.addChildNode(SCNNode(geometry: st))
        }
    }
}

// MARK: - Shape

/// All the measurements and surfaces, kept off the main actor so mesh
/// builders can call them freely. Bag space: 1 unit = 30 cm.
enum TabbyShape {
    enum State { case closed, open, full }

    // Body: the stitched outline of the panels (the puff adds to it).
    static let rimY: Float = 0.45
    static let baseWidth: Float = 0.86
    static let baseDepth: Float = 0.17
    static let bottomRound: Float = 0.085
    static let topRound: Float = 0.022
    /// Seen from the front the top corners are rounder.
    static let topRoundX: Float = 0.06
    static let puff: Float = 0.045
    static let gussetPuff: Float = 0.024
    static let exponent: Float = 5
    /// Where the panel seam sits across the width (fraction of half width).
    static let seamAcross: Float = 0.972
    static let seamDeep: Float = pow(1 - pow(seamAcross, exponent), 1 / exponent)
    static let baseSeamY: Float = bottomRound * (1 - cos(.pi / 4))

    // Flap.
    static let flapEndY: Float = 0.165
    static let clearance: Float = 0.004
    static let seamLift: Float = 0.018
    static let flapHalfWidth: Float = 0.442
    static let flapThick: Float = 0.028
    static let flapDome: Float = 0.013
    static let edgeRound: Float = 0.042

    // Strap.
    static let strapApex: Float = 1.1

    // MARK: Body

    static func inset(_ y: Float, top topRound: Float = topRound) -> Float {
        if y < bottomRound {
            let k = bottomRound - y
            return bottomRound - sqrt(max(0, bottomRound * bottomRound - k * k))
        }
        let t0 = rimY - topRound
        if y > t0 {
            let k = min(topRound, y - t0)
            return topRound - sqrt(max(0, topRound * topRound - k * k))
        }
        return 0
    }

    static func width(_ y: Float, _ state: State = .closed) -> Float {
        var w = baseWidth * (1 - 0.03 * y / rimY) - 2 * inset(y, top: topRoundX)
        if state == .full { w += 0.02 * sin(min(1, y / rimY) * .pi) }
        if state == .open { w += 0.008 * smoothstep(0.2, rimY, y) }
        return w
    }

    static func depth(_ y: Float, _ state: State = .closed) -> Float {
        var d = baseDepth - 2 * inset(y) * 0.9
        switch state {
        case .closed: break
        case .open: d += 0.11 * pow(smoothstep(0.14, rimY, y), 1.4)
        case .full: d += 0.055 * sin(min(1, y / rimY) * .pi) * (1 - 0.3 * smoothstep(0.3, rimY, y))
        }
        return d
    }

    /// How much the front and back panels are puffed at height y.
    static func bump(_ y: Float) -> Float {
        let t = min(1, max(0, (y - baseSeamY) / 0.14))
        return pow(1 - (1 - t) * (1 - t), 0.6) * (1 - 0.3 * smoothstep(0.2, rimY, y))
    }

    /// Across the panel: full in the middle, easing to nothing at the seam.
    static func across(_ ax: Float) -> Float {
        pow(max(0, 1 - pow(min(1, ax), 2.4)), 0.85)
    }

    static func sections(_ state: State) -> [Mesh.Section] {
        var ys: [Float] = []
        for i in 0...10 { ys.append(bottomRound * (1 - cos(Float(i) / 10 * .pi / 2))) }
        var y = bottomRound + 0.01
        while y < rimY - topRoundX - 0.004 { ys.append(y); y += 0.01 }
        for i in 0...14 { ys.append(rimY - topRoundX + topRoundX * sin(Float(i) / 14 * .pi / 2)) }
        return ys.map { Mesh.Section(y: $0, w: width($0, state), d: depth($0, state), n: exponent) }
    }

    /// The padding: panels dome outwards, gussets belly a little.
    static func relief(_ p: SIMD3<Float>, _ state: State) -> SIMD3<Float> {
        let y = p.y
        let hw = max(0.05, width(y, state) / 2), hd = max(0.02, depth(y, state) / 2)
        let ax = abs(p.x) / hw, az = min(1, abs(p.z) / hd)
        var q = p
        let swell: Float = state == .full ? 1.25 : 1
        // The padding settles unevenly: a slight hollow here and there.
        let sx: Float = p.z < 0 ? -1 : 1
        let h1 = exp(-(pow((p.x - 0.2 * sx) / 0.11, 2) + pow((y - 0.09) / 0.05, 2)))
        let h2 = exp(-(pow((p.x + 0.24 * sx) / 0.13, 2) + pow((y - 0.3) / 0.08, 2)))
        let settle = 1 - 0.07 * h1 - 0.05 * h2
        q.z += sx * puff * swell * bump(y) * across(ax / seamAcross) * settle
        let belly = smoothstep(baseSeamY, 0.12, y) * (1 - 0.4 * smoothstep(0.25, rimY, y))
        let g = max(0, 1 - pow(az / seamDeep, 2))
        q.x += (p.x < 0 ? -1 : 1) * gussetPuff * belly * pow(g, 0.7)
        return q
    }

    /// Point on the front (sz = 1) or back (sz = -1) panel at (x, y).
    static func panelPoint(x: Float, y: Float, sz: Float, _ state: State) -> SIMD3<Float> {
        let w = width(y, state), d = depth(y, state)
        let ax = min(0.9999, abs(x) / (w / 2))
        let z = d / 2 * pow(1 - pow(ax, exponent), 1 / exponent)
        return relief([x, y, sz * z], state)
    }

    static func frontZ(x: Float, y: Float, _ state: State) -> Float {
        panelPoint(x: x, y: y, sz: 1, state).z
    }

    static func panelNormal(x: Float, y: Float, sz: Float, _ state: State) -> SIMD3<Float> {
        let e: Float = 0.002
        let dx = panelPoint(x: x + e, y: y, sz: sz, state) - panelPoint(x: x - e, y: y, sz: sz, state)
        let dy = panelPoint(x: x, y: y + e, sz: sz, state) - panelPoint(x: x, y: y - e, sz: sz, state)
        var n = simd_normalize(simd_cross(dx, dy))
        if n.z * sz < 0 { n = -n }
        return n
    }

    /// The seam round a panel: up one side, round the base and up the other,
    /// following the corner of the section. `inset` moves it onto the panel.
    static func panelSeam(sz: Float, inset: Float, _ state: State) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        let top = rimY - 0.006
        let baseY = baseSeamY + inset * 0.8
        let r: Float = 0.06
        func sideX(_ y: Float) -> Float { width(y, state) / 2 * seamAcross - inset }
        var pts: [SIMD2<Float>] = []
        let n = 60
        // Left side, top to the start of the corner.
        for i in 0...n {
            let y = top - (top - (baseY + r)) * Float(i) / Float(n)
            pts.append([-sideX(y), y])
        }
        let xl = -sideX(baseY + r)
        for i in 1..<16 {
            let t = Float(i) / 16 * .pi / 2
            pts.append([xl + r - r * cos(t), baseY + r - r * sin(t)])
        }
        let xr = sideX(baseY + r)
        for i in 0...40 {
            let x = (xl + r) + ((xr - r) - (xl + r)) * Float(i) / 40
            pts.append([x, baseY])
        }
        for i in 1..<16 {
            let t = Float(i) / 16 * .pi / 2
            pts.append([xr - r + r * sin(t), baseY + r - r * cos(t)])
        }
        for i in 0...n {
            let y = (baseY + r) + (top - (baseY + r)) * Float(i) / Float(n)
            pts.append([sideX(y), y])
        }
        let path = pts.map { panelPoint(x: $0.x, y: $0.y, sz: sz, state) }
        let normals = pts.map { panelNormal(x: $0.x, y: $0.y, sz: sz, state) }
        return (path, normals)
    }

    /// Round the mouth, on the top edge of the outer shell.
    static func rimPath(_ state: State) -> [SIMD3<Float>] {
        let y = rimY - 0.006
        let s = Mesh.Section(y: y, w: width(y, state) - 0.016, d: depth(y, state) - 0.016, n: exponent)
        return Mesh.ring(s, segments: 160).map { p, _ in
            let q = relief([p.x, y, p.y], state)
            return q + SIMD3(0, 0.004, 0)
        }
    }

    // MARK: Flap

    enum FlapPose: CaseIterable { case closed, mid, open }

    /// Where the flap is sewn on: across the back panel just under the mouth.
    static let hingeY: Float = rimY - 0.045
    static let backZ: Float = panelPoint(x: 0, y: hingeY, sz: -1, .closed).z + seamLift * 0.8
    static let hinge: SIMD3<Float> = [0, hingeY, backZ]
    /// How far the back panel moves back at the hinge as the mouth opens.
    static let hingeSpread: Float = (depth(hingeY, .open) - depth(hingeY, .closed)) / 2
    /// Front face of the body under the flap, at its puffiest.
    static let frontFace: Float = {
        var m: Float = 0
        for y in stride(from: flapEndY, through: rimY - topRound, by: 0.01) { m = max(m, frontZ(x: 0, y: y, .closed)) }
        return m + clearance
    }()
    static let lidY: Float = rimY + 0.006
    static let backBend: Float = 0.05
    static let frontBend: Float = 0.062

    /// The flap's centre line, as lengths and turns from the hinge.
    struct Turtle {
        var heading: Float
        var segs: [(len: Float, turn: Float)]
        var length: Float { segs.reduce(0) { $0 + $1.len } }

        /// Point (y, z) relative to the hinge and outward normal at arc length v.
        func eval(_ v: Float) -> (p: SIMD2<Float>, n: SIMD2<Float>) {
            var p = SIMD2<Float>(0, 0), a = heading, left = v
            for (i, s) in segs.enumerated() {
                let last = i == segs.count - 1
                let l = last ? left : min(left, s.len)
                let k = s.turn / s.len
                if abs(k) < 1e-5 {
                    p += SIMD2(cos(a), sin(a)) * l
                } else {
                    p += SIMD2((sin(a + k * l) - sin(a)) / k, (cos(a) - cos(a + k * l)) / k)
                }
                a += k * l
                left -= l
                if left <= 0 { break }
            }
            return (p, SIMD2(sin(a), -cos(a)))
        }
    }

    /// Worked out once per pose: every flap vertex asks for it.
    private static let turtles: [FlapPose: Turtle] = Dictionary(uniqueKeysWithValues: FlapPose.allCases.map { ($0, makeTurtle($0)) })
    static func turtle(_ pose: FlapPose) -> Turtle { turtles[pose]! }

    private static func makeTurtle(_ pose: FlapPose) -> Turtle {
        let up = lidY - hingeY - backBend
        let across = frontFace - backZ - backBend - frontBend
        let down = lidY - frontBend - flapEndY
        let b1 = backBend * .pi / 2, b2 = frontBend * .pi / 2
        switch pose {
        case .closed:
            return Turtle(heading: 0, segs: [(up, 0), (b1, .pi / 2), (across, 0), (b2, .pi / 2), (down, 0)])
        case .mid:
            return Turtle(heading: -0.25, segs: [(up, 0), (b1, 1.0), (across, 0.25), (b2, 0.8), (down, 0.05)])
        case .open:
            // Folded back past upright, the soft end drooping a little.
            return Turtle(heading: -0.95, segs: [(up, 0), (b1, 0.2), (across, -0.05), (b2, -0.12), (down, -0.12)])
        }
    }

    static let flapLength: Float = turtle(.closed).length
    static let plaqueV: Float = flapLength - 0.058
    static let cornerFront: Float = 0.09
    static let cornerBack: Float = 0.02

    /// Distance inside the flap's outline, after pulling (u, v) onto it if outside.
    static func flapDomain(_ u: Float, _ v: Float) -> (u: Float, v: Float, d: Float) {
        let a = flapHalfWidth, L = flapLength
        let au = abs(u), sgn: Float = u < 0 ? -1 : 1
        for (r, cy, inCorner) in [(cornerFront, L - cornerFront, v > L - cornerFront),
                                  (cornerBack, cornerBack, v < cornerBack)] where inCorner && au > a - r {
            let cx = a - r
            let dx = au - cx, dy = v - cy
            let dist = sqrt(dx * dx + dy * dy)
            if dist > r {
                return (sgn * (cx + dx * r / dist), cy + dy * r / dist, 0)
            }
            return (u, v, r - dist)
        }
        return (u, v, max(0, min(a - au, v, L - v)))
    }

    static func roundEdge(_ d: Float, _ r: Float) -> Float {
        let t = 1 - min(1, d / r)
        return sqrt(max(0, 1 - t * t))
    }

    /// Height of the padding above the seam (outer face) at a point of the flap.
    static func flapPuff(_ u: Float, _ v: Float, _ d: Float) -> Float {
        let a = flapHalfWidth
        // Domed across, and the drop bellies out between the fold and its edge.
        let dv = min(1, max(0, (v - dropStart) / (flapLength - dropStart)))
        let belly = 0.01 * sin(dv * .pi) * max(0, 1 - pow(u / a, 4))
        let dome = flapThick + flapDome * max(0, 1 - pow(u / a, 2)) + belly
        // The plaque presses a soft dip into the padding.
        let pv = (v - plaqueV) / 0.035, pu = u / 0.06
        let dip = 1 - 0.22 * exp(-(pu * pu + pv * pv))
        // Soft nappa never fills out perfectly: a few shallow, uneven hollows.
        var give: Float = 1
        for (cu, cv, depth, r) in [(Float(-0.22), dropStart + 0.11, Float(0.06), Float(0.075)),
                                   (0.26, dropStart + 0.05, 0.045, 0.06),
                                   (0.04, dropStart - 0.13, 0.05, 0.09)] {
            let du = (u - cu) / r, dvv = (v - cv) / r
            give -= depth * exp(-(du * du + dvv * dvv))
        }
        return roundEdge(d, edgeRound) * dome * dip * give
    }

    /// The drop rests on the panel's puff, so it curves back with it at the sides.
    static func followPanel(_ u: Float, _ v: Float) -> Float {
        let start = dropStart - frontBend * 1.2
        let front = smoothstep(start, start + frontBend * 1.5, v)
        let ax = abs(u) / (width(0.3) / 2)
        let up = lidY - hingeY - backBend
        let back = 1 - smoothstep(up * 0.5, up + backBend * 0.8, v)
        let axb = abs(u) / (width(hingeY) / 2)
        return -puff * bump(0.3) * (1 - across(min(1, ax / seamAcross))) * front
            - puff * bump(hingeY) * (1 - across(min(1, axb / seamAcross))) * back
    }

    /// Over the top the flap's sides drape down round the body's shoulders.
    static func drape(_ u: Float) -> Float {
        let r: Float = 0.08
        let ua = abs(u) - (flapHalfWidth - r)
        guard ua > 0 else { return 0 }
        return 0.55 * (r - sqrt(max(0, r * r - ua * ua)))
    }

    static func lidWeight(_ v: Float) -> Float {
        let up = lidY - hingeY - backBend
        return smoothstep(up - 0.01, up + backBend * 1.2, v) * (1 - smoothstep(dropStart - frontBend * 1.4, dropStart + 0.01, v))
    }

    /// Where the flap turns down the front.
    static let dropStart: Float = flapLength - (lidY - frontBend - flapEndY)

    /// Point on the flap: layer 1 outer face, -1 lining, 0 the seam.
    static func flapPoint(_ pose: FlapPose, u: Float, v: Float, d: Float, layer: Float) -> SIMD3<Float> {
        let (p, n) = turtle(pose).eval(v)
        let soften: Float = pose == .closed ? 1 : pose == .mid ? 0.7 : 0.35
        var off = seamLift + followPanel(u, v) - drape(u) * lidWeight(v) * soften
        if layer > 0 { off += flapPuff(u, v, d) }
        if layer < 0 { off -= seamLift * roundEdge(d, 0.024) }
        let q = p + n * off
        return [u, q.x, q.y]
    }

    static func flapNormal(_ pose: FlapPose, u: Float, v: Float, layer: Float) -> SIMD3<Float> {
        let e: Float = 0.002
        func at(_ u: Float, _ v: Float) -> SIMD3<Float> {
            let dm = flapDomain(u, v)
            return flapPoint(pose, u: dm.u, v: dm.v, d: dm.d, layer: layer)
        }
        let du = at(u + e, v) - at(u - e, v), dv = at(u, v + e) - at(u, v - e)
        var n = simd_normalize(simd_cross(du, dv))
        let ref = turtle(pose).eval(v).n
        if simd_dot(n, SIMD3(0, ref.x, ref.y)) * (layer < 0 ? -1 : 1) < 0 { n = -n }
        return n
    }

    /// The cushion itself: element 0 the padded outer face, element 1 the lining.
    static func cushion(_ pose: FlapPose) -> RawMesh {
        let nu = 120, nv = 132
        let a = flapHalfWidth, L = flapLength
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        var elements: [[UInt32]] = []
        var nrm: [SIMD3<Float>] = []
        for layer: Float in [1, -1] {
            let start = pos.count
            for j in 0...nv {
                let s = Float(j) / Float(nv)
                let v = L * (s - 0.5 * sin(2 * .pi * s) / (2 * .pi))
                for i in 0...nu {
                    let t = Float(i) / Float(nu) * 2 - 1
                    let u = a * (0.35 * t + 0.65 * sin(.pi / 2 * t))
                    let dm = flapDomain(u, v)
                    pos.append(flapPoint(pose, u: dm.u, v: dm.v, d: dm.d, layer: layer))
                    uv.append([dm.u, dm.v])
                }
            }
            let cols = nu + 1
            // Texture at true size over the curved surface: arc length across
            // each row (from the middle) and along each column (from the hinge).
            for j in 0...nv {
                let row = start + j * cols, c = nu / 2
                uv[row + c].x = 0
                for i in stride(from: c + 1, through: nu, by: 1) {
                    uv[row + i].x = uv[row + i - 1].x + simd_distance(pos[row + i], pos[row + i - 1])
                }
                for i in stride(from: c - 1, through: 0, by: -1) {
                    uv[row + i].x = uv[row + i + 1].x - simd_distance(pos[row + i], pos[row + i + 1])
                }
            }
            for i in 0...nu {
                uv[start + i].y = 0
                for j in 1...nv {
                    let k = start + j * cols + i
                    uv[k].y = uv[k - cols].y + simd_distance(pos[k], pos[k - cols])
                }
            }
            var idx: [UInt32] = []
            for j in 0..<nv {
                for i in 0..<nu {
                    let p0 = UInt32(start + j * cols + i), p1 = p0 + 1
                    let p2 = p0 + UInt32(cols), p3 = p2 + 1
                    idx += [p0, p1, p2, p1, p3, p2]
                }
            }
            // One consistent winding over the grid: check it against the
            // outward side in the middle of the lid.
            let mid = start + (nv / 3) * cols + nu / 2
            let fa = pos[mid], fb = pos[mid + 1], fc = pos[mid + cols]
            let face = simd_cross(fb - fa, fc - fa)
            let n2 = turtle(pose).eval(L / 3).n
            if simd_dot(face, SIMD3(0, n2.x, n2.y)) * layer < 0 {
                for t in stride(from: 0, to: idx.count, by: 3) { idx.swapAt(t + 1, t + 2) }
            }
            let sub = Array(pos[start...])
            let local = Mesh.smoothNormals(sub, idx.map { $0 - UInt32(start) })
            nrm += local
            elements.append(idx)
        }
        return RawMesh(pos: pos, nrm: nrm, uv: uv, elements: elements)
    }

    /// The outline (or a line inset from it) on the seam or the outer face.
    static func flapOutline(_ pose: FlapPose, inset: Float, layer: Float) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        let a = flapHalfWidth - inset, L = flapLength
        let rf = cornerFront - inset, v0 = inset + 0.002, v1 = L - inset
        var pts: [SIMD2<Float>] = []
        // Up the left side from the hinge, round the front, back up the right.
        for i in 0...50 { pts.append([-a, v0 + (v1 - rf - v0) * Float(i) / 50]) }
        for i in 1..<20 {
            let t = Float(i) / 20 * .pi / 2
            pts.append([-a + rf - rf * cos(t), v1 - rf + rf * sin(t)])
        }
        for i in 0...60 { pts.append([-a + rf + (2 * (a - rf)) * Float(i) / 60, v1]) }
        for i in 1..<20 {
            let t = Float(i) / 20 * .pi / 2
            pts.append([a - rf + rf * sin(t), v1 - rf + rf * cos(t)])
        }
        for i in 0...50 { pts.append([a, v1 - rf - (v1 - rf - v0) * Float(i) / 50]) }
        if inset == 0 {
            // The seam closes across the hinge too.
            for i in 1...40 { pts.append([a - 2 * a * Float(i) / 40, v0]) }
        }
        var path: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        for p in pts {
            let dm = flapDomain(p.x, p.y)
            path.append(flapPoint(pose, u: dm.u, v: dm.v, d: dm.d, layer: layer))
            normals.append(layer == 0 ? simd_normalize(SIMD3(0, turtle(pose).eval(p.y).n.x, turtle(pose).eval(p.y).n.y))
                                      : flapNormal(pose, u: p.x, v: p.y, layer: layer))
        }
        return (path, normals)
    }

    /// Frame on the outer face (x across, y up the flap toward the hinge, z out).
    static func flapFrame(_ pose: FlapPose, u: Float, v: Float) -> simd_float4x4 {
        let dm = flapDomain(u, v)
        let p = flapPoint(pose, u: u, v: v, d: dm.d, layer: 1)
        let n = flapNormal(pose, u: u, v: v, layer: 1)
        let x = simd_normalize(SIMD3<Float>(1, 0, 0) - n * n.x)
        let y = simd_cross(n, x)
        return simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(n, 0), SIMD4(p, 1)))
    }

    /// Through the mid pose at the halfway point, on a smooth curve.
    static func blendFrame(_ f: [simd_float4x4], _ w: Float) -> simd_float4x4 {
        func pos(_ m: simd_float4x4) -> SIMD3<Float> { SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z) }
        let a = pos(f[0]), m = pos(f[1]), b = pos(f[2])
        let k: Float = 4 * w * (1 - w)
        let lin: SIMD3<Float> = a + (b - a) * w
        let bow: SIMD3<Float> = (m - (a + b) * 0.5) * k
        let p = lin + bow
        let qa = simd_quatf(f[0]), qm = simd_quatf(f[1]), qb = simd_quatf(f[2])
        let q = w < 0.5 ? simd_slerp(qa, qm, w * 2) : simd_slerp(qm, qb, w * 2 - 1)
        var out = simd_float4x4(q)
        out.columns.3 = SIMD4(p, 1)
        return out
    }

    /// A third shape for `BlendedMesh` so the blend passes through `mid` halfway.
    static func midCorrection(_ a: RawMesh, _ mid: RawMesh, _ b: RawMesh) -> RawMesh {
        var c = a
        for i in a.pos.indices {
            c.pos[i] = a.pos[i] + (mid.pos[i] - (a.pos[i] + b.pos[i]) / 2)
            c.nrm[i] = a.nrm[i] + (mid.nrm[i] - (a.nrm[i] + b.nrm[i]) / 2)
        }
        return c
    }

    // MARK: Strap & rings

    static func tabCentre(_ side: Float) -> SIMD3<Float> {
        let y = rimY - 0.05
        let p = relief([side * width(y) / 2, y, 0], .closed)
        return p + SIMD3(side * 0.006, 0, 0)
    }

    /// Rings stand up out of the tabs, leaning out a little.
    static func ringUp(_ side: Float) -> SIMD3<Float> { simd_normalize([side * 0.3, 1, 0]) }
    static func ringBase(_ side: Float) -> SIMD3<Float> { tabCentre(side) + SIMD3(side * 0.002, 0.022, 0) }
    static let ringRadius: Float = 0.018
    static func ringTop(_ side: Float) -> SIMD3<Float> { ringBase(side) + ringUp(side) * ringRadius * 1.25 }

    static func ringPath(_ side: Float) -> [SIMD3<Float>] {
        let e = ringUp(side), c = ringBase(side), r = ringRadius
        var pts: [SIMD3<Float>] = []
        // A D: straight bar along the gusset, round top.
        for i in 0...10 { pts.append(c + SIMD3(0, 0, -r + 2 * r * Float(i) / 10)) }
        for i in 1...36 {
            let t = Float(i) / 36 * .pi
            pts.append(c + SIMD3(0, 0, r * cos(t)) + e * (r * 1.25 * sin(t)))
        }
        return pts
    }

    static func hookPath(_ side: Float) -> [SIMD3<Float>] {
        let e = ringUp(side)
        let m = simd_normalize(simd_cross(e, [0, 0, 1]))
        let c = ringTop(side) + e * 0.006
        return (0...40).map { i in
            let t = Float(i) / 40 * 2 * .pi
            return c + e * (0.011 * sin(t)) + m * (0.006 * cos(t))
        }
    }

    /// Clip orientation: y along the ring's lean, z toward the viewer.
    static func clipFrame(_ side: Float) -> simd_float4x4 {
        let y = ringUp(side)
        let z = SIMD3<Float>(0, 0, 1)
        let x = simd_cross(y, z)
        return simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(0, 0, 0, 1)))
    }

    static let strapHalfWidth: Float = 0.033
    static let strapHalfThick: Float = 0.015

    /// Centre line of the strap, left clip to right clip over the top.
    static func strapPath() -> [SIMD3<Float>] {
        func half(_ side: Float) -> [SIMD3<Float>] {
            let e = ringUp(side)
            let p0 = ringTop(side) + e * 0.066
            let p3 = SIMD3<Float>(0, strapApex - strapHalfWidth, 0)
            let p1 = p0 + e * 0.3
            let p2 = p3 + SIMD3(side * 0.27, 0, 0)
            return (0...48).map { i in
                let t = Float(i) / 48, s = 1 - t
                return s * s * s * p0 + 3 * s * s * t * p1 + 3 * s * t * t * p2 + t * t * t * p3
            }
        }
        return half(-1) + half(1).reversed().dropFirst()
    }

    static func strapFrames(_ path: [SIMD3<Float>]) -> [(t: SIMD3<Float>, n: SIMD3<Float>)] {
        path.indices.map { i in
            let a = path[max(0, i - 1)], b = path[min(path.count - 1, i + 1)]
            let t = simd_normalize(b - a)
            // In the plane of the arch, pointing away from its middle.
            var n = simd_normalize(simd_cross(t, [0, 0, 1]))
            if simd_dot(n, path[i] - SIMD3(0, 0.6, 0)) < 0 { n = -n }
            return (t, n)
        }
    }

    /// Puffy padded strap: a rounded section swept along the path, flat face to the viewer.
    static func strapMesh() -> RawMesh {
        let path = strapPath(), frames = strapFrames(path)
        let sides = 28
        var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        var length: Float = 0
        let total = zip(path.dropFirst(), path).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
        for i in path.indices {
            if i > 0 { length += simd_distance(path[i], path[i - 1]) }
            // Ends taper shut where they fold round the clips.
            let endDist = min(length, total - length)
            let taper = sqrt(max(0.05, min(1, endDist / 0.012)))
            // Narrowing into the clips.
            let narrow = strapHalfWidth * (0.66 + 0.34 * smoothstep(0, 0.07, endDist))
            let (_, n) = frames[i]
            let z = SIMD3<Float>(0, 0, 1)
            var around: Float = 0
            var prev: SIMD3<Float>?
            for k in 0...sides {
                let th = Float(k) / Float(sides) * 2 * .pi
                let c = cos(th), s = sin(th)
                let e: Float = 2 / 2.6
                let a = narrow * spow(c, e), b = strapHalfThick * taper * spow(s, e)
                let p = path[i] + n * a + z * b
                let nn = simd_normalize(n * (spow(c, 2 - e) / narrow) + z * (spow(s, 2 - e) / max(0.001, strapHalfThick * taper)))
                if let prev { around += simd_distance(p, prev) }
                prev = p
                pos.append(p); nrm.append(nn); uv.append([length, around])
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

    static func strapStitches() -> [([SIMD3<Float>], [SIMD3<Float>])] {
        let path = strapPath(), frames = strapFrames(path)
        let off: Float = 0.021
        let e: Float = 2.6
        let h = strapHalfThick * pow(1 - pow(off / strapHalfWidth, e), 1 / e)
        var out: [([SIMD3<Float>], [SIMD3<Float>])] = []
        for sz: Float in [-1, 1] {
            for s: Float in [-1, 1] {
                let range = path.indices.dropFirst(3).dropLast(3)
                let pts = range.map { path[$0] + frames[$0].n * (s * off) + SIMD3(0, 0, sz * (h + 0.0004)) }
                let ns = range.map { _ in SIMD3<Float>(0, 0, sz) }
                out.append((pts, ns))
            }
        }
        return out
    }
}
