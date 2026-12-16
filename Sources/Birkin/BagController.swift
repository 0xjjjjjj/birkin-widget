import AppKit
import Combine
import SceneKit
import SwiftUI
import simd

/// Borderless, transparent window the bag lives in.
final class BagPanel: NSPanel {
    // Becomes key (without activating the app) when clicked, for arrow keys.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// SceneKit view that forwards input to the controller.
final class BagSceneView: SCNView {
    weak var controller: BagController?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        if controller?.key(event) != true { super.keyDown(with: event) }
    }
    override func mouseDown(with event: NSEvent) { controller?.mouseDown(event) }
    override func mouseDragged(with event: NSEvent) { controller?.mouseDragged(event) }
    override func mouseUp(with event: NSEvent) { controller?.mouseUp(event) }
    override func rightMouseDown(with event: NSEvent) { controller?.toggleStudio() }
    override func scrollWheel(with event: NSEvent) { controller?.scroll(event) }
    override func magnify(with event: NSEvent) { controller?.magnify(event) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        controller?.dropUpdated(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        controller?.dropUpdated(sender) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { controller?.dropExited() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        controller?.performDrop(sender) ?? false
    }
}

/// Hosting view that never takes clicks, for the count pill.
final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class PillState: ObservableObject {
    @Published var text = "Empty"
    @Published var visible = false
}

struct CountPill: View {
    @ObservedObject var state: PillState

    var body: some View {
        Text(state.text)
            .font(.system(size: 11.5, weight: .medium))
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(.primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Glass(material: .hudWindow).clipShape(Capsule()))
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .opacity(state.visible ? 1 : 0)
            .scaleEffect(state.visible ? 1 : 0.85, anchor: .bottom)
            .offset(y: state.visible ? 0 : 4)
            .animation(.spring(response: 0.32, dampingFraction: 0.78), value: state.visible)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: state.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
final class BagController: NSObject {
    private let model: BagModel
    private var rig: BagRig
    private let panel: BagPanel
    private let sceneView: BagSceneView
    private let pill = PillState()
    private let pillView: PassthroughHostingView<CountPill>
    private lazy var studio = StudioPanelController(model: model) { [weak self] in
        // Copies only need the other scenes if their picker is opened.
        guard let self, !self.model.isPrimary else { return }
        self.prepareNextStyle()
    }

    private var physics = BagPhysics()
    private var link: FrameClock?
    private var lastTimestamp: CFTimeInterval = 0
    /// Last time anything happened to the bag: a pointer, a drop, a setting.
    private var lastActivityAt: CFTimeInterval = CACurrentMediaTime()
    /// How much of the idle float is showing, 0…1. Eases out so the bag comes to rest.
    private var floatAmount: Double = 0
    /// The float runs this long after the last activity, then the loop pauses
    /// and nothing redraws until something wakes it.
    private static let floatSpan: CFTimeInterval = 30
    private var monitors: [Any] = []
    private var pointerTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    private var grabOffset = CGPoint.zero
    private var mouseDownAt = CGPoint.zero
    private var mouseDownTime: CFTimeInterval = 0
    private var draggedFar = false
    private var dropHovering = false
    private var pointerOverBag = false
    private var ignoringMouse = true
    private var pillHoldUntil: CFTimeInterval = 0
    private var tip: String?
    /// Opened by a click (rather than just for a drop).
    private var heldOpen = false
    private var lastTapTime: CFTimeInterval = 0

    private struct Falling {
        let node: SCNNode
        let start: SIMD3<Float>
        let spread: Float
        let duration: Double
        let delay: Double
        var elapsed: Double = 0
    }
    private var falling: [Falling] = []
    private var closeFlapAt: CFTimeInterval?

    /// Roomy enough that the open flap, a wide swing or a tilt never get clipped.
    private static let baseSize = CGSize(width: 500, height: 480)
    /// A new duplicate appears beside this frame instead of mid-screen.
    private var placeBeside: NSRect?

    // Keep the Metal surface stable throughout a pinch. Reallocating it
    // while SceneKit presents a frame can block the window for a second.
    private static let viewport: CGSize = {
        let s = BagScale.range.upperBound * BagStyle.birkin40.screenScale
        return CGSize(width: baseSize.width * s, height: baseSize.height * s)
    }()
    private var pendingScale: Double?

    // Preserve each bag's original interaction and bounce bounds inside
    // the shared viewport, including when the window is partly offscreen.
    private var bagRect = NSRect.zero
    var frame: NSRect { panel.convertToScreen(bagRect) }

    private var panelOrigin: CGPoint {
        CGPoint(x: physics.origin.x - bagRect.minX, y: physics.origin.y - bagRect.minY)
    }

    private var closed = false
    private let frameLog = FrameLog.make()
    private var lastBusy = false

    init(model: BagModel, beside: NSRect? = nil) {
        self.model = model
        placeBeside = beside
        rig = BagRig(style: model.style, texture: model.texture)
        let size = Self.viewport
        panel = BagPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        sceneView = BagSceneView(frame: NSRect(origin: .zero, size: size))
        pillView = PassthroughHostingView(rootView: CountPill(state: pill))
        super.init()
        // Give SceneKit the finished materials on its first frame. Changing
        // them during the first draw can block input on shader compilation.
        applyFinish(animated: false)
        configurePanel()
        configureSceneView()
        // SceneKit's prepare() skips the translucent pass until an icon
        // actually draws. Draw a clear texel inside the bag at startup.
        if let pixel = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                 space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() {
            let preview = rig.makeIcon(pixel)
            preview.simdPosition = [0, rig.mouthY, 0]
            preview.opacity = 0.9
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { preview.removeFromParentNode() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.warmUp() }
        bindModel()
        appliedOnce = true
        if model.isPrimary {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
                self?.prepareNextStyle()
            }
        }
        startPointerTracking()
        model.onBringHere = { [weak self] in self?.bringHere() }
    }

    func show() {
        // A wrapped bag should already be covered on its first frame.
        apply()
        panel.orderFrontRegardless()
        wake()
        saveOrigin()
        if ProcessInfo.processInfo.environment["BIRKIN_DEMO"] != nil { runDemo() }
    }

    /// Development aid: `BIRKIN_DEMO=1` (with `BIRKIN_FRAMELOG=1`) runs the
    /// bag through unwrapping, switching with and without its dust bag,
    /// opening and keychains, then prints a summary and quits. Changes the
    /// settings of whichever build runs it.
    private func runDemo() {
        // BIRKIN_DEMO_DELAY=<s> waits first, as someone would before clicking.
        let delay = Double(ProcessInfo.processInfo.environment["BIRKIN_DEMO_DELAY"] ?? "") ?? 0
        // BIRKIN_DEMO=spin: scroll-spins the bag for 4 s, bare then with a keychain.
        if ProcessInfo.processInfo.environment["BIRKIN_DEMO"] == "spin" {
            model.inDustBag = false
            model.charm = .none
            for (start, charm) in [(4.0, Charm.none), (10.0, Charm.bunny)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay + start - 1.5) { [weak self] in self?.model.charm = charm }
                for i in 0..<240 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay + start + Double(i) / 60) { [weak self] in
                        guard let self else { return }
                        if i == 0 { self.frameLog?.note("▶︎ spin \(charm.rawValue)"); flushPrint("[demo] spin \(charm.rawValue)") }
                        self.physics.spin(0.02)
                        self.wake()
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + 15.5) { [weak self] in
                self?.frameLog?.summary()
                NSApp.terminate(nil)
            }
            return
        }
        // BIRKIN_DEMO=settings: with the settings open, picks colours, drags
        // the tint, then tries leathers, metals and threads.
        if ProcessInfo.processInfo.environment["BIRKIN_DEMO"] == "settings" {
            model.inDustBag = false
            var at = delay + 1.5
            func step(_ name: String?, _ action: @escaping @MainActor (BagModel) -> Void) {
                DispatchQueue.main.asyncAfter(deadline: .now() + at) { [weak self] in
                    guard let self else { return }
                    if let name {
                        self.frameLog?.note("▶︎ \(name)")
                        flushPrint("[demo] \(name)")
                    }
                    action(self.model)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.5) { [weak self] in
                guard let self else { return }
                self.studio.open(near: self.frame, expanded: true)
            }
            for leather in Leather.all.prefix(8) { step("colour \(leather.id)") { $0.leather = leather }; at += 0.4 }
            for i in 0..<120 { step(i == 0 ? "tint drag" : nil) { $0.tint = Tint(hue: Double(i) / 400, intensity: 1) }; at += 1.0 / 60 }
            at += 0.5
            for texture in LeatherTexture.allCases { step("leather \(texture.rawValue)") { $0.texture = texture }; at += 0.6 }
            for metal in Hardware.allCases { step("metal \(metal.rawValue)") { $0.hardware = metal }; at += 0.5 }
            for thread in Stitching.allCases { step("thread \(thread.rawValue)") { $0.stitching = thread }; at += 0.5 }
            DispatchQueue.main.asyncAfter(deadline: .now() + at + 1) { [weak self] in
                self?.frameLog?.summary()
                NSApp.terminate(nil)
            }
            return
        }
        let steps: [(Double, String, @MainActor (BagModel) -> Void)] = [
            (0.5, "wrap", { $0.inDustBag = true }),
            (2.0, "unwrap", { $0.inDustBag = false }),
            (5.0, "switch tabby", { $0.style = .tabby }),
            (7.0, "switch flap", { $0.style = .flap }),
            (9.0, "switch birkin30 (cached)", { $0.style = .birkin30 }),
            (11.0, "wrap", { $0.inDustBag = true }),
            (13.0, "switch bonnie wrapped", { $0.style = .bonnie }),
            (15.0, "unwrap", { $0.inDustBag = false }),
            (18.0, "switch ladyDior", { $0.style = .ladyDior }),
            (20.0, "charm cherry", { $0.charm = .cherry }),
            (21.5, "charm bunny", { $0.charm = .bunny }),
            (23.0, "charm bear", { $0.charm = .bear }),
            (24.5, "charm flowers", { $0.charm = .flowers }),
            (26.0, "charm pom", { $0.charm = .pom }),
            (27.5, "charm bunny again", { $0.charm = .bunny }),
            (28.5, "switch birkin30", { $0.style = .birkin30 }),
        ]
        for (at, name, action) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + at) { [weak self] in
                guard let self else { return }
                self.frameLog?.note("▶︎ \(name)")
                flushPrint("[demo] \(name)")
                action(self.model)
            }
        }
        // Opening: as a double-click does.
        for (at, open) in [(31.0, true), (33.0, false)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + at) { [weak self] in
                guard let self else { return }
                flushPrint("[demo] \(open ? "open" : "close")")
                self.heldOpen = open
                self.physics.flapTarget = open ? 1 : 0
                self.lastAppliedAt = CACurrentMediaTime()
                self.wake()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 35.5) { [weak self] in
            self?.frameLog?.summary()
            NSApp.terminate(nil)
        }
    }

    /// Takes the bag off screen for good and stops everything it was running.
    func close() {
        closed = true
        studio.close()
        link?.invalidate()
        link = nil
        pointerTimer?.invalidate()
        pointerTimer = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        cancellables.removeAll()
        sceneView.controller = nil
        sceneView.scene = nil
        panel.orderOut(nil)
        panel.close()
    }

    // MARK: - Setup

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let container = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        container.wantsLayer = true
        container.layer?.backgroundColor = .clear
        container.addSubview(sceneView)
        container.addSubview(pillView)
        panel.contentView = container
    }

    private func configureSceneView() {
        sceneView.controller = self
        sceneView.scene = rig.scene
        sceneView.pointOfView = rig.camera
        sceneView.backgroundColor = .clear
        sceneView.wantsLayer = true
        sceneView.layer?.isOpaque = false
        sceneView.antialiasingMode = .multisampling4X
        sceneView.rendersContinuously = false
        sceneView.isPlaying = false
        sceneView.allowsCameraControl = false
        // SceneKit holds the scene's lock while it waits for the window
        // server to take each frame, which with display sync on is most of
        // every frame; any pose, colour or hit test on the main thread then
        // waited too (a colour change took 10-30 ms). The window is
        // composited, so presenting without waiting can't tear.
        (sceneView.layer as? CAMetalLayer)?.displaySyncEnabled = false
        if let frameLog { sceneView.delegate = frameLog.render }
        sceneView.registerForDraggedTypes([.fileURL])
    }

    private func bindModel() {
        // A colour change also loads that colour's tint: two updates in one
        // click. Coalesce them into a single apply on the next run loop turn,
        // reading the model's settled values, so there's no wrong-colour frame.
        Publishers.Merge5(model.$leather.dropFirst().map { _ in () }, model.$texture.dropFirst().map { _ in () },
                          model.$hardware.dropFirst().map { _ in () }, model.$stitching.dropFirst().map { _ in () },
                          model.$tint.dropFirst().map { _ in () })
            .sink { [weak self] in self?.scheduleApply() }
            .store(in: &cancellables)

        model.$scale
            .removeDuplicates()
            .sink { [weak self] scale in
                guard let self else { return }
                if self.panel.isVisible {
                    // Trackpad events can arrive faster than the display.
                    self.pendingScale = scale
                    self.wake()
                } else {
                    self.resize(to: scale)
                }
            }
            .store(in: &cancellables)

        model.$charm
            .removeDuplicates()
            .sink { [weak self] charm in
                guard let self else { return }
                let first = self.rig.charm == .none && charm != .none && !self.appliedOnce
                let start = CACurrentMediaTime()
                self.rig.setCharm(charm)
                self.frameLog?.measure("charm \(charm.rawValue)", since: start)
                if !first {
                    // Clipped on with a little swing.
                    self.physics.charm.velocity += 3
                    self.physics.jiggle(0.2)
                }
                self.lastAppliedAt = CACurrentMediaTime()
                self.wake()
            }
            .store(in: &cancellables)

        model.$style
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] style in
                // Next run loop turn, so the model has settled.
                DispatchQueue.main.async { self?.switchBag(to: style) }
            }
            .store(in: &cancellables)

        model.$alwaysOnTop
            .sink { [weak self] onTop in
                self?.panel.level = onTop
                    ? .floating
                    : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            }
            .store(in: &cancellables)

        model.$idleFloat
            .sink { [weak self] _ in self?.wake() }
            .store(in: &cancellables)

        var first = true
        model.$inDustBag
            .removeDuplicates()
            .sink { [weak self] wrapped in
                guard let self else { return }
                self.physics.dustTarget = wrapped ? 0 : 1
                if wrapped {
                    self.heldOpen = false
                    self.physics.flapTarget = 0
                }
                if first {
                    // No animation at launch.
                    self.physics.dust = Spring(x: self.physics.dustTarget)
                    first = false
                } else if !wrapped {
                    self.physics.cordA.velocity -= 0.65
                    self.physics.cordB.velocity += 0.8
                }
                DispatchQueue.main.async { self.refreshPill(flash: true) }
                self.wake()
            }
            .store(in: &cancellables)

        model.$menuBarIconHidden
            .removeDuplicates()
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.tip = "Menu bar is full · right-click the bag"
                DispatchQueue.main.async { self.refreshPill(flash: true) }
            }
            .store(in: &cancellables)

        model.$items
            .map(\.count)
            .removeDuplicates()
            .sink { [weak self] count in
                guard let self else { return }
                // Fills out as more goes in: noticeably by ~10 things, full by ~40.
                self.physics.fullnessTarget = 1 - exp(-Double(count) / 14)
                DispatchQueue.main.async { self.refreshPill(flash: true) }
            }
            .store(in: &cancellables)
    }

    // MARK: - Layout

    private func resize(to scale: Double) {
        let s = scale * rig.style.screenScale
        let newSize = CGSize(width: Self.baseSize.width * s, height: Self.baseSize.height * s)
        let oldFrame = frame
        var origin: CGPoint
        if oldFrame.width > 1, panel.isVisible {
            // Keep the bag's centre where it was.
            origin = CGPoint(x: oldFrame.midX - newSize.width / 2, y: oldFrame.midY - newSize.height / 2)
        } else if let saved = UserDefaults.standard.string(forKey: model.centreKey) {
            let c = NSPointFromString(saved)
            origin = CGPoint(x: c.x - newSize.width / 2, y: c.y - newSize.height / 2)
        } else if let saved = UserDefaults.standard.string(forKey: model.originKey) {
            // Older versions saved the corner of a smaller window.
            let o = NSPointFromString(saved)
            let c = CGPoint(x: o.x + 200 * s, y: o.y + 190 * s)
            origin = CGPoint(x: c.x - newSize.width / 2, y: c.y - newSize.height / 2)
        } else if let beside = placeBeside {
            // Just to the right of the bag it was copied from, on the same screen.
            let vf = (NSScreen.screens.first { $0.frame.intersects(beside) } ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            var x = beside.midX + beside.width * 0.45 - newSize.width / 2
            if x + newSize.width * 0.7 > vf.maxX { x = beside.midX - beside.width * 0.45 - newSize.width / 2 }
            origin = CGPoint(x: x, y: beside.midY - newSize.height / 2)
            placeBeside = nil
        } else {
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            origin = CGPoint(x: vf.midX - newSize.width / 2, y: vf.midY - newSize.height / 2)
        }
        let size = Self.viewport
        let inset = CGPoint(x: (size.width - newSize.width) / 2, y: (size.height - newSize.height) / 2)
        physics.scale = s
        physics.origin = origin
        bagRect = NSRect(origin: inset, size: newSize)
        rig.setViewportScale(newSize.height / size.height)
        if !panel.isVisible { panel.setFrameOrigin(panelOrigin) }
        updateBounds()
        layoutPill()
        wake()
    }

    private func layoutPill() {
        let size = sceneView.bounds.size
        // The pill floats just above the top of the handles.
        let top = sceneView.projectPoint(SCNVector3(0, CGFloat(BagRig.pivotBase.y) + 0.16, 0))
        pillView.frame = NSRect(x: 0, y: top.y - 12, width: size.width, height: 28)
    }

    /// The window may travel past the screen edge by its transparent margins,
    /// so it's the bag itself that bounces off the edges.
    private func updateBounds() {
        let frame = self.frame
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }
            ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let w = frame.width, h = frame.height
        physics.bounds = CGRect(
            x: vf.minX - w * 0.27,
            y: vf.minY - h * 0.1,
            width: max(1, vf.width - w + w * 0.54),
            height: max(1, vf.height - h + h * 0.1 + h * 0.12)
        )
    }

    private func bringHere() {
        let mouse = NSEvent.mouseLocation
        let size = bagRect.size
        physics.origin = CGPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height * 0.6)
        physics.velocity = .zero
        panel.setFrameOrigin(panelOrigin)
        updateBounds()
        physics.tap()
        panel.orderFrontRegardless()
        wake()
    }

    // MARK: - Pointer tracking & click-through

    /// The window is mostly transparent; it only takes clicks where the bag is.
    private func startPointerTracking() {
        let handler: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePointer() }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in
            handler(e); return e
        }) {
            monitors.append(m)
        }
        // Drags coming from Finder don't always reach the monitors, so poll lightly too.
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updatePointer()
                self?.settleViewIfIdle()
            }
        }
        // Let macOS batch these wake-ups with others.
        pointerTimer?.tolerance = 0.03
    }

    private func updatePointer() {
        if physics.dragging {
            setIgnoresMouse(false)
            return
        }
        let mouse = NSEvent.mouseLocation
        guard frame.contains(mouse) else {
            setIgnoresMouse(true)
            setPointerOver(false)
            return
        }
        let point = sceneView.convert(panel.convertPoint(fromScreen: mouse), from: nil)
        let over = dropHovering ? pointerOverBag : isOverBag(point)
        // While something is being dragged from elsewhere (button held), the
        // whole area around the bag becomes a drop zone, not just the bag itself.
        let draggingIn = NSEvent.pressedMouseButtons & 1 != 0
        setIgnoresMouse(!(over || draggingIn))
        setPointerOver(over)
    }

    private func isOverBag(_ point: CGPoint) -> Bool {
        let hits = sceneView.hitTest(point, options: [
            .categoryBitMask: BagRig.hitMask,
            .searchMode: SCNHitTestSearchMode.any.rawValue,
            .ignoreHiddenNodes: true,
        ])
        return !hits.isEmpty
    }

    private func setIgnoresMouse(_ ignore: Bool) {
        guard ignore != ignoringMouse else { return }
        ignoringMouse = ignore
        panel.ignoresMouseEvents = ignore
    }

    private func setPointerOver(_ over: Bool) {
        guard over != pointerOverBag else { return }
        pointerOverBag = over
        physics.hovering = over || dropHovering
        if over { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
        refreshPill()
        wake()
    }

    private func refreshPill(flash: Bool = false) {
        if flash { pillHoldUntil = CACurrentMediaTime() + 1.6 }
        let holding = CACurrentMediaTime() < pillHoldUntil
        if model.inDustBag {
            if pill.text != "Open me" { pill.text = "Open me" }
        } else if let tip, holding {
            if pill.text != tip { pill.text = tip }
        } else {
            if !holding { tip = nil }
            let text = dropHovering ? "Toss it in" : model.isAdding ? "Adding…" : model.countLabel
            if pill.text != text { pill.text = text }
        }
        // Keep the space above the handles clear while the icons pass.
        let waiting = receiving > 0 && CACurrentMediaTime() - receivedAt < 0.18
        let show = falling.isEmpty && !waiting
            && (model.inDustBag || pointerOverBag || dropHovering || model.isAdding || physics.dragging || holding)
        if pill.visible != show { pill.visible = show }
        if flash { wake() }
    }

    // MARK: - Mouse

    // Use the existing timer so waiting for the view to settle doesn't
    // keep SceneKit rendering while the bag is still.
    private func settleViewIfIdle() {
        guard physics.hasCustomView, rig.style.family == .birkin,
              !physics.dragging, !dropping, !dropHovering,
              CACurrentMediaTime() - lastActivityAt >= 6 else { return }
        physics.resetView()
        wake()
    }

    /// ←/→ turn the bag, ↑/↓ tilt it, 0 restores the usual view.
    func key(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 29, 82: physics.resetView()
        case 123: physics.spin(-1.4)
        case 124: physics.spin(1.4)
        case 126: physics.tilt(-0.12)
        case 125: physics.tilt(0.12)
        default: return false
        }
        wake()
        return true
    }

    func mouseDown(_ event: NSEvent) {
        panel.makeKey()
        panel.makeFirstResponder(sceneView)
        if event.clickCount == 2 {
            // Double-click opens settings. Undo the first click's open/close.
            if !model.inDustBag, CACurrentMediaTime() - lastTapTime < NSEvent.doubleClickInterval {
                heldOpen.toggle()
                physics.flapTarget = heldOpen || dropping ? 1 : 0
            }
            studio.open(near: frame, expanded: true)
            return
        }
        let mouse = NSEvent.mouseLocation
        grabOffset = CGPoint(x: mouse.x - physics.origin.x, y: mouse.y - physics.origin.y)
        // Held off-centre, the bag hangs tilted from where you grabbed it.
        let offCentre = Double(grabOffset.x - bagRect.width / 2)
        physics.grabTilt = max(-0.5, min(0.5, -atan(offCentre / (150 * physics.scale)) * 0.8))
        mouseDownAt = mouse
        mouseDownTime = CACurrentMediaTime()
        draggedFar = false
        physics.dragTarget = physics.origin
        dragSamples.removeAll()
        physics.dragVelocity = .zero
        physics.dragging = true
        NSCursor.closedHand.set()
        studio.close()
        wake()
    }

    private var rigs: [BagStyle: BagRig] = [:]
    private var building: Set<BagStyle> = []

    /// Prepare one alternative at a time. This also runs when idle floating
    /// is off and the display link has stopped.
    private func prepareNextStyle() {
        guard !closed, let style = BagStyle.allCases.first(where: {
            $0 != rig.style && rigs[$0] == nil && !building.contains($0)
        }) else { return }
        buildStyle(style, prefetch: true)
    }

    private func buildStyle(_ style: BagStyle, prefetch: Bool) {
        guard building.insert(style).inserted else { return }
        let texture = model.texture, leather = model.leather
        let hardware = model.hardware, stitching = model.stitching
        Task(priority: prefetch ? .utility : .userInitiated) { [weak self] in
            let built = await BagBuilder.shared.build(style: style, texture: texture, leather: leather,
                                                      hardware: hardware, stitching: stitching)
            guard let self, !self.closed else { return }
            self.building.remove(style)
            self.rigs[style] = built
            // Another click may have superseded this build.
            if self.model.style == style {
                self.switchBag(to: style)
            } else {
                self.sceneView.prepare([built.scene], completionHandler: nil)
            }
            if prefetch {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.prepareNextStyle()
                }
            }
        }
    }

    private func switchBag(to style: BagStyle) {
        guard !closed, model.style == style, style != rig.style else { return }
        guard let next = rigs.removeValue(forKey: style) else {
            buildStyle(style, prefetch: false)
            return
        }
        for f in falling { f.node.removeFromParentNode() }
        falling.removeAll()
        closeFlapAt = nil
        physics.flapTarget = heldOpen || dropHovering || receiving > 0 ? 1 : 0
        // Bags already built stay ready, so switching back is instant.
        rigs[rig.style] = rig
        let applyStart = CACurrentMediaTime()
        next.apply(leather: model.leather, tint: model.tint, texture: model.texture,
                   hardware: model.hardware, stitching: model.stitching)
        next.setCharm(model.charm)
        frameLog?.measure("switch apply", since: applyStart)
        rig = next
        apply()
        sceneView.scene = next.scene
        sceneView.pointOfView = next.camera
        resize(to: model.scale)
        physics.jiggle(0.6)
        physics.hop.v += 1.2
        lastAppliedAt = CACurrentMediaTime()
        wake()
    }

    private var applyPending = false
    private var appliedOnce = false
    private var lastAppliedKey = ""
    private var lastAppliedAt: CFTimeInterval = 0

    private func scheduleApply() {
        guard !applyPending else { return }
        applyPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applyPending = false
            self.applyFinish(animated: true)
            self.wake()
        }
    }

    private func applyFinish(animated: Bool) {
        // Tint sliders follow the finger without a hop.
        let key = "\(model.leather.id)|\(model.texture)|\(model.hardware)|\(model.stitching)"
        let picked = animated && key != lastAppliedKey
        lastAppliedKey = key
        lastAppliedAt = CACurrentMediaTime()
        rig.apply(leather: model.leather, tint: model.tint, texture: model.texture,
                  hardware: model.hardware, stitching: model.stitching, animated: picked)
        frameLog?.measure("look", since: lastAppliedAt)
        if picked { physics.jiggle(0.25) }
    }

    private var dragSamples: [(TimeInterval, CGPoint)] = []

    /// Pointer velocity over the last ~60 ms of mouse events; zero once the
    /// pointer has been still for a moment.
    private func updateDragVelocity(now: TimeInterval) {
        guard let first = dragSamples.first, let last = dragSamples.last,
              now - last.0 < 0.035, last.0 - first.0 > 0.004 else {
            physics.dragVelocity = .zero
            return
        }
        let dt = last.0 - first.0
        physics.dragVelocity = CGVector(dx: (last.1.x - first.1.x) / dt, dy: (last.1.y - first.1.y) / dt)
    }

    func mouseDragged(_ event: NSEvent) {
        guard physics.dragging else { return }
        let mouse = NSEvent.mouseLocation
        physics.dragTarget = CGPoint(x: mouse.x - grabOffset.x, y: mouse.y - grabOffset.y)
        dragSamples.append((event.timestamp, physics.dragTarget))
        dragSamples.removeAll { event.timestamp - $0.0 > 0.06 }
        updateDragVelocity(now: event.timestamp)
        if hypot(mouse.x - mouseDownAt.x, mouse.y - mouseDownAt.y) > 3 { draggedFar = true }
        wake()
    }

    func mouseUp(_ event: NSEvent) {
        guard physics.dragging else { return }
        if !draggedFar && CACurrentMediaTime() - mouseDownTime < 0.35 {
            physics.dragging = false
            if model.inDustBag {
                model.inDustBag = false
            } else {
                // Click opens the bag with the full sequence; click again closes it.
                heldOpen.toggle()
                physics.flapTarget = heldOpen || dropping ? 1 : 0
                physics.jiggle(0.4)
                lastTapTime = CACurrentMediaTime()
            }
        } else {
            physics.release()
        }
        if pointerOverBag { NSCursor.openHand.set() }
        refreshPill()
        wake()
    }

    /// Pinch on a trackpad to resize the bag.
    func magnify(_ event: NSEvent) {
        model.scale = BagScale.clamp(model.scale * (1 + Double(event.magnification)))
    }

    func scroll(_ event: NSEvent) {
        // ⌥-scroll resizes; plain scroll spins.
        if event.modifierFlags.contains(.option) {
            let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.004 : event.scrollingDeltaY * 0.05
            model.scale = BagScale.clamp(model.scale * (1 + Double(dy)))
            return
        }
        // Scrolling turns the bag (either direction, so a mouse wheel works too);
        // ⇧-scroll tilts it.
        let precise = event.hasPreciseScrollingDeltas
        let dx = precise ? event.scrollingDeltaX * 0.012 : event.scrollingDeltaX * 0.15
        let dy = precise ? event.scrollingDeltaY * 0.012 : event.scrollingDeltaY * 0.15
        if event.modifierFlags.contains(.shift) {
            physics.tilt(Double(abs(dy) > abs(dx) ? dy : dx) * 0.5)
        } else {
            physics.spin(Double(abs(dx) >= abs(dy) ? dx : -dy))
        }
        wake()
    }

    func toggleStudio() {
        studio.toggle(near: frame)
    }

    // MARK: - Drag & drop

    private var dragSequence: Int?
    private var draggedURLs: [URL] = []

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        // Finder sends many updates per second for the same pasteboard.
        if dragSequence != info.draggingSequenceNumber {
            dragSequence = info.draggingSequenceNumber
            draggedURLs = info.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
            ) as? [URL] ?? []
        }
        return draggedURLs
    }

    private func operation(for info: NSDraggingInfo) -> NSDragOperation {
        let mask = info.draggingSourceOperationMask
        if mask.contains(.move) { return .move }
        if mask.contains(.copy) { return .copy }
        return mask.contains(.generic) ? .move : []
    }

    func dropUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        let point = sceneView.convert(info.draggingLocation, from: nil)
        let op = operation(for: info)
        guard !model.inDustBag, !op.isEmpty, bagRect.contains(point), !fileURLs(info).isEmpty else {
            setDropHovering(false)
            return []
        }
        setDropHovering(true)
        return op
    }

    func dropExited() {
        dragSequence = nil
        draggedURLs.removeAll()
        setDropHovering(false)
    }

    private var receiving = 0
    private var receivedAt: CFTimeInterval = 0
    private var dropping: Bool { receiving > 0 || !falling.isEmpty || closeFlapAt != nil }

    private func setDropHovering(_ on: Bool) {
        guard on != dropHovering else { return }
        dropHovering = on
        physics.hovering = on || pointerOverBag
        if !dropping { physics.flapTarget = on || heldOpen ? 1 : 0 }
        if on { physics.lock.velocity += 1.2 }
        refreshPill()
        wake()
    }

    func performDrop(_ info: NSDraggingInfo) -> Bool {
        let urls = fileURLs(info)
        let op = operation(for: info)
        defer { dropExited() }
        guard !model.inDustBag, !urls.isEmpty, !op.isEmpty else { return false }
        receive(urls, copy: op == .copy, from: sceneView.convert(info.draggingLocation, from: nil))
        return true
    }

    private func receive(_ urls: [URL], copy: Bool, from point: CGPoint) {
        if receiving == 0 { receivedAt = CACurrentMediaTime() }
        receiving += 1
        closeFlapAt = nil
        physics.flapTarget = 1
        wake()
        model.add(urls, copy: copy) { [weak self] items in
            guard let self else { return }
            // Only successful transfers fly in. Bound the visual work for a
            // large selection, independently of how many files were stored.
            let paths = items.prefix(12).map { self.model.store.url(for: $0).path }
            Task { await self.launch(paths, from: point) }
        }
    }

    // MARK: - Falling files

    private func launch(_ paths: [String], from point: CGPoint) async {
        defer {
            receiving -= 1
            if !dropping { physics.flapTarget = dropHovering || heldOpen ? 1 : 0 }
            refreshPill()
            wake()
        }
        guard !paths.isEmpty, !closed, !model.inDustBag else { return }
        let destination = rig
        // Start on the cursor ray just in front of the bag, including when
        // the user has spun the bag around or resized the floating window.
        let z = sceneView.projectPoint(SCNVector3(0, 0, 0.62)).z
        let start = SIMD3<Float>(sceneView.unprojectPoint(SCNVector3(point.x, point.y, z)))
        let duration = 0.39 + 0.18 * (1 - min(1, max(0, physics.flap.x)))
        var next = physics.time
        for (i, path) in paths.enumerated() {
            // Let the first icon fly while the others are being decoded.
            let image = await Task.detached(priority: .userInitiated) {
                BagRig.fileIcon(at: path)
            }.value
            guard !closed, !model.inDustBag, destination === rig else { return }
            guard let image else { continue }
            let node = rig.makeIcon(image)
            node.opacity = 0
            let spread: Float = i == 0 ? 0 : (i.isMultiple(of: 2) ? -0.085 : 0.085)
            next = max(next, physics.time)
            falling.append(Falling(node: node, start: start, spread: spread, duration: duration,
                                   delay: next - physics.time))
            next += 0.072
            wake()
        }
    }

    private func stepFalling(_ dt: Double) {
        guard !falling.isEmpty || closeFlapAt != nil else { return }
        let top = rig.bag.simdConvertPosition([0, rig.dropStartY, 0], to: nil)
        let bottom = rig.bag.simdConvertPosition([0, rig.mouthY, 0], to: nil)
        var landed = false
        for i in falling.indices {
            falling[i].elapsed += dt
            let f = falling[i]
            let t = Float((f.elapsed - f.delay) / f.duration)
            guard t >= 0 else { continue }
            if f.elapsed >= f.delay + f.duration {
                f.node.removeFromParentNode()
                landed = true
                continue
            }
            // A single toss. Rise from the pointer, clear the front handle
            // and accelerate into the opening. Keep the icon facing the camera.
            let across = smoothstep(0, 0.82, t)
            let rise = min(1, t / 0.4)
            let fall = max(0, (t - 0.4) / 0.6)
            let apex = max(top.y, f.start.y + 0.035)
            var p = f.start + (top - f.start) * across
            p.x += f.spread * sin(.pi * t)
            p.y = apex + (f.start.y - apex) * (1 - rise) * (1 - rise)
            p += (bottom - SIMD3(top.x, apex, top.z)) * (fall * fall)
            f.node.simdWorldPosition = p
            let tilt = min(0.28, max(-0.28, f.start.x * 0.55 + f.spread * 2))
            f.node.simdWorldOrientation = rig.camera.simdOrientation
                * simd_quatf(angle: tilt * sin(.pi * t), axis: [0, 0, 1])
            let scale = 0.86 + 0.24 * sin(.pi * t) - 0.38 * fall * fall
            f.node.simdScale = SIMD3(repeating: scale)
            f.node.opacity = CGFloat(smoothstep(0, 0.1, t) * (1 - smoothstep(0.76, 0.97, t)))
        }
        if landed {
            falling.removeAll { $0.elapsed >= $0.delay + $0.duration }
            let last = falling.isEmpty && receiving == 0
            physics.catchFile(last: last)
            if last { closeFlapAt = physics.time + 0.1 }
        }
        if let at = closeFlapAt, physics.time >= at {
            closeFlapAt = nil
            physics.flapTarget = dropHovering || heldOpen ? 1 : 0
            refreshPill(flash: true)
        }
    }

    // MARK: - Frame loop

    /// Starts the frame loop if it was paused. It pauses itself once everything is still.
    private func wake() {
        guard !closed else { return }
        lastActivityAt = CACurrentMediaTime()
        if link == nil {
            link = FrameClock(view: sceneView) { [weak self] clock in self?.tick(clock) }
        }
        if link?.isPaused == true {
            lastTimestamp = 0
            link?.isPaused = false
        }
    }

    private func tick(_ link: FrameClock) {
        let tickStart = CACurrentMediaTime()
        defer { frameLog?.endTick(start: tickStart, busy: link.isPaused == false && lastBusy) }
        let now = link.timestamp
        let dt = lastTimestamp == 0 ? 1.0 / 60 : min(1.0 / 20, max(1.0 / 240, now - lastTimestamp))
        lastTimestamp = now

        if let scale = pendingScale {
            pendingScale = nil
            resize(to: scale)
            lastAppliedAt = tickStart
        }
        let before = physics.origin
        if physics.dragging { updateDragVelocity(now: ProcessInfo.processInfo.systemUptime) }
        physics.receiving = dropHovering || dropping
        physics.step(dt)
        if physics.origin != before {
            panel.setFrameOrigin(panelOrigin)
            if !physics.dragging { updateBounds() }
        }
        stepFalling(dt)
        apply()
        if !physics.dragging { refreshPill() }

        // Full frame rate for a moment after any change, so dragging the tint
        // sliders paints smoothly instead of in 24 fps steps.
        let busy = !physics.isSettled || !falling.isEmpty || closeFlapAt != nil
            || CACurrentMediaTime() - lastAppliedAt < 0.5
            || CACurrentMediaTime() < pillHoldUntil

        // Float only while someone is likely looking: recently touched, on
        // screen and not in Low Power Mode. Then ease to rest and stop drawing.
        let wantsFloat = model.idleFloat
            && CACurrentMediaTime() - lastActivityAt < Self.floatSpan
            && panel.occlusionState.contains(.visible)
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        floatAmount = wantsFloat ? min(1, floatAmount + dt / 1.2) : max(0, floatAmount - dt / 2)

        lastBusy = busy
        // SceneKit redraws at the display's full rate (120 Hz on ProMotion)
        // after any change, whatever rate we pose at, and only caps itself
        // at whole fractions of the display strictly below what's asked
        // (25 gives 24; anything from 60 up is uncapped). So when moving,
        // pose at the display's rate too: posing at 60 on a 120 Hz screen
        // showed some poses for one frame and others for three, which
        // judders on a spin. Floating, it was drawing each slow pose five times over.
        if busy {
            let display = Float(panel.screen?.maximumFramesPerSecond ?? 60)
            link.setRate(minimum: 60, preferred: max(60, display))
            if sceneView.preferredFramesPerSecond != Int(display) { sceneView.preferredFramesPerSecond = Int(display) }
        } else if floatAmount > 0 {
            // Gentle floating only needs a low frame rate; draw once per pose.
            link.setRate(minimum: 20, preferred: 24)
            if sceneView.preferredFramesPerSecond != 25 { sceneView.preferredFramesPerSecond = 25 }
            saveOrigin()
        } else {
            link.isPaused = true
            saveOrigin()
        }
    }

    private func apply() {
        let t = physics.time
        let float = floatAmount * floatAmount * (3 - 2 * floatAmount) // smoothstep
        let bob = Float(sin(t * 1.15) * 0.018 * float)
        let sway = sin(t * 0.8 + 1) * 0.014 * float
        let drift = sin(t * 0.37) * 0.06 * float

        let dust = Float(physics.dust.x)
        let lift = DustBag.lift(at: dust)
        rig.pivot.simdPosition = BagRig.pivotBase + SIMD3(0, bob + lift + Float(physics.hop.x) * 0.12, 0)
        let roll = Float(physics.swing.angle + sway)
        rig.pivot.simdOrientation = simd_quatf(angle: roll, axis: [0, 0, 1])
            * simd_quatf(angle: Float(physics.pitch.x), axis: [1, 0, 0])
            * simd_quatf(angle: Float(physics.yaw.x + drift), axis: [0, 1, 0])

        let squash = Float(physics.squash.x) * 0.06
        let grow = 1 + Float(physics.hover.x) * 0.03
        rig.bag.simdScale = SIMD3(grow * (1 + squash * 0.5), grow * (1 - squash), grow * (1 + squash * 0.5)) * rig.baseScale

        let dustStart = CACurrentMediaTime()
        rig.setDust(dust, drape: Float(physics.drape.x), billow: Float(physics.billow.x),
                    cordAngles: [Float(physics.cordA.angle), Float(physics.cordB.angle)], roll: roll)
        frameLog?.measure("dust", since: dustStart)
        rig.poseCharm(angle: Float(physics.charm.angle), roll: roll, dust: Float(physics.dust.x))
        rig.pose(open: Float(min(1, max(0, physics.flap.x))),
                 lockAngle: Float(physics.lock.angle),
                 clocheAngle: Float(physics.cloche.angle),
                 roll: roll,
                 frontHandleTilt: Float(physics.frontHandle.x),
                 backHandleTilt: Float(physics.backHandle.x),
                 full: Float(max(0, physics.fullness.x)),
                 flapFlex: Float(physics.flex.x),
                 lockLift: Float(physics.lockLift.x),
                 clocheLift: Float(physics.clocheLift.x))
    }

    /// The settings layout and preview nodes use the main thread. Wait for
    /// a quiet interval, including when the bag is spinning or settling.
    private func warmUp() {
        guard !closed else { return }
        if dropping || dropHovering || !physics.isSettled || CACurrentMediaTime() - lastActivityAt < 1.5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.warmUp() }
            return
        }
        studio.prewarm()
        // Compile shaders for this bag (dust bag included, even if it's
        // off) and every keychain on SceneKit's loader thread, so nothing
        // stalls a frame the first time it's shown.
        sceneView.prepare([rig.scene] + rig.charmPreviews(), completionHandler: nil)
    }

    private func saveOrigin() {
        let size = bagRect.size
        let value = NSStringFromPoint(CGPoint(x: physics.origin.x + size.width / 2, y: physics.origin.y + size.height / 2))
        if UserDefaults.standard.string(forKey: model.centreKey) != value {
            UserDefaults.standard.set(value, forKey: model.centreKey)
        }
    }
}
