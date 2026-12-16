import Metal
import SceneKit
import simd

@inline(__always) nonisolated func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

/// A Birkin 30, built procedurally in SceneKit. 1 scene unit = 30 cm.
///
/// Anatomy, as on the real bag:
/// - Body: flat front and back panels joined to gussets that fold inwards at the
///   top. Saddle-stitched seams, four metal feet, a lined interior.
/// - Flap (rabat): a lid over the top plus a front drop about 8 cm deep.
///   The handles pass through it.
/// - Sangles: two straps that wrap around the sides onto the front of the flap
///   and meet in the middle.
/// - Touret (turn-lock): fixed to the front panel; it comes up through slots in
///   the flap and sangles. It has a plate and a twist bar.
/// - Cadenas (padlock): clipped through the touret.
/// - Clochette: a leather bell holding the key, hanging off a handle and
///   resting against the flap.
///
/// Opening goes in the real order: twist the touret, slip the sangles off,
/// fold the flap back over the back handle, then the gussets unfold and the
/// mouth widens.
/// The leather colour after the owner's tint.
struct TintedLeather { let color: NSColor }

final class BagRig {
    static let hitMask = 1 << 1
    static let iconMask = 1 << 2

    /// Where the bag hangs from, measured up from its base: the handles of a
    /// Birkin 30 and above, so every size sits in its window the same way.
    static let handleTop: Float = 1.10
    /// Where the pivot sits in the scene.
    static let pivotBase = SIMD3<Float>(0, 0.5, 0)
    /// Where a falling file disappears, in bag space.
    static let mouth = SIMD3<Float>(0, 0.5, 0)
    /// Piping along the seams.
    private static let seamRadius: Float = 0.0065

    let scene = SCNScene()
    let camera = SCNNode()
    let pivot = SCNNode()
    let bag = SCNNode()
    let icons = SCNNode()

    /// The body and its seams, which change with the drape.
    private let bodyParts = SCNNode()
    private var drape: Float = -1
    private var bodyMorphs: [MorphedMesh] = []
    private var lidMorph: MorphedMesh?
    private var lastMouth: Float = 0
    private var lastFull: Float = 0
    private let frontHandle = SCNNode()
    private let backHandle = SCNNode()
    /// The handle arcs, hinged where they meet the panels so they can flop.
    private let frontArc = SCNNode()
    private let backArc = SCNNode()
    private let flapHinge = SCNNode()
    private let dropHinge = SCNNode()
    private let touret = SCNNode()
    private let twistBar = SCNNode()
    private let sangleFrame = SCNNode()
    /// The straps' sewn ends on the back panel, easing back as the bag opens.
    private let rearTabs = SCNNode()
    private var sangleTips: [(node: SCNNode, side: Float)] = []
    private let lockPivot = SCNNode()
    /// Keychain charm: clipped to the right handle leg on the Birkin, or
    /// wherever a design says.
    private let charmPivot = SCNNode()
    private let fur = SCNMaterial()
    private var charmMount = CharmMount(position: [0.16, 0.75, 0.113], side: 0, lean: 0.4)
    private(set) var charm: Charm = .none
    /// Where the keychain's split ring sits (for close-up snapshots).
    var charmAnchor: SCNNode { charmPivot }
    private var lastFrontTilt: Float = 0
    private let clochePivot = SCNNode()

    private let leather = SCNMaterial()
    private let trim = SCNMaterial()
    private let interior = SCNMaterial()
    private let metal = SCNMaterial()
    private let edge = SCNMaterial()
    private let thread = SCNMaterial()
    /// Handles get their own copy with deeper grain, so it reads on the thin rolls.
    private let handleLeather = SCNMaterial()
    /// The flap has a separate trim and goatskin lining.
    private let flapTrim = SCNMaterial()
    private let flapInterior = SCNMaterial()
    private var dustBag: DustBag?
    private var bagCastsShadows = true
    /// The bag's own parts that cast shadows, gathered once so switching
    /// them off and on as it goes in and out of its dust bag costs nothing.
    private var shadowCasters: [SCNNode] = []
    private var feet: [SCNNode] = []

    /// Both hang from one leather loop round the handle leg: the clochette
    /// from its left side, the padlock from its right, side by side.
    /// Set from the actual handle shape, so the strap really wraps the handle.
    private var loopCentre = SIMD3<Float>(-0.16, 0.707, 0.11)
    private var loopAxis = SIMD3<Float>(0, 1, 0)
    private var clocheRest = SIMD3<Float>(-0.167, 0.711, 0.097)
    private var lockRest = SIMD3<Float>(-0.153, 0.711, 0.097)

    let style: BagStyle
    /// The bag being drawn, when it isn't a Birkin.
    private let design: BagDesign?
    /// The bag's own scale (proportions of the Birkin size, or the design's
    /// display scale). The controller multiplies its squash and hover into this.
    let baseScale: SIMD3<Float>
    /// Where dropped files start falling from and vanish, in bag space.
    let dropStartY: Float
    let mouthY: Float

    /// - texture: the leather it'll be made in, so the body drapes to suit
    ///   from the start (`apply` rebuilds it if that changes).
    init(style: BagStyle = .birkin30, texture: LeatherTexture = .togo) {
        self.style = style
        design = BagDesigns.make(style)
        let hang: Float
        if let design {
            baseScale = SIMD3(repeating: design.displayScale)
            hang = design.hangTop * design.displayScale
            dropStartY = design.dropStartY
            mouthY = design.mouthY
        } else {
            baseScale = style.birkinProportions
            hang = Self.handleTop * baseScale.y
            dropStartY = 1.2
            mouthY = 0.3
        }
        setUpScene()
        bag.simdPosition = [0, -hang, 0]
        bag.simdScale = baseScale
        setUpMaterials()
        if let design {
            design.build(BagKit(root: bag, leather: leather, trim: trim, handleLeather: handleLeather,
                                interior: interior, flapInterior: flapInterior, metal: metal, edge: edge, thread: thread))
        } else {
            buildBody(drape: Birkin.drape(texture))
            buildFeet()
            buildHandles()
            buildFlap()
            buildStraps()
            buildHardware()
            buildClochette()
        }
        buildDustBag()
        if let design { charmMount = design.charmMount }
        charmPivot.simdPosition = charmMount.position
        if design == nil {
            // Rides on the front handle, like the clochette.
            charmPivot.simdPosition = charmMount.position - Birkin.frontArcOrigin
            frontArc.addChildNode(charmPivot)
        } else {
            bag.addChildNode(charmPivot)
        }
        fur.lightingModel = .physicallyBased
        fur.roughness.contents = NSNumber(value: 1)
        fur.metalness.contents = NSNumber(value: 0)
        fur.normal.contents = Textures.fabric("fleece")?.normal ?? Textures.cotton()
        fur.normal.intensity = 1
        fur.normal.wrapS = .repeat
        fur.normal.wrapT = .repeat
        fur.normal.contentsTransform = SCNMatrix4MakeScale(3, 3, 1)
        fur.fresnelExponent = 0
        // Extruded shapes are only tessellated when first drawn: draw once,
        // tiny and off screen, so their real vertices can be re-mapped too.
        let warm = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        warm.scene = scene
        warm.pointOfView = camera
        _ = warm.snapshot(atTime: 0, with: CGSize(width: 8, height: 8), antialiasingMode: .none)
        remapLeatherUVs()
        collectShapeFixes()
        bag.enumerateHierarchy { node, _ in node.categoryBitMask = Self.hitMask }
        bag.addChildNode(icons)
        bag.addChildNode(makeContactShadow())
        pose(open: 0, lockAngle: 0, clocheAngle: 0, roll: 0)
        setDust(1)
    }

    // MARK: - Appearance

    private var appliedFinish: (LeatherTexture, Hardware)?

    func apply(leather base: Leather, tint: Tint = .none, texture: LeatherTexture, hardware: Hardware,
               stitching: Stitching = .toneOnTone, animated: Bool = false) {
        let color = TintedLeather(color: tint.apply(to: base.color))
        // Only the colour changed (a swatch, or dragging the tint sliders):
        // repaint, without rebuilding materials and their shaders.
        if let (t, h) = appliedFinish, t == texture {
            if h != hardware {
                metal.diffuse.contents = hardware.color
                metal.roughness.contents = NSNumber(value: Double(hardware.roughness))
                appliedFinish = (texture, hardware)
            }
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.09 : 0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
            adjustHighlights(color.color)
            paint(color.color, stitching: stitching)
            SCNTransaction.commit()
            return
        }
        appliedFinish = (texture, hardware)
        adjustHighlights(color.color)
        updateDrape(for: texture)
        let normal = Textures.normalMap(for: texture)
        // Every leather part is mapped at true size now, so straps and flap
        // share the body's grain.
        for (material, tiling) in [(leather, texture.tiling), (trim, texture.tiling)] {
            material.diffuse.contents = color.color
            material.roughness.contents = Textures.roughnessMap(for: texture)
            material.roughness.contentsTransform = SCNMatrix4MakeScale(tiling, tiling, 1)
            material.roughness.wrapS = .repeat
            material.roughness.wrapT = .repeat
            material.ambientOcclusion.contents = Textures.occlusionMap(for: texture)
            material.ambientOcclusion.contentsTransform = SCNMatrix4MakeScale(tiling, tiling, 1)
            material.ambientOcclusion.wrapS = .repeat
            material.ambientOcclusion.wrapT = .repeat
            material.multiply.contents = Textures.mottle()
            material.multiply.contentsTransform = SCNMatrix4MakeScale(tiling * 0.12, tiling * 0.12, 1)
            material.multiply.wrapS = .repeat
            material.multiply.wrapT = .repeat
            // Never exactly zero: one shader for every leather, so switching
            // to a glossy one doesn't stall on a shader compile.
            material.clearCoat.contents = NSNumber(value: max(0.002, Double(texture.clearCoat)))
            material.clearCoatRoughness.contents = NSNumber(value: 0.12)
            material.normal.contents = normal
            material.normal.intensity = texture.normalIntensity
            material.normal.contentsTransform = SCNMatrix4MakeScale(tiling, tiling, 1)
        }
        interior.diffuse.contents = (color.color.blended(withFraction: 0.5, of: NSColor(srgbRed: 0.42, green: 0.38, blue: 0.4, alpha: 1)) ?? color.color).blended(withFraction: 0.3, of: .black)
        interior.normal.contents = normal
        interior.normal.intensity = texture.normalIntensity * 0.7
        interior.normal.contentsTransform = SCNMatrix4MakeScale(texture.tiling * 0.3, texture.tiling * 0.3, 1)
        edge.diffuse.contents = color.color.blended(withFraction: 0.18, of: .black)
        // Tone-on-tone thread, a touch lighter than the leather.
        thread.diffuse.contents = stitching.color(on: color.color)
        metal.diffuse.contents = hardware.color
        metal.roughness.contents = NSNumber(value: Double(hardware.roughness))
        mirror(leather, into: handleLeather)
        let handleTiling = texture.tiling * 1.25
        handleLeather.normal.intensity = min(1, texture.normalIntensity * 1.15)
        // Handles are handled leather: dry and matte, no sheen.
        handleLeather.roughness.contents = NSNumber(value: 0.97)
        handleLeather.clearCoat.contents = NSNumber(value: 0)
        handleLeather.fresnelExponent = 0
        handleLeather.normal.contentsTransform = SCNMatrix4MakeScale(handleTiling, handleTiling, 1)
        handleLeather.roughness.contentsTransform = SCNMatrix4MakeScale(handleTiling, handleTiling, 1)
        handleLeather.ambientOcclusion.contentsTransform = SCNMatrix4MakeScale(handleTiling, handleTiling, 1)
        mirror(trim, into: flapTrim)
        mirror(interior, into: flapInterior)
        // The flap's underside is lined in chèvre (goatskin) in the same colour,
        // a shade deeper, with its own fine grain whatever the outside leather.
        let lining = Textures.normalMap(for: .chevre)
        let liningTiling = LeatherTexture.chevre.tiling * 0.35
        // Same colour as the outside, a shade deeper, never grey.
        flapInterior.diffuse.contents = color.color.blended(withFraction: 0.18, of: .black) ?? color.color
        flapInterior.normal.contents = lining
        flapInterior.normal.intensity = 0.2
        flapInterior.normal.contentsTransform = SCNMatrix4MakeScale(liningTiling, liningTiling, 1)
        flapInterior.ambientOcclusion.contents = Textures.occlusionMap(for: .chevre)
        flapInterior.ambientOcclusion.contentsTransform = SCNMatrix4MakeScale(liningTiling, liningTiling, 1)
        flapInterior.roughness.contents = NSNumber(value: 0.8)
        flapInterior.clearCoat.contents = NSNumber(value: 0)
        syncShapeMaterials()
        fur.diffuse.contents = color.color.blended(withFraction: 0.12, of: .white) ?? color.color
    }

    // MARK: - Keychain

    /// Every keychain built once, unattached, so its shaders can be compiled
    /// before it's first chosen.
    @MainActor
    func charmPreviews() -> [SCNNode] {
        Charm.allCases.compactMap { CharmBuilder.make($0, metal: metal, fur: fur) }
    }

    @MainActor
    func setCharm(_ charm: Charm) {
        guard charm != self.charm else { return }
        self.charm = charm
        charmPivot.childNodes.forEach { $0.removeFromParentNode() }
        guard let node = CharmBuilder.make(charm, metal: metal, fur: fur) else { return }
        node.enumerateHierarchy { n, _ in n.categoryBitMask = Self.hitMask }
        charmPivot.addChildNode(node)
    }

    /// - angle: the charm pendulum's world angle; roll: the bag's swing.
    func poseCharm(angle: Float, roll: Float, dust: Float) {
        charmPivot.isHidden = dust < 0.7 || charm == .none
        let swing = angle - roll
        if charmMount.side == 0 {
            // On the front: leans out over the panel, swings side to side.
            let tilt = -charmMount.lean - (design == nil ? lastFrontTilt : 0)
            charmPivot.simdOrientation = simd_quatf(angle: tilt, axis: [1, 0, 0])
                * simd_quatf(angle: swing, axis: [0, 0, 1])
        } else {
            // On a side: free to swing outwards, cushioned against the bag.
            let s = charmMount.side
            var out = -s * swing
            let rest = charmMount.lean
            if out < rest { out = rest - (rest - out) * 0.12 }
            charmPivot.simdOrientation = simd_quatf(angle: -s * out, axis: [0, 0, 1])
                * simd_quatf(angle: -0.12, axis: [1, 0, 0])
        }
    }

    /// The studio light clips the crown and folds on pale hides. Ease the
    /// diffuse response there without dulling the fittings or darker dyes.
    private func adjustHighlights(_ color: NSColor) {
        guard design == nil, let c = color.usingColorSpace(.sRGB) else { return }
        let lightness = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        let intensity = 1 - 0.15 * CGFloat(smoothstep(0.62, 0.85, Float(lightness)))
        for material in [leather, trim, handleLeather, flapTrim, edge, thread] {
            material.diffuse.intensity = intensity
        }
        for pair in shapeCopies { pair.copy.diffuse.intensity = pair.original.diffuse.intensity }
    }

    private func paint(_ c: NSColor, stitching: Stitching) {
        // The pompom is dyed to match, a touch lighter and softer.
        fur.diffuse.contents = c.blended(withFraction: 0.12, of: .white) ?? c
        for m in [leather, trim, handleLeather, flapTrim] { m.diffuse.contents = c }
        let inside = (c.blended(withFraction: 0.5, of: NSColor(srgbRed: 0.42, green: 0.38, blue: 0.4, alpha: 1)) ?? c)
            .blended(withFraction: 0.3, of: .black)
        interior.diffuse.contents = inside
        edge.diffuse.contents = c.blended(withFraction: 0.18, of: .black)
        thread.diffuse.contents = stitching.color(on: c)
        flapInterior.diffuse.contents = c.blended(withFraction: 0.18, of: .black) ?? c
        for pair in shapeCopies { pair.copy.diffuse.contents = pair.original.diffuse.contents }
    }

    /// Extruded shapes (flap, tabs) stretch the whole texture over their
    /// bounding box and aren't tessellated until drawn, so instead each gets
    /// its own copy of the leather scaled to its real size.
    private var shapeFixes: [(node: SCNNode, originals: [SCNMaterial], size: SIMD2<Float>)] = []
    private var shapeCopies: [(original: SCNMaterial, copy: SCNMaterial)] = []

    private func collectShapeFixes() {
        let leatherish: [SCNMaterial] = [leather, trim, flapTrim, flapInterior]
        bag.enumerateHierarchy { node, _ in
            guard let shape = node.geometry as? SCNShape,
                  shape.materials.contains(where: { m in leatherish.contains { $0 === m } }),
                  let path = shape.path else { return }
            let b = path.bounds
            shapeFixes.append((node, shape.materials, [Float(max(b.width, 0.001)), Float(max(b.height, 0.001))]))
        }
    }

    private func syncShapeMaterials() {
        shapeCopies.removeAll()
        for fix in shapeFixes {
            fix.node.geometry?.materials = fix.originals.map { original in
                guard let copy = original.copy() as? SCNMaterial else { return original }
                // Matched by eye to the body's grain size.
                let scale = SCNMatrix4MakeScale(CGFloat(fix.size.x) * 2.5, CGFloat(fix.size.y) * 2.5, 1)
                for prop in [copy.diffuse, copy.normal, copy.roughness, copy.ambientOcclusion] {
                    prop.contentsTransform = SCNMatrix4Mult(scale, prop.contentsTransform)
                }
                shapeCopies.append((original, copy))
                return copy
            }
        }
    }

    // MARK: - Pose

    /// - open: 0 closed … 1 fully open.
    /// - lockAngle / clocheAngle: world angles of the dangling pieces.
    /// - roll: current swing of the bag, so dangling pieces hang straight down.
    func pose(open a: Float, lockAngle: Float, clocheAngle: Float, roll: Float,
              frontHandleTilt: Float = 0, backHandleTilt: Float = 0, full: Float = 0, flapFlex: Float = 0,
              lockLift: Float = 0, clocheLift: Float = 0) {
        if let design {
            design.pose(BagPose(open: a, roll: roll, lockAngle: lockAngle, clocheAngle: clocheAngle,
                                lockLift: lockLift, clocheLift: clocheLift, frontHandleTilt: frontHandleTilt,
                                backHandleTilt: backHandleTilt, full: full, flapFlex: flapFlex))
            return
        }
        let twist = smoothstep(0.0, 0.12, a)
        let lift = smoothstep(0.2, 0.6, a)
        let mouth = smoothstep(0.35, 0.95, a)

        // 1. The touret's swivel turns from upright (locked) to flat, in line
        //    with the slots in the sangle plates.
        twistBar.simdEulerAngles = [0, 0, .pi / 2 * (1 - twist)]

        // 2. The front panel stands up straighter and moves forward as the bag
        //    opens; the keepers and touret ride on it. Each strap's tip lifts
        //    off the touret, swings out from its keeper and droops aside.
        let panelTilt = Birkin.dropTilt * (1 - 0.35 * mouth)
        sangleFrame.simdPosition = [0, Birkin.touretRest.y, Birkin.touretRest.z + 0.011 * mouth]
        sangleFrame.simdEulerAngles = [panelTilt, 0, 0]
        rearTabs.simdPosition = [0, 0, -0.011 * mouth]
        let tipLift = smoothstep(0.07, 0.22, a), aside = smoothstep(0.19, 0.43, a)
        for t in sangleTips {
            // Closed, the right plate lies over the left.
            let overlap: Float = t.side > 0 ? 0.035 * (1 - tipLift) : 0
            t.node.simdOrientation = simd_quatf(angle: t.side * (overlap + 0.7 * tipLift - 0.38 * aside), axis: [0, 1, 0])
                * simd_quatf(angle: t.side * 0.54 * aside, axis: [0, 0, 1])
        }

        // 3. The lid stops just inside the rear handle. The front unfolds
        // at its own crease, then folds down first on the way back. Both
        // angles follow the same spring so a mid-close reversal is continuous.
        flapHinge.simdPosition = Birkin.hingeRest + SIMD3(0, 0, -0.03 * mouth)
        let travel = Birkin.clamp01((a - 0.15) / 0.85)
        let angle = -1.52 * travel * smoothstep(0, 0.32, travel) + flapFlex * (1 - lift)
        let unfold = -1.39 * smoothstep(0.35, 1, a)
        flapHinge.simdEulerAngles = [angle, 0, 0]
        lidMorph?.set(cos(angle) - 1, sin(angle), cos(unfold) - 1, sin(unfold))
        dropHinge.simdEulerAngles = [Birkin.dropTilt + unfold, 0, 0]

        // 4. The gussets unfold and the panels part, taking the handles with them.
        lastMouth = mouth
        lastFull = full
        for m in bodyMorphs { m.set(mouth, full) }
        frontHandle.simdPosition = [0, 0, 0.019 * mouth]
        backHandle.simdPosition = [0, 0, -0.019 * mouth]
        // The handle openings guide the rolls upright as the flap seats.
        // Blend out the free swing so they cannot rebound through the leather.
        let guide = smoothstep(0.18, 0.86, a)
        let frontHandleTilt = guide * (0.75 * BagPhysics.frontLean + 0.25 * frontHandleTilt)
        let backHandleTilt = guide * (0.75 * BagPhysics.backLean + 0.25 * backHandleTilt)
        frontArc.simdEulerAngles = [frontHandleTilt, 0, 0]
        lastFrontTilt = frontHandleTilt
        backArc.simdEulerAngles = [backHandleTilt, 0, 0]
        touret.simdPosition = Birkin.touretRest + SIMD3(0, 0, 0.02 * mouth)
        touret.simdEulerAngles = [panelTilt, 0, 0]

        // Padlock hangs from the handle beside the clochette, resting on the flap.
        // (These hang from the front handle, so they ride along as it flops and
        // counter-rotate to keep hanging down.) They fan apart as the mouth opens.
        lockPivot.simdPosition = lockRest - Birkin.frontArcOrigin
        lockPivot.simdOrientation = simd_quatf(angle: Birkin.clocheRestTilt - lockLift - frontHandleTilt, axis: [1, 0, 0])
            * simd_quatf(angle: lockAngle - roll + 0.115 + 0.19 * mouth, axis: [0, 0, 1])

        // The clochette rests on the flap; once the flap lifts it hangs free.
        clochePivot.simdPosition = clocheRest - Birkin.frontArcOrigin
        clochePivot.simdOrientation = simd_quatf(angle: Birkin.clocheRestTilt - clocheLift - frontHandleTilt, axis: [1, 0, 0])
            * simd_quatf(angle: clocheAngle - roll - 0.15 - 0.18 * mouth, axis: [0, 0, 1])
    }

    private func mirror(_ src: SCNMaterial, into dst: SCNMaterial) {
        dst.lightingModel = src.lightingModel
        for (s, d) in [(src.diffuse, dst.diffuse), (src.roughness, dst.roughness), (src.metalness, dst.metalness),
                       (src.normal, dst.normal), (src.multiply, dst.multiply), (src.ambientOcclusion, dst.ambientOcclusion), (src.clearCoat, dst.clearCoat),
                       (src.clearCoatRoughness, dst.clearCoatRoughness)] {
            d.contents = s.contents
            d.intensity = s.intensity
            d.contentsTransform = s.contentsTransform
            d.wrapS = s.wrapS
            d.wrapT = s.wrapT
            d.mipFilter = .linear
        }
    }

    // MARK: - Scene

    // Scale the projection instead of resizing the Metal surface. The lens
    // stays at the same position and angle, preserving perspective.
    func setViewportScale(_ scale: CGFloat) {
        let halfAngle = CGFloat(25.11) * .pi / 360
        camera.camera?.fieldOfView = atan(tan(halfAngle) / scale) * 360 / .pi
    }

    private func setUpScene() {
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = Textures.environment()
        scene.lightingEnvironment.intensity = 0.82

        let cam = SCNCamera()
        // Wider view for the roomier window; the bag stays the same size on screen.
        cam.zNear = 0.1
        cam.zFar = 30
        // Soft contact shadows in creases, under the flap and around hardware.
        cam.screenSpaceAmbientOcclusionIntensity = 0
        cam.screenSpaceAmbientOcclusionRadius = 0.06
        cam.screenSpaceAmbientOcclusionNormalThreshold = 0.3
        cam.screenSpaceAmbientOcclusionDepthThreshold = 0.05
        camera.camera = cam
        setViewportScale(1)
        camera.simdPosition = [0, 0.62, 6]
        camera.simdEulerAngles = [-atan(0.67 / 6), 0, 0]
        scene.rootNode.addChildNode(camera)

        // Key light with soft shadows, so the flap shades the body and the
        // hardware sits on the leather instead of floating.
        let key = SCNNode()
        let light = SCNLight()
        light.type = .directional
        light.intensity = 1000
        light.color = NSColor(srgbRed: 0.98, green: 0.98, blue: 1.0, alpha: 1)
        light.castsShadow = true
        light.shadowMapSize = CGSize(width: 1024, height: 1024)
        light.shadowRadius = 10
        light.shadowSampleCount = 4
        light.shadowColor = NSColor(white: 0, alpha: 0.3)
        light.shadowBias = 2
        light.orthographicScale = 1.4
        light.zNear = 0.1
        light.zFar = 20
        light.automaticallyAdjustsShadowProjection = false
        key.light = light
        // Upper left and in front, like a soft studio window: the front reads
        // bright, the gussets and base fall gently into shade.
        key.simdPosition = [-3, 4.6, 4.4]
        key.look(at: SCNVector3(0, 0.2, 0))
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light!.type = .ambient
        fill.light!.intensity = 90
        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light!.type = .directional
        rim.light!.intensity = 520
        rim.light!.color = NSColor(srgbRed: 0.95, green: 0.97, blue: 1, alpha: 1)
        rim.simdPosition = [3, 2.5, -4]
        rim.look(at: SCNVector3(0, 0.2, 0))
        scene.rootNode.addChildNode(rim)
        scene.rootNode.addChildNode(fill)

        pivot.simdPosition = Self.pivotBase
        scene.rootNode.addChildNode(pivot)
        bag.simdPosition = [0, -Self.handleTop, 0]
        pivot.addChildNode(bag)
    }

    private func setUpMaterials() {
        for m in [leather, trim, interior, edge, thread] {
            m.lightingModel = .physicallyBased
            m.metalness.contents = NSNumber(value: 0)
            m.normal.wrapS = .repeat
            m.normal.wrapT = .repeat
        }
        interior.roughness.contents = NSNumber(value: 0.85)
        interior.isDoubleSided = true
        edge.roughness.contents = NSNumber(value: 0.35)
        thread.roughness.contents = NSNumber(value: 0.75)

        // Satin-polished hardware.
        metal.lightingModel = .physicallyBased
        metal.metalness.contents = NSNumber(value: 1)
        metal.roughness.contents = NSNumber(value: 0.2)
    }

    // MARK: - Body

    /// The four sizes share three drapes. Cache only the immutable patterns.
    /// Materials and morph weights belong to each individual bag.
    private struct BodyPiece {
        enum Surface { case body, band, piping, thread }
        let surface: Surface
        let base: RawMesh
        let targets: [RawMesh]
    }

    private static let bodyPatterns = Dictionary(uniqueKeysWithValues:
        Set(LeatherTexture.allCases.map(Birkin.drape)).map { ($0, pattern(drape: $0)) }
    )

    private static func pattern(drape: Float) -> [BodyPiece] {
        let sets = Birkin.sections(drape: drape)
        let segments = 320
        func shell(_ s: [Mesh.Section]) -> RawMesh {
            Birkin.bodyMesh(s, segments: segments, inset: 0.012, liningFrom: 0.42, drape: drape)
        }
        var closed = shell(sets.closed)
        closed.colors = Birkin.foldColors(closed, segments: segments, rows: sets.closed.count)
        let opened = shell(sets.open), full = shell(sets.full)
        var pieces = [BodyPiece(surface: .body, base: closed, targets: [opened, full])]

        // The four side openings are mirror images. Use the front right
        // one as the anchor for each pose, including a bag filled with files.
        let row = sets.closed.firstIndex { $0.y >= Birkin.touretRest.y }!
        let anchor = row * (segments + 1) + Birkin.Slot.gussetColumn(segments)
        for side: Float in [-1, 1] {
            let rest = Birkin.strapThrough(side: side, open: 0, crossing: closed.pos[anchor])
            let wide = Birkin.strapThrough(side: side, open: 1, crossing: opened.pos[anchor])
            let stuffed = Birkin.strapThrough(side: side, open: 0, crossing: full.pos[anchor])
            pieces.append(BodyPiece(surface: .band, base: rest.band, targets: [wide.band, stuffed.band]))
            for i in rest.seams.indices {
                pieces.append(BodyPiece(surface: .thread, base: rest.seams[i], targets: [wide.seams[i], stuffed.seams[i]]))
            }
        }

        // Where the front and back panels meet the gussets: a piped edge with
        // a row of saddle stitching beside it on the panel.
        for sz: Float in [-1, 1] {
            func edgeTube(_ s: [Mesh.Section]) -> RawMesh {
                Mesh.tubeMesh(Birkin.piping(s, sz: sz, drape: drape), radius: Self.seamRadius, sides: 8)
            }
            pieces.append(BodyPiece(surface: .piping, base: edgeTube(sets.closed),
                                    targets: [edgeTube(sets.open), edgeTube(sets.full)]))
            for sx: Float in [-1, 1] {
                func stitching(_ s: [Mesh.Section]) -> RawMesh {
                    let p = Birkin.seamPath(s, sx: sx, sz: sz, part: 1, drape: drape)
                    return Mesh.stitchesMesh(along: p.path, normals: p.normals, count: 54)
                }
                pieces.append(BodyPiece(surface: .thread, base: stitching(sets.closed),
                                        targets: [stitching(sets.open), stitching(sets.full)]))
            }
        }
        return pieces
    }

    private func buildBody(drape: Float) {
        self.drape = drape
        bodyParts.childNodes.forEach { $0.removeFromParentNode() }
        bodyMorphs = Self.bodyPatterns[drape]!.map { piece in
            let materials: [SCNMaterial] = switch piece.surface {
            case .body: [leather, interior]
            case .band: [trim, edge]
            case .piping: [edge]
            case .thread: [thread]
            }
            return MorphedMesh(piece.base, targets: piece.targets, materials: materials)
        }
        for m in bodyMorphs { bodyParts.addChildNode(m.node) }

        if bodyParts.parent == nil { bag.addChildNode(bodyParts) }
        for m in bodyMorphs { m.set(lastMouth, lastFull) }
    }

    /// A different leather drapes differently: rebuild the body to suit.
    private func updateDrape(for texture: LeatherTexture) {
        let wanted = Birkin.drape(texture)
        guard design == nil, wanted != drape else { return }
        let old = Set(bodyParts.childNodes.map(ObjectIdentifier.init))
        buildBody(drape: wanted)
        shadowCasters.removeAll { old.contains(ObjectIdentifier($0)) }
        for node in bodyParts.childNodes {
            node.categoryBitMask = Self.hitMask
            node.castsShadow = bagCastsShadows
            shadowCasters.append(node)
        }
    }

    /// Four metal feet, tapering to the floor.
    private func buildFeet() {
        for x: Float in [-0.41, 0.41] {
            for z: Float in [-0.19, 0.19] {
                let foot = SCNCone(topRadius: 0.022, bottomRadius: 0.016, height: CGFloat(Birkin.footDrop))
                foot.radialSegmentCount = 32
                foot.materials = [metal]
                let node = SCNNode(geometry: foot)
                node.simdPosition = [x, -Birkin.footDrop / 2, z]
                bag.addChildNode(node)
                feet.append(node)
            }
        }
    }

    // MARK: - Handles

    /// Rolled handles with the seam underneath, flattening where they feed
    /// into the cut leather tabs stitched to each panel.
    private func buildHandles() {
        let (rise, radius) = Birkin.handle(for: style)
        for (node, side) in [(frontHandle, Float(1)), (backHandle, Float(-1))] {
            let origin = side > 0 ? Birkin.frontArcOrigin : Birkin.backArcOrigin
            let arc = side > 0 ? frontArc : backArc
            arc.simdPosition = origin
            let path = Birkin.handlePath(side: side, rise: rise)
            // Flatten the roll as it feeds through the round cut into the tab,
            // burying its cut end in the tab.
            let sides = 20
            var roll = Mesh.tubeMesh(path, radius: radius, sides: sides)
            for i in roll.pos.indices {
                let centre = path[i / (sides + 1)]
                let round = smoothstep(0.61, 0.667, centre.y)
                roll.pos[i].z = centre.z + (roll.pos[i].z - centre.z) * (0.2 + 0.8 * round)
            }
            let tube = roll.geometry()
            tube.materials = [handleLeather]
            let tubeNode = SCNNode(geometry: tube)
            tubeNode.simdPosition = -origin
            arc.addChildNode(tubeNode)

            // The roll's seam runs along its underside, stitched beside it.
            var seam: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
            for i in path.indices {
                let t = path[min(i + 1, path.count - 1)] - path[max(0, i - 1)]
                let n = simd_normalize(SIMD3<Float>(-t.y, t.x, 0))
                seam.append(path[i] + n * radius)
                normals.append(n)
            }
            let piping = Mesh.tube(seam, radius: 0.0028, sides: 6)
            piping.materials = [edge]
            let pipingNode = SCNNode(geometry: piping)
            pipingNode.simdPosition = -origin
            arc.addChildNode(pipingNode)
            let sewn = Mesh.stitches(along: seam.map { $0 + SIMD3(0, 0, side * 0.006) }, normals: normals,
                                     width: 0.0026, height: 0.0015)
            sewn.materials = [thread]
            let sewnNode = SCNNode(geometry: sewn)
            sewnNode.simdPosition = -origin
            arc.addChildNode(sewnNode)
            node.addChildNode(arc)

            for x in [-Birkin.handleX, Birkin.handleX] {
                let tab = cutPiece(Birkin.handleTab(), thickness: 0.012, bevel: 0.002,
                                   front: handleLeather, back: handleLeather, edge: edge)
                tab.renderingOrder = 0
                tab.simdPosition = [x, 0.63, side * 0.104]
                // Leans with the panel, turned to face out on the back.
                // (SceneKit's Euler angles apply yaw before pitch, so compose.)
                tab.simdOrientation = simd_quatf(angle: side * Birkin.dropTilt, axis: [1, 0, 0])
                    * simd_quatf(angle: side > 0 ? 0 : .pi, axis: [0, 1, 0])
                let hem: [SIMD3<Float>] = [[-0.015, -0.016, 0.006], [-0.036, -0.058, 0.006], [-0.037, -0.11, 0.006],
                                           [0, -0.143, 0.006], [0.037, -0.11, 0.006], [0.036, -0.058, 0.006],
                                           [0.015, -0.016, 0.006]]
                let st = Mesh.stitches(along: hem, normals: Array(repeating: [0, 0, 1], count: hem.count))
                st.materials = [thread]
                tab.addChildNode(SCNNode(geometry: st))
                node.addChildNode(tab)
            }

            if side > 0 {
                // The clochette and padlock share a leather loop round the
                // left leg, just above the flap.
                let i = path.firstIndex { $0.x < 0 && $0.y <= 0.707 } ?? path.count - 2
                loopCentre = path[i]
                loopAxis = simd_normalize(path[i - 1] - path[i + 1])
                clocheRest = loopCentre + SIMD3(-0.007, 0.004, -0.013)
                lockRest = loopCentre + SIMD3(0.007, 0.004, -0.013)
                // A keychain clips round the right leg, below the bend.
                let j = path.firstIndex { $0.y >= 0.75 } ?? 10
                charmMount = CharmMount(position: path[j], side: 0, lean: 0.4)
            }
            bag.addChildNode(node)
        }
    }

    // MARK: - Flap & sangles

    /// Flat leather piece cut from an outline and extruded to its thickness.
    /// SCNShape elements: front (+z), back, cut edge, front and back chamfers.
    private func cutPiece(_ path: NSBezierPath, thickness: CGFloat, bevel: CGFloat,
                          front: SCNMaterial, back: SCNMaterial, edge: SCNMaterial) -> SCNNode {
        path.windingRule = .evenOdd
        path.flatness = 0.002
        let shape = SCNShape(path: path, extrusionDepth: thickness)
        shape.chamferRadius = bevel
        shape.materials = [front, back, edge, front, back]
        let node = SCNNode(geometry: shape)
        node.renderingOrder = 10
        return node
    }

    private func buildFlap() {
        flapHinge.simdPosition = Birkin.hingeRest
        bag.addChildNode(flapHinge)
        // The lid: one rounded fold from end to end, following the crown.
        let shape = Birkin.lid()
        let zero = [SIMD3<Float>](repeating: .zero, count: shape.mesh.pos.count)
        let lid = MorphedMesh(shape.mesh, offsets: [
            (shape.cosine, zero), (shape.sine, zero),
            (shape.foldCosine, shape.normalCosine), (shape.foldSine, shape.normalSine)
        ], materials: [edge, flapTrim])
        lid.node.renderingOrder = 10
        lidMorph = lid
        flapHinge.addChildNode(lid.node)

        // The front of the flap, hinged along the fold.
        dropHinge.simdPosition = [0, 0, Birkin.flapDepth]
        flapHinge.addChildNode(dropHinge)
        let drop = cutPiece(Birkin.dropShape(), thickness: 0.014, bevel: 0.0025,
                            front: flapTrim, back: flapInterior, edge: edge)
        dropHinge.addChildNode(drop)
        func sew(_ path: [SIMD3<Float>]) {
            let sewn = path.map { $0 - SIMD3(0, 0, Birkin.foldBack($0.x)) }
            let st = Mesh.stitches(along: sewn, normals: Array(repeating: [0, 0, 1], count: sewn.count))
            st.materials = [thread]
            let node = SCNNode(geometry: st)
            node.renderingOrder = 5
            dropHinge.addChildNode(node)
        }
        sew((-20...20).map { i in
            let x = (Birkin.halfFlap - 0.009) * Float(i) / 20
            return [x, Birkin.flapTop(x) - 0.019, 0.007]
        })
        for cx in [-Birkin.handleX, Birkin.handleX] {
            sew((0...24).map { i in
                let a = Float.pi * (1.26 - 1.52 * Float(i) / 24)
                return [cx + 0.042 * cos(a), -0.117 + 0.042 * sin(a), 0.007]
            })
        }
        for (x0, x1) in Birkin.tabs {
            let z: Float = 0.007, l = x0 + 0.009, r = x1 - 0.009, bottom = Birkin.tabBottom + 0.009, c = Birkin.tabCut
            sew([[l, -0.171, z], [l, bottom + c, z], [l + c, bottom, z], [r - c, bottom, z], [r, bottom + c, z], [r, -0.171, z]])
        }
    }

    /// Sangles: each strap comes out of a slit at the front corner, runs
    /// through a fixed keeper and ends in a stitched plate over the touret.
    /// The middle section is built with the gusset so it follows the folds.
    /// The other end is sewn to the back panel.
    private func buildStraps() {
        sangleFrame.simdPosition = Birkin.touretRest
        sangleFrame.simdEulerAngles = [Birkin.dropTilt, 0, 0]
        bag.addChildNode(sangleFrame)
        let keeper: Float = 0.269, entry = Birkin.Slot.x - 0.014
        for side: Float in [-1, 1] {
            let node = SCNNode()
            node.simdPosition = [side * entry, 0, 0.014]
            let tip = SCNNode()
            tip.simdPosition = [side * (keeper - entry), 0, 0]
            func strap(_ parent: SCNNode, _ length: Float) {
                let b = box(CGFloat(length), 0.049, 0.01, chamfer: 0.002, material: trim)
                b.simdPosition = [-side * length / 2, 0, 0]
                parent.addChildNode(b)
                for dy: Float in [-0.017, 0.017] {
                    let st = Mesh.stitches(along: [[-side * length, dy, 0.005], [0, dy, 0.005]],
                                           normals: [[0, 0, 1], [0, 0, 1]], spacing: 0.01, length: 0.0075)
                    st.materials = [thread]
                    parent.addChildNode(SCNNode(geometry: st))
                }
            }
            strap(node, entry - keeper)
            strap(tip, keeper - 0.04)
            // Only the overlapping ends stack; each plate stays on its own strap.
            let plate = SCNNode()
            plate.simdPosition = [-side * (keeper - 0.032), 0, 0.008]
            plate.addChildNode(box(0.108, 0.048, 0.007, chamfer: 0.003, material: metal))
            for y: Float in [-0.012, 0.012] {
                let stud = SCNSphere(radius: 0.0046)
                stud.segmentCount = 12
                stud.materials = [metal]
                let s = SCNNode(geometry: stud)
                s.simdPosition = [side * 0.042, y, 0.003]
                plate.addChildNode(s)
            }
            let hole = box(0.031, 0.01, 0.001, chamfer: 0.0004, material: slot)
            hole.simdPosition = [-side * 0.021, 0, 0.0036]
            hole.castsShadow = false
            plate.addChildNode(hole)
            tip.addChildNode(plate)
            node.addChildNode(tip)
            // The keeper stays fixed to the front panel as the strap swings free.
            let bar = SCNNode()
            bar.simdPosition = [side * keeper, 0, 0.023]
            bar.addChildNode(box(0.016, 0.074, 0.012, chamfer: 0.005, material: metal))
            for y: Float in [-0.032, 0.032] {
                let leg = box(0.015, 0.012, 0.029, chamfer: 0.005, material: metal)
                leg.simdPosition = [0, y, -0.01]
                bar.addChildNode(leg)
            }
            sangleFrame.addChildNode(node)
            sangleFrame.addChildNode(bar)
            sangleTips.append((tip, side))

            let tail = cutPiece(Birkin.strapEnd(side: side), thickness: 0.011, bevel: 0.002,
                                front: trim, back: trim, edge: edge)
            tail.renderingOrder = 0
            tail.simdPosition = [side * entry, Birkin.touretRest.y, -0.129]
            tail.simdOrientation = simd_quatf(angle: -Birkin.dropTilt, axis: [1, 0, 0])
                * simd_quatf(angle: .pi, axis: [0, 1, 0])
            let hem: [SIMD3<Float>] = [[0, 0.016, 0.006], [side * 0.079, 0.016, 0.006], [side * 0.109, 0, 0.006],
                                       [side * 0.079, -0.016, 0.006], [0, -0.016, 0.006]]
            let st = Mesh.stitches(along: hem, normals: Array(repeating: [0, 0, 1], count: hem.count))
            st.materials = [thread]
            tail.addChildNode(SCNNode(geometry: st))
            rearTabs.addChildNode(tail)
        }
        bag.addChildNode(rearTabs)
    }
    /// SceneKit's boxes and extruded shapes squeeze the whole texture onto
    /// every face, so a long strap gets its grain stretched. Re-map every
    /// leather part flat in bag space (picking the plane each face is most
    /// facing), so the grain is the same real size everywhere.
    private func remapLeatherUVs() {
        let leatherish: Set<ObjectIdentifier> = [leather, trim, flapTrim, flapInterior, handleLeather].map(ObjectIdentifier.init)
            .reduce(into: []) { $0.insert($1) }
        bag.enumerateHierarchy { node, _ in
            guard let g = node.geometry,
                  g is SCNBox || g is SCNShape || g is SCNTube || g is SCNCylinder
                    || (design != nil && g.sources(for: .texcoord).isEmpty),
                  g.materials.contains(where: { leatherish.contains(ObjectIdentifier($0)) }),
                  let vs = g.sources(for: .vertex).first,
                  let ns = g.sources(for: .normal).first else { return }
            // Boxes, tubes and cylinders are stored as unit shapes and sized by
            // SceneKit; bake their real dimensions in.
            var size = SIMD3<Float>(1, 1, 1)
            if let b = g as? SCNBox { size = [Float(b.width), Float(b.height), Float(b.length)] }
            if let t = g as? SCNTube { size = [Float(t.outerRadius * 2), Float(t.height), Float(t.outerRadius * 2)] }
            if let c = g as? SCNCylinder { size = [Float(c.radius * 2), Float(c.height), Float(c.radius * 2)] }
            // Before their first draw primitives are unit-sized; afterwards
            // SceneKit may already hold them at real size. Only scale unit data.
            let raw = Self.floats3(vs)
            let extent = raw.reduce(SIMD3<Float>(repeating: 0)) { simd_max($0, simd_abs($1)) }
            if simd_reduce_max(simd_abs(extent - SIMD3<Float>(repeating: 0.5))) > 0.01 { size = [1, 1, 1] }
            let pos = raw.map { $0 * size }
            let nrm = Self.floats3(ns).map { simd_normalize($0 / size) }
            guard pos.count == nrm.count, !pos.isEmpty else { return }
            let toBag = simd_mul(simd_inverse(bag.simdWorldTransform), node.simdWorldTransform)
            var uv: [SIMD2<Float>] = []
            uv.reserveCapacity(pos.count)
            for i in pos.indices {
                let p4 = toBag * SIMD4<Float>(pos[i], 1)
                let n4 = toBag * SIMD4<Float>(nrm[i], 0)
                let p = SIMD3<Float>(p4.x, p4.y, p4.z), n = simd_abs(SIMD3<Float>(n4.x, n4.y, n4.z))
                if n.x >= n.y && n.x >= n.z { uv.append([p.z, -p.y]) }
                else if n.y >= n.z { uv.append([p.x, p.z]) }
                else { uv.append([p.x, -p.y]) }
            }
            if node.parent === dropHinge, g is SCNShape {
                var flap = RawMesh(pos: pos, nrm: nrm, uv: uv, elements: g.elements.map(Mesh.triangles))
                Birkin.bendWings(&flap)
                let bent = flap.geometry()
                bent.materials = g.materials
                node.geometry = bent
                return
            }
            let uvSource = SCNGeometrySource(textureCoordinates: uv.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
            let copy = SCNGeometry(sources: [SCNGeometrySource(vertices: pos.map { SCNVector3($0) }),
                                             SCNGeometrySource(normals: nrm.map { SCNVector3($0) }), uvSource],
                                   elements: g.elements)
            copy.materials = g.materials
            node.geometry = copy
        }
    }

    private static func floats3(_ s: SCNGeometrySource) -> [SIMD3<Float>] {
        guard s.usesFloatComponents, s.bytesPerComponent == 4, s.componentsPerVector >= 3 else { return [] }
        var out: [SIMD3<Float>] = []
        out.reserveCapacity(s.vectorCount)
        s.data.withUnsafeBytes { raw in
            for i in 0..<s.vectorCount {
                let o = s.dataOffset + i * s.dataStride
                out.append([raw.load(fromByteOffset: o, as: Float.self),
                            raw.load(fromByteOffset: o + 4, as: Float.self),
                            raw.load(fromByteOffset: o + 8, as: Float.self)])
            }
        }
        return out
    }

    // MARK: - Touret & padlock

    private func buildHardware() {
        // The touret: a plate on the front panel with a raised, pierced swivel.
        touret.simdPosition = Birkin.touretRest
        touret.simdEulerAngles = [Birkin.dropTilt, 0, 0]
        bag.addChildNode(touret)
        let plate = box(0.053, 0.042, 0.035, chamfer: 0.005, material: metal)
        plate.simdPosition = [0, 0, -0.003]
        touret.addChildNode(plate)
        twistBar.simdPosition = [0, 0, 0.037]
        touret.addChildNode(twistBar)
        let post = SCNCylinder(radius: 0.019, height: 0.025)
        post.radialSegmentCount = 32
        post.materials = [metal]
        let postNode = SCNNode(geometry: post)
        postNode.simdPosition = [0, 0, -0.009]
        postNode.simdEulerAngles = [.pi / 2, 0, 0]
        twistBar.addChildNode(postNode)
        // Upright when locked, turned flat to open.
        let ring = SCNTorus(ringRadius: 0.015, pipeRadius: 0.005)
        ring.ringSegmentCount = 32
        ring.pipeSegmentCount = 12
        ring.materials = [metal]
        let ringNode = SCNNode(geometry: ring)
        ringNode.simdPosition = [0, 0, 0.015]
        twistBar.addChildNode(ringNode)

        // Cadenas: a small padlock with a tall shackle, hanging on a leather
        // loop from the front handle beside the clochette.
        frontArc.addChildNode(lockPivot)
        // A narrow leather loop, two layers folded round the shackle.
        for z: Float in [0.0345, 0.0295] {
            let layer = box(0.01, 0.284, 0.0032, chamfer: 0.0015, material: trim)
            layer.simdPosition = [0, -0.142, z]
            lockPivot.addChildNode(layer)
        }
        let fold = SCNCylinder(radius: 0.0045, height: 0.01)
        fold.radialSegmentCount = 16
        fold.materials = [trim]
        let foldNode = SCNNode(geometry: fold)
        foldNode.simdPosition = [0, -0.284, 0.032]
        foldNode.simdEulerAngles = [0, 0, .pi / 2]
        lockPivot.addChildNode(foldNode)
        var shacklePath: [SIMD3<Float>] = [[0.018, -0.326, 0.03]]
        for i in 0...40 {
            let ang = Float.pi * Float(i) / 40
            shacklePath.append([0.018 * cos(ang), -0.29 + 0.018 * sin(ang), 0.03])
        }
        shacklePath.append([-0.018, -0.326, 0.03])
        let shackle = Mesh.tube(shacklePath, radius: 0.0066, sides: 24)
        shackle.materials = [metal]
        lockPivot.addChildNode(SCNNode(geometry: shackle))
        let lockBody = box(0.064, 0.07, 0.03, chamfer: 0.006, material: metal)
        lockBody.simdPosition = [0, -0.355, 0.03]
        lockPivot.addChildNode(lockBody)
        // Grooves framing the face.
        for side: Float in [-1, 1] {
            for x: Float in [0.018, 0.023] {
                let groove = box(0.002, 0.063, 0.002, chamfer: 0.0008, material: metal)
                groove.simdPosition = [side * x, -0.355, 0.045]
                lockPivot.addChildNode(groove)
            }
            let groove = box(0.034, 0.002, 0.002, chamfer: 0.0008, material: metal)
            groove.simdPosition = [0, -0.355 + side * 0.004, 0.045]
            lockPivot.addChildNode(groove)
        }
    }

    /// A leather band wrapped snugly round the handle leg, where it leaves the flap.
    private func addHandleLoop() {
        let radius = CGFloat(Birkin.handle(for: style).radius)
        let band = SCNTube(innerRadius: radius, outerRadius: radius + 0.0045, height: 0.023)
        band.radialSegmentCount = 32
        band.materials = [trim]
        let node = SCNNode(geometry: band)
        node.simdPosition = loopCentre - Birkin.frontArcOrigin
        node.simdOrientation = simd_quatf(from: [0, 1, 0], to: loopAxis.y < 0 ? -loopAxis : loopAxis)
        frontArc.addChildNode(node)
    }

    private let slot: SCNMaterial = {
        let m = SCNMaterial()
        m.diffuse.contents = NSColor(white: 0.08, alpha: 1)
        m.lightingModel = .constant
        return m
    }()

    // MARK: - Clochette

    /// Leather bell holding the padlock key, on a strap looped round the front handle.
    private func buildClochette() {
        frontArc.addChildNode(clochePivot)
        addHandleLoop()
        // Doubled strap, its two layers parting slightly where they enter the bell.
        for (dz, tilt) in [(Float(0.004), Float(-0.012)), (Float(-0.0015), Float(0.01))] {
            let layer = box(0.018, 0.23, 0.0032, chamfer: 0.0015, material: trim)
            layer.simdPosition = [0, -0.115, 0.03 + dz]
            layer.simdEulerAngles = [tilt, 0, 0]
            clochePivot.addChildNode(layer)
        }

        let bell = Mesh.loft([
            .init(y: -0.078, w: 0.1, d: 0.034, n: 4.5),
            .init(y: -0.071, w: 0.106, d: 0.04, n: 4.5),
            .init(y: -0.055, w: 0.098, d: 0.038, n: 5),
            .init(y: -0.03, w: 0.082, d: 0.034, n: 6),
            .init(y: 0.03, w: 0.073, d: 0.031, n: 6),
            .init(y: 0.062, w: 0.071, d: 0.03, n: 6),
            .init(y: 0.075, w: 0.064, d: 0.027, n: 5),
            .init(y: 0.083, w: 0.048, d: 0.021, n: 4),
            .init(y: 0.087, w: 0.022, d: 0.01, n: 3),
        ], segments: 32, uvScale: 1)
        bell.materials = [leather, leather]
        let bellNode = SCNNode(geometry: bell)
        bellNode.simdPosition = [0, -0.305, 0.03]
        clochePivot.addChildNode(bellNode)
        // Stitched round the front, following the bell's flare.
        let path: [SIMD3<Float>] = [[-0.042, -0.07, 0.019], [-0.032, -0.03, 0.017], [-0.027, 0.055, 0.015],
                                    [0, 0.078, 0.012], [0.027, 0.055, 0.015], [0.032, -0.03, 0.017], [0.042, -0.07, 0.019]]
        let stitch = Mesh.stitches(along: path, normals: Array(repeating: [0, 0, 1], count: path.count),
                                   spacing: 0.01, length: 0.007)
        stitch.materials = [thread]
        bellNode.addChildNode(SCNNode(geometry: stitch))

        // The padlock key, cut as one silhouette like real stamped metal: its
        // round shoulder tucked into the clochette, a collar, a blade with a
        // rounded tip and a two-tooth bit.
        let key = SCNNode()
        // Solid primitives: tiny chamfered SCNShapes tessellate badly.
        let bow = SCNCylinder(radius: 0.017, height: 0.005)
        bow.radialSegmentCount = 40
        bow.materials = [metal]
        let bowNode = SCNNode(geometry: bow)
        bowNode.simdPosition = [0, -0.003, 0]
        bowNode.simdEulerAngles = [.pi / 2, 0, 0]
        key.addChildNode(bowNode)
        func bar(_ w: CGFloat, _ h: CGFloat, _ x: Float, _ y: Float, _ r: CGFloat) {
            let g = SCNBox(width: w, height: h, length: 0.005, chamferRadius: r)
            g.chamferSegmentCount = 6
            g.materials = [metal]
            let n = SCNNode(geometry: g)
            n.simdPosition = [x, y, 0]
            key.addChildNode(n)
        }
        bar(0.0116, 0.014, 0, -0.024, 0.0015)       // neck
        bar(0.02, 0.0065, 0, -0.033, 0.0024)        // collar
        bar(0.0104, 0.058, 0, -0.064, 0.0024)       // blade
        bar(0.016, 0.009, 0.0105, -0.0815, 0.0016)  // bit, lower tooth
        bar(0.012, 0.008, 0.0085, -0.069, 0.0016)   // bit, upper tooth
        // Tucked right up inside the clochette, as on a real bag.
        key.simdPosition = [0, -0.262, 0.03]
        key.simdEulerAngles = [0, 0, 0.05]
        key.simdScale = [1.25, 1.25, 1.25]
        clochePivot.addChildNode(key)
    }

    // MARK: - Contact shadow

    /// A faint, soft shadow just under the base, so the bag feels like an
    /// object floating above the desktop rather than a cut-out.
    private func makeContactShadow() -> SCNNode {
        let size = 128
        var px = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let dx = (Double(x) + 0.5) / Double(size) * 2 - 1
                let dy = (Double(y) + 0.5) / Double(size) * 2 - 1
                let r = min(1, (dx * dx + dy * dy).squareRoot())
                let a = pow(1 - r, 2.2) * 0.55
                px[(y * size + x) * 4 + 3] = UInt8(a * 255)
            }
        }
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        let plane = SCNPlane(width: 1.35, height: 0.8)
        let material = SCNMaterial()
        material.diffuse.contents = image
        material.lightingModel = .constant
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.simdEulerAngles = [-.pi / 2, 0, 0]
        node.simdPosition = [0, -0.035, 0]
        node.renderingOrder = -10
        node.castsShadow = false
        node.categoryBitMask = 1
        return node
    }

    // MARK: - Dust bag

    /// The cotton drawstring bag it arrives in, fitted to this bag.
    private func buildDustBag() {
        // Everything already on the bag that casts (the soft floor shadow
        // doesn't, and stays that way).
        bag.enumerateHierarchy { node, _ in if node.castsShadow { shadowCasters.append(node) } }
        let dust = DustBag(around: bag, printed: style.family == .birkin)
        dustBag = dust
        dust.node.enumerateHierarchy { node, _ in node.categoryBitMask = Self.hitMask }
        bag.addChildNode(dust.node)
    }

    /// 0 wrapped … 1 out of the dust bag. The drawstring loosens, then the
    /// cotton slides down off the bag and drops away.
    /// - drape, billow: the loose cotton's sideways lag and bounce.
    /// - cordAngles: the drawstring ends' pendulums (world angles).
    func setDust(_ u: Float, drape: Float = 0, billow: Float = 0, cordAngles: SIMD2<Float> = .zero, roll: Float = 0) {
        clochePivot.isHidden = u < 0.36
        lockPivot.isHidden = u < 0.36
        // The feet stand just below the cloth's seam until it has slid down
        // and pooled round them.
        for foot in feet { foot.isHidden = u < 0.15 }
        guard let dustBag else { return }
        // Wrapped, the bag is out of sight: it mustn't throw shadows through
        // the cloth (its handles would print a dark band on the front).
        let shadows = u > 0.12
        if shadows != bagCastsShadows {
            bagCastsShadows = shadows
            for node in shadowCasters { node.castsShadow = shadows }
        }
        dustBag.node.isHidden = u > 0.995
        guard u <= 0.995 else { return }
        // Solid cotton the whole way; it only fades as it drops out of view.
        dustBag.node.opacity = CGFloat(1 - smoothstep(0.78, 0.99, u))
        dustBag.pose(u, drape: drape, billow: billow, cordAngles: cordAngles - roll)
    }

    private func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, chamfer: CGFloat, material: SCNMaterial) -> SCNNode {
        let geometry = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        geometry.chamferSegmentCount = material === metal ? 8 : 4
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    // MARK: - Falling files

    /// Resolve the file's own icon on the worker. Ask for a representation
    /// close to its rendered size instead of painting a 512pt Retina canvas.
    nonisolated static func fileIcon(at path: String) -> CGImage? {
        let image = NSWorkspace.shared.icon(forFile: path)
        var rect = NSRect(x: 0, y: 0, width: 128, height: 128)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    func makeIcon(_ image: CGImage) -> SCNNode {
        let plane = SCNPlane(width: 0.2, height: 0.2)
        let material = SCNMaterial()
        material.diffuse.contents = image
        material.diffuse.minificationFilter = .linear
        material.diffuse.magnificationFilter = .linear
        material.diffuse.mipFilter = .linear
        material.lightingModel = .constant
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.castsShadow = false
        // Draw transparent icons after the flap and trim. The depth buffer
        // still hides them behind the front handle and inside the bag.
        node.renderingOrder = 100
        node.categoryBitMask = Self.iconMask
        icons.addChildNode(node)
        return node
    }
}

// MARK: - Export

extension BagRig {
    /// What each material paints, for the Windows export: recoloured parts
    /// by role; anything else keeps its own look.
    func materialRoles() -> [ObjectIdentifier: String] {
        var roles: [ObjectIdentifier: String] = [:]
        let named: [(SCNMaterial, String)] = [(leather, "leather"), (trim, "trim"), (flapTrim, "trim"),
                                              (handleLeather, "handle"), (interior, "interior"),
                                              (flapInterior, "lining"), (metal, "metal"), (edge, "edge"),
                                              (thread, "thread"), (fur, "fur")]
        for (material, role) in named { roles[ObjectIdentifier(material)] = role }
        for pair in shapeCopies {
            if let role = roles[ObjectIdentifier(pair.original)] { roles[ObjectIdentifier(pair.copy)] = role }
        }
        return roles
    }

    /// Parts that aren't the bag itself: the dust bag, keychain, dropped
    /// icons and the soft shadow under it.
    var nonBagNodes: [SCNNode] {
        var nodes = [charmPivot, icons]
        if let dustBag { nodes.append(dustBag.node) }
        bag.enumerateChildNodes { node, _ in if node.renderingOrder == -10 { nodes.append(node) } }
        return nodes
    }
}

/// Construct an independent scene off the UI thread. Only the controller
/// can use the rig once it's handed over. Serialize builds to limit peak
/// memory and let a requested style take priority over speculative ones.
actor BagBuilder {
    static let shared = BagBuilder()

    func build(style: BagStyle, texture: LeatherTexture, leather: Leather,
               hardware: Hardware, stitching: Stitching) -> sending BagRig {
        let rig = BagRig(style: style, texture: texture)
        rig.apply(leather: leather, texture: texture, hardware: hardware, stitching: stitching)
        return rig
    }
}
