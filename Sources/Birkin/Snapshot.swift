import Metal
import AppKit
import SceneKit
import SwiftUI
import UniformTypeIdentifiers

/// Development aid: `BIRKIN_SNAPSHOT=<dir> Birkin` renders the bag and the picker
/// offscreen to PNGs and quits, so visuals can be checked without screen capture.
@MainActor
enum Snapshot {
    static func runIfRequested(model: BagModel) -> Bool {
        if ProcessInfo.processInfo.environment["BIRKIN_BENCH"] != nil {
            let rig = BagRig()
            rig.apply(leather: Leather.all[0], texture: .togo, hardware: .gold)
            // BIRKIN_CHARM=<id> times it with a keychain hanging on.
            if let id = ProcessInfo.processInfo.environment["BIRKIN_CHARM"] { rig.setCharm(Charm.with(id: id)) }
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            renderer.scene = rig.scene
            renderer.pointOfView = rig.camera
            func time(_ label: String, _ body: () -> Void) {
                let t0 = CACurrentMediaTime(); body(); print(label, String(format: "%.2f ms", (CACurrentMediaTime() - t0) * 1000))
            }
            time("dust bag build") { _ = DustBag(around: rig.bag) }
            time("dust pose x120 (unwrapping)") { for i in 0..<120 { rig.setDust(Float(i) / 120, drape: 0.1) } }
            time("rig init") { _ = BagRig() }
            time("leather change with new drape") { rig.apply(leather: Leather.all[0], texture: .swift, hardware: .gold) }
            time("pose x120 (opening)") { for i in 0..<120 { rig.pose(open: Float(i) / 119, lockAngle: 0, clocheAngle: 0, roll: 0) } }
            time("pose x120 (idle)") { for _ in 0..<120 { rig.pose(open: 1, lockAngle: 0, clocheAngle: 0, roll: 0) } }
            time("render x60 1400px idle") { for _ in 0..<60 { _ = renderer.snapshot(atTime: 0, with: CGSize(width: 1400, height: 1400), antialiasingMode: .multisampling4X) } }
            time("render x60 1400px opening") { for i in 0..<60 { rig.pose(open: Float(i) / 59, lockAngle: 0, clocheAngle: 0, roll: 0); _ = renderer.snapshot(atTime: 0, with: CGSize(width: 1400, height: 1400), antialiasingMode: .multisampling4X) } }
            exit(0)
        }

        // BIRKIN_STUDIO=<dir> renders just the settings card, open, for the
        // first bag and for a duplicate, in light and dark.
        if let dir = ProcessInfo.processInfo.environment["BIRKIN_STUDIO"] {
            let out = URL(fileURLWithPath: dir)
            try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let copy = BagModel(duplicating: model, id: "00000000-0000-0000-0000-00000000D0D0")
            for (label, bag) in [("first", model), ("duplicate", copy)] {
                for dark in [false, true] {
                    // AppKit draws the real switches and sliders; the glass
                    // blur needs a live window, so it shows as a plain card.
                    let host = NSHostingView(rootView: StudioView(model: bag, floating: true, expanded: true))
                    host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    host.frame = NSRect(origin: .zero, size: host.fittingSize)
                    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                    window.contentView = host
                    host.layoutSubtreeIfNeeded()
                    if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                        host.cacheDisplay(in: host.bounds, to: rep)
                        let image = NSImage(size: host.bounds.size)
                        image.addRepresentation(rep)
                        write(image, to: out.appendingPathComponent("studio-\(label)-\(dark ? "dark" : "light").png"),
                              background: dark ? NSColor(white: 0.2, alpha: 1) : NSColor(white: 0.85, alpha: 1))
                    }
                }
            }
            copy.store.removeIfEmpty()
            copy.forgetSettings()
            exit(0)
        }

        // BIRKIN_BENCH_CHARMS=1 times each keychain's first (cold) and later builds.
        if ProcessInfo.processInfo.environment["BIRKIN_BENCH_CHARMS"] != nil {
            let metal = SCNMaterial(), fur = SCNMaterial()
            for charm in Charm.allCases where charm != .none {
                var t0 = CACurrentMediaTime()
                _ = CharmBuilder.make(charm, metal: metal, fur: fur)
                let cold = CACurrentMediaTime() - t0
                t0 = CACurrentMediaTime()
                _ = CharmBuilder.make(charm, metal: metal, fur: fur)
                print(charm.rawValue, String(format: "cold %.1f  warm %.2f ms", cold * 1000, (CACurrentMediaTime() - t0) * 1000))
            }
            exit(0)
        }

        if ProcessInfo.processInfo.environment["BIRKIN_BENCH_SWITCH"] != nil {
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            let only = ProcessInfo.processInfo.environment["BIRKIN_BENCH_SWITCH"].flatMap(BagStyle.init(rawValue:))
            for style in only.map({ Array(repeating: $0, count: 30) }) ?? BagStyle.allCases + BagStyle.allCases {
                var t0 = CACurrentMediaTime()
                let rig = BagRig(style: style)
                let build = CACurrentMediaTime() - t0
                t0 = CACurrentMediaTime()
                rig.apply(leather: Leather.all[0], texture: .togo, hardware: .gold)
                rig.setCharm(.bunny)
                let apply = CACurrentMediaTime() - t0
                t0 = CACurrentMediaTime()
                renderer.scene = rig.scene
                renderer.pointOfView = rig.camera
                _ = renderer.snapshot(atTime: 0, with: CGSize(width: 700, height: 700), antialiasingMode: .multisampling4X)
                let first = CACurrentMediaTime() - t0
                t0 = CACurrentMediaTime()
                _ = renderer.snapshot(atTime: 0, with: CGSize(width: 700, height: 700), antialiasingMode: .multisampling4X)
                print(style.rawValue, String(format: "build %.0f  apply %.0f  first %.0f  next %.0f ms", build * 1000, apply * 1000, first * 1000, (CACurrentMediaTime() - t0) * 1000))
            }
            exit(0)
        }
        if let path = ProcessInfo.processInfo.environment["BIRKIN_ICON"] {
            renderIcon(to: URL(fileURLWithPath: path))
            return true
        }
        guard let dir = ProcessInfo.processInfo.environment["BIRKIN_SNAPSHOT"] else { return false }
        let out = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        // BIRKIN_STYLE=<style> renders just that bag: front, three-quarter,
        // side, back and opening, in one colour and leather.
        if let styleID = ProcessInfo.processInfo.environment["BIRKIN_STYLE"] {
            let style = BagStyle.with(id: styleID)
            let env = ProcessInfo.processInfo.environment
            let leather = Leather.with(id: env["BIRKIN_LEATHER"] ?? "noir")
            let texture = LeatherTexture(rawValue: env["BIRKIN_TEXTURE"] ?? "") ?? .togo
            // BIRKIN_DUST=0,0.5,1 renders the dust bag at those stages instead
            // (BIRKIN_ROLL tilts it as if swinging, BIRKIN_DRAPE swings the cotton).
            if let dust = env["BIRKIN_DUST"] {
                let roll = Float(env["BIRKIN_ROLL"] ?? "") ?? 0
                let drape = Float(env["BIRKIN_DRAPE"] ?? "") ?? 0
                let rig = BagRig(style: style, texture: texture)
                rig.apply(leather: leather, texture: texture, hardware: .gold)
                let yaw = Float(env["BIRKIN_YAW"] ?? "") ?? Float(BagPhysics.restYaw)
                rig.pivot.simdOrientation = simd_quatf(angle: roll, axis: [0, 0, 1])
                    * simd_quatf(angle: yaw, axis: [0, 1, 0])
                rig.pose(open: 0, lockAngle: 0, clocheAngle: 0, roll: roll)
                let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
                renderer.scene = rig.scene
                renderer.pointOfView = rig.camera
                for u in dust.split(separator: ",").compactMap({ Float($0) }) {
                    rig.pivot.simdPosition = BagRig.pivotBase + SIMD3(0, DustBag.lift(at: u), 0)
                    rig.setDust(u, drape: drape, cordAngles: [drape, drape * 1.3], roll: roll)
                    rig.poseCharm(angle: 0, roll: roll, dust: u)
                    // BIRKIN_SNAPSHOT_SCALE=3 renders larger, for close-ups of the cord and stitching.
                    let k = CGFloat(Double(env["BIRKIN_SNAPSHOT_SCALE"] ?? "") ?? 1)
                    let image = renderer.snapshot(atTime: 0, with: CGSize(width: 800 * k, height: 760 * k), antialiasingMode: .multisampling4X)
                    write(image, to: out.appendingPathComponent("\(style.rawValue)-dust-\(Int(u * 100)).png"), background: .white)
                }
                return true
            }
            var views: [(String, Float, Float)] = [("front", 0, 0), ("three-quarter", 0.55, 0), ("side", 1.5708, 0),
                                                   ("back", 3.1416, 0), ("open", 0.35, 1), ("half-open", 0.35, 0.5)]
            // BIRKIN_CHARM_CLOSEUP=1 narrows the camera onto the keychain.
            let closeup = env["BIRKIN_CHARM_CLOSEUP"] != nil
            if closeup { views = [("charm-front", 0, 0), ("charm-three-quarter", 0.55, 0)] }
            // BIRKIN_VIEWS=name:yaw:open,… renders just those views; BIRKIN_LOOK=x,y,z
            // with BIRKIN_ZOOM=<factor> narrows the camera onto a point, for close-ups.
            if let list = env["BIRKIN_VIEWS"] {
                views = list.split(separator: ",").compactMap { item in
                    let f = item.split(separator: ":")
                    guard f.count == 3, let yaw = Float(f[1]), let open = Float(f[2]) else { return nil }
                    return (String(f[0]), yaw, open)
                }
            }
            let look = env["BIRKIN_LOOK"].map { $0.split(separator: ",").compactMap { Float($0) } }
            let zoom = CGFloat(Double(env["BIRKIN_ZOOM"] ?? "") ?? 1)
            for (name, yaw, open) in views {
                let rig = BagRig(style: style, texture: texture)
                rig.apply(leather: leather, texture: texture, hardware: .gold)
                rig.setCharm(Charm.with(id: env["BIRKIN_CHARM"]))
                rig.pivot.simdOrientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
                // Handles where they settle in the app as the bag opens.
                var p = BagPhysics()
                p.flap.x = Double(open)
                rig.pose(open: open, lockAngle: 0, clocheAngle: 0, roll: 0,
                         frontHandleTilt: Float(p.frontHandleTarget), backHandleTilt: Float(p.backHandleTarget))
                rig.poseCharm(angle: 0, roll: 0, dust: 1)
                if closeup {
                    let target = rig.charmAnchor.simdConvertPosition([0, -0.17, 0], to: nil)
                    rig.camera.look(at: SCNVector3(target))
                    rig.camera.camera?.fieldOfView = 4.2
                }
                let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
                renderer.scene = rig.scene
                renderer.pointOfView = rig.camera
                if let look, look.count == 3 {
                    rig.camera.look(at: SCNVector3(look[0], look[1], look[2]))
                    rig.camera.camera?.fieldOfView /= zoom
                }
                let k = CGFloat(Double(env["BIRKIN_SNAPSHOT_SCALE"] ?? "") ?? 1)
                let size = closeup ? CGSize(width: 900, height: 900) : CGSize(width: 800 * k, height: 760 * k)
                let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
                write(image, to: out.appendingPathComponent("\(style.rawValue)-\(name).png"), background: .white)
            }
            return true
        }

        let dustFrames: [Float] = [0, 0.35]
        let looks: [(String, LeatherTexture, Hardware, Double, Float)] = [("craie", .togo, .gold, 0, 0), ("etoupe", .togo, .gold, 0, 0), ("rose-sakura", .alligator, .palladium, 0, 0), ("rose-shocking", .croc, .gold, 0, 0)]
        _ = dustFrames
        for (id, texture, hardware, swing, flap) in looks {
            let rig = BagRig()
            rig.apply(leather: Leather.with(id: id), texture: texture, hardware: hardware)
            rig.pivot.simdOrientation = simd_quatf(angle: Float(swing), axis: [0, 0, 1])
                * simd_quatf(angle: 0.08, axis: [0, 1, 0])
            if swing > 0 {
                rig.pivot.simdOrientation = simd_quatf(angle: 1.3, axis: [0, 1, 0])
            }
            if id == "bleu-jean" {
                rig.pivot.simdOrientation = simd_quatf(angle: 1.45, axis: [0, 1, 0])
            }
            var p = BagPhysics()
            p.flap.x = Double(flap)
            rig.pose(open: flap, lockAngle: 0, clocheAngle: 0, roll: Float(swing),
                     frontHandleTilt: Float(p.frontHandleTarget), backHandleTilt: Float(p.backHandleTarget),
                     full: id == "etoupe" ? 1 : 0)
            if id == "rose-sakura" { rig.pivot.simdOrientation = simd_quatf(angle: -1.45, axis: [0, 1, 0]) }
            if id == "etoupe" { rig.pivot.simdOrientation = simd_quatf(angle: -1.45, axis: [0, 1, 0]) }
            if flap == 1, let icon = NSWorkspace.shared.icon(for: .pdf).cgImage(forProposedRect: nil, context: nil, hints: nil) {
                for (y, x) in [(Float(1.05), Float(0.02)), (0.62, -0.01)] {
                    let node = rig.makeIcon(icon)
                    node.simdPosition = [x, y, 0]
                    node.simdEulerAngles = [0, 0, 0.08]
                }
            }
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            renderer.scene = rig.scene
            renderer.pointOfView = rig.camera
            let image = renderer.snapshot(atTime: 0, with: CGSize(width: 800, height: 760), antialiasingMode: .multisampling4X)
            write(image, to: out.appendingPathComponent("bag-\(id)-\(texture.rawValue)-\(Int(flap * 100)).png"), background: .white)
        }

        for (name, scheme) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let view = StudioView(model: model, floating: true)
                .environment(\.colorScheme, scheme == .aqua ? .light : .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.nsImage {
                write(image, to: out.appendingPathComponent("studio-\(name).png"),
                      background: scheme == .aqua ? NSColor(white: 0.85, alpha: 1) : NSColor(white: 0.2, alpha: 1))
            }
        }
        return true
    }

    /// The 1024pt app icon: the bag on a soft macOS-style rounded square.
    private static func renderIcon(to url: URL) {
        let rig = BagRig()
        rig.apply(leather: .default, texture: .togo, hardware: .gold)
        rig.pivot.simdOrientation = simd_quatf(angle: 0.32, axis: [0, 1, 0])
        rig.camera.camera?.fieldOfView = 15
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = rig.scene
        renderer.pointOfView = rig.camera
        let bag = renderer.snapshot(atTime: 0, with: CGSize(width: 1024, height: 1024), antialiasingMode: .multisampling4X)

        let size = NSSize(width: 1024, height: 1024)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        // Standard macOS icon grid: 824pt rounded square centred in 1024.
        let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
        let path = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 20
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        NSGraphicsContext.current?.saveGraphicsState()
        shadow.set()
        NSColor.white.setFill()
        path.fill()
        NSGraphicsContext.current?.restoreGraphicsState()
        NSGradient(colors: [NSColor(srgbRed: 1, green: 0.97, blue: 0.97, alpha: 1),
                            NSColor(srgbRed: 0.96, green: 0.87, blue: 0.89, alpha: 1)])?
            .draw(in: path, angle: -90)
        path.addClip()
        bag.draw(in: tile.insetBy(dx: 40, dy: 40).offsetBy(dx: 0, dy: 24))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func write(_ image: NSImage, to url: URL, background: NSColor) {
        let size = image.size
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        background.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
