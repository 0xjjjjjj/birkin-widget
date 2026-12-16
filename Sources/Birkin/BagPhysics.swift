import CoreGraphics
import Foundation

/// A damped spring.
struct Spring {
    var x: Double = 0
    var v: Double = 0

    mutating func step(to target: Double, k: Double, c: Double, dt: Double) {
        v += (-k * (x - target) - c * v) * dt
        x += v * dt
    }

    func isResting(at target: Double, tolerance: Double = 1e-3) -> Bool {
        abs(x - target) < tolerance && abs(v) < tolerance * 4
    }
}

/// A pendulum hanging from a pivot that can accelerate.
/// `angle` is measured from straight down, counter-clockwise on screen.
struct Pendulum {
    var angle: Double = 0
    var velocity: Double = 0
    var acceleration: Double = 0

    /// - rest: angle it hangs at when still (non-zero when held off-centre).
    /// - drag: quadratic air drag, so big swings lose energy faster than small ones.
    mutating func step(length: Double, gravity: Double, pivotAccel a: CGVector, damping: Double,
                       rest: Double = 0, drag: Double = 0, dt: Double) {
        acceleration = -((gravity + a.dy) / length) * sin(angle - rest)
            - (a.dx / length) * cos(angle)
            - damping * velocity
            - drag * velocity * abs(velocity)
        velocity += acceleration * dt
        angle += velocity * dt
    }

    var isResting: Bool { abs(angle) < 1e-3 && abs(velocity) < 4e-3 }
}

/// All the motion of the bag: the window being dragged and thrown around
/// the screen, the bag swinging from its handles, the padlock and clochette
/// dangling, the flap opening and the little squashes.
/// Units are screen points and seconds.
struct BagPhysics {
    static let gravity = 3800.0

    // Window motion.
    var origin: CGPoint = .zero
    var velocity = CGVector.zero
    var dragging = false
    var dragTarget: CGPoint = .zero
    var bounds = CGRect.infinite
    var scale = 1.0

    private var lastVelocity = CGVector.zero
    /// While dragging: the pointer's velocity measured from mouse event
    /// timestamps, not from frame-to-frame jumps (which alias and jitter).
    var dragVelocity = CGVector.zero
    private var swingAccel = 0.0
    private(set) var accel = CGVector.zero
    private var filteredVelocity = CGVector.zero

    // Bag motion.
    var swing = Pendulum()
    var yaw = Spring(x: BagPhysics.restYaw)
    private var yawHome = BagPhysics.restYaw
    var pitch = Spring(x: 0)
    private var pitchHome = 0.0
    private var lastTurn: Double?
    var lock = Pendulum()
    var cloche = Pendulum()
    /// The keychain charm, on its own short chain.
    var charm = Pendulum()
    var squash = Spring()
    var flap = Spring()
    var hover = Spring()
    var hop = Spring()

    var flapTarget = 0.0
    var receiving = false
    /// Dust bag: 0 wrapped, 1 off.
    var dust = Spring(x: 1)
    var dustTarget = 1.0
    /// The dust bag's loose cotton: sideways lag behind the bag, and bounce.
    var drape = Spring()
    var billow = Spring()
    /// Its two drawstring ends, each dangling on its own.
    var cordA = Pendulum()
    var cordB = Pendulum()
    /// How far the padlock and clochette swing out from the front of the bag.
    var lockLift = Spring()
    var clocheLift = Spring()
    /// Angle the bag hangs at while held off-centre (set from the grab point).
    var grabTilt = 0.0
    /// Small give in the closed flap when the bag is jerked.
    var flex = Spring()
    /// How stuffed the bag is, 0…1 (grows with what's inside).
    var fullness = Spring()
    var fullnessTarget = 0.0
    /// Handles hinge at their bases (radians, + leans towards the viewer).
    var frontHandle = Spring()
    var backHandle = Spring()

    /// Where the handles settle: upright when closed; when open the front one
    /// flops forward over the front panel and the back one leans back.
    static let frontLean: Float = 0.45
    static let backLean: Float = -0.14
    private var handleTravel: Float { smoothstep(0.3, 0.85, Float(flap.x)) }
    var frontHandleTarget: Double { Double(Self.frontLean * handleTravel) }
    var backHandleTarget: Double { Double(Self.backLean * handleTravel) }
    var hovering = false
    var time = 0.0

    /// Three-quarter view, so the A-frame side shows.
    static let restYaw = 0.2

    var isMoving: Bool { abs(velocity.dx) > 4 || abs(velocity.dy) > 4 }

    var isSettled: Bool {
        !dragging && !isMoving
            && swing.isResting && lock.isResting && cloche.isResting && charm.isResting
            && abs(remainder(yaw.x - yawHome, 2 * .pi)) < 1e-3 && abs(yaw.v) < 4e-3
            && pitch.isResting(at: pitchHome)
            && squash.isResting(at: 0) && hop.isResting(at: 0)
            && flap.isResting(at: flapTarget) && hover.isResting(at: hovering ? 1 : 0)
            && dust.isResting(at: dustTarget)
            && fullness.isResting(at: fullnessTarget) && flex.isResting(at: 0)
            && lockLift.isResting(at: 0) && clocheLift.isResting(at: 0)
            && drape.isResting(at: 0) && billow.isResting(at: 0) && cordA.isResting && cordB.isResting
            && frontHandle.isResting(at: frontHandleTarget) && backHandle.isResting(at: backHandleTarget)
    }

    /// Lets go of a drag, keeping the throw.
    mutating func release() {
        dragging = false
        let maxSpeed = 4200.0
        let speed = hypot(filteredVelocity.dx, filteredVelocity.dy)
        let k = speed > maxSpeed ? maxSpeed / speed : 1
        velocity = CGVector(dx: filteredVelocity.dx * k, dy: filteredVelocity.dy * k)
        // A sideways throw sets it spinning on its handles.
        if abs(velocity.dx) > 400 {
            spin(velocity.dx * 0.0006)
        }
    }

    mutating func step(_ dt: Double) {
        time += dt
        let previous = origin

        if dragging {
            origin = dragTarget
        } else if isMoving {
            origin.x += velocity.dx * dt
            origin.y += velocity.dy * dt
            let friction = exp(-2.4 * dt)
            velocity.dx *= friction
            velocity.dy *= friction
            bounce()
        } else {
            velocity = .zero
        }

        // Velocity and acceleration of the window, smoothed so mouse jitter
        // doesn't shake the bag.
        let raw = dragging ? dragVelocity : CGVector(dx: (origin.x - previous.x) / dt, dy: (origin.y - previous.y) / dt)
        let alpha = 1 - exp(-dt / 0.04)
        filteredVelocity.dx += (raw.dx - filteredVelocity.dx) * alpha
        filteredVelocity.dy += (raw.dy - filteredVelocity.dy) * alpha
        let current = dragging ? filteredVelocity : velocity
        var a = CGVector(dx: (current.dx - lastVelocity.dx) / dt, dy: (current.dy - lastVelocity.dy) / dt)
        lastVelocity = current
        let limit = 26000.0 * scale
        let mag = hypot(a.dx, a.dy)
        if mag > limit { a.dx *= limit / mag; a.dy *= limit / mag }
        let beta = 1 - exp(-dt / 0.06)
        accel.dx += (a.dx - accel.dx) * beta
        accel.dy += (a.dy - accel.dy) * beta

        // Integrate the swinging parts in small substeps for stability.
        let substeps = max(1, Int((dt / (1.0 / 240)).rounded(.up)))
        let h = dt / Double(substeps)
        let length = 115 * scale
        for _ in 0..<substeps {
            swing.step(length: length, gravity: Self.gravity, pivotAccel: accel, damping: 1.6,
                       rest: dragging ? grabTilt : 0, drag: 0.9, dt: h)
            // Leather flap flexes a little when the bag is jerked up or down.
            flex.step(to: max(-0.1, min(0.1, -accel.dy * 0.000012)), k: 140, c: 8, dt: h)
            // Soft stop so a wild throw can't flip the bag over.
            if abs(swing.angle) > 0.85 {
                let over = swing.angle - copysign(0.85, swing.angle)
                swing.velocity -= (over * 90 + swing.velocity * 6) * h
            }
            swingAccel += (swing.acceleration - swingAccel) * (1 - exp(-h / 0.05))

            // The padlock and clochette hang from points on the swinging bag.
            func pivotAccel(radius: Double) -> CGVector {
                let r = radius * scale
                return CGVector(
                    dx: accel.dx + r * swingAccel * cos(swing.angle),
                    dy: accel.dy + r * swingAccel * sin(swing.angle)
                )
            }
            // Padlock and clochette hang on ~8 cm leather straps: a slower,
            // well-damped swing, and they can't swing up past horizontal.
            // Different weights and strap lengths, so they move independently:
            // the padlock is heavier and quicker, the clochette and key lazier.
            lock.step(length: 52 * scale, gravity: Self.gravity, pivotAccel: pivotAccel(radius: 60),
                      damping: 3.8, drag: 0.6, dt: h)
            cloche.step(length: 82 * scale, gravity: Self.gravity, pivotAccel: pivotAccel(radius: 64),
                        damping: 2.6, drag: 0.4, dt: h)
            // The charm is light on a short chain: quick and lively.
            charm.step(length: 64 * scale, gravity: Self.gravity, pivotAccel: pivotAccel(radius: 62),
                       damping: 2.2, drag: 0.5, dt: h)
            if abs(charm.angle) > 0.9 {
                let over = charm.angle - copysign(0.9, charm.angle)
                charm.velocity -= (over * 180 + charm.velocity * 8) * h
            }
            // They also swing out from the bag when it lurches, never into it.
            lockLift.v += (-accel.dy * 0.00005 + abs(swing.velocity) * 0.25) * h
            clocheLift.v += (-accel.dy * 0.00008 + abs(swing.velocity) * 0.35) * h
            lockLift.step(to: 0, k: 95, c: 7, dt: h)
            clocheLift.step(to: 0, k: 55, c: 4.5, dt: h)
            if lockLift.x < 0 { lockLift.x = 0; lockLift.v = max(0, lockLift.v) * -0.3 }
            if clocheLift.x < 0 { clocheLift.x = 0; clocheLift.v = max(0, clocheLift.v) * -0.3 }
            lockLift.x = min(lockLift.x, 0.7)
            clocheLift.x = min(clocheLift.x, 0.8)
            // Soft limits: the straps tighten smoothly instead of snapping.
            for i in 0..<2 {
                var p = i == 0 ? lock : cloche
                if abs(p.angle) > 0.75 {
                    let over = p.angle - copysign(0.75, p.angle)
                    p.velocity -= (over * 220 + p.velocity * 9) * h
                }
                if i == 0 { lock = p } else { cloche = p }
            }

            // Turn into the direction of travel a little while dragged.
            let lean = dragging ? max(-0.35, min(0.35, -filteredVelocity.dx * 0.00012)) : 0
            // The bag twists a little on its handles as it swings.
            yaw.v += 0.06 * swingAccel * h
            // Only a gesture or throw starts a free spin. The return spring
            // can move just as fast without changing its own destination.
            if let lastTurn, time - lastTurn < 0.35 || abs(yaw.v) > 0.8 {
                yaw.v -= yaw.v * 2.2 * h
                yawHome = yaw.x
            } else {
                lastTurn = nil
                let offset = remainder(yaw.x - (yawHome + lean), 2 * .pi)
                if yawHome == Self.restYaw && !dragging {
                    yaw.v += (-36 * offset - 12 * yaw.v) * h
                } else {
                    yaw.v += (-16 * offset - 3.2 * yaw.v) * h
                }
            }
            yaw.x += yaw.v * h
            pitch.step(to: pitchHome, k: 60, c: 11, dt: h)

            squash.step(to: 0, k: 340, c: 10, dt: h)
            hop.step(to: 0, k: 220, c: 9, dt: h)
            // Open promptly for an incoming file. A normal click keeps
            // the slower hinge motion.
            if receiving {
                flap.step(to: flapTarget, k: 88, c: 17, dt: h)
            } else {
                flap.step(to: flapTarget, k: 22, c: 9.4, dt: h)
            }
            // The cloth travels at a steady pull between two short eases.
            // Brake before changing direction if the user reverses mid-pull.
            let remaining = dustTarget - dust.x
            let acceleration = 7.5
            let speed = min(1.32, sqrt(2 * acceleration * abs(remaining)))
            let goal = remaining < 0 ? -speed : speed
            let change = acceleration * h
            dust.v += max(-change, min(change, goal - dust.v))
            dust.x += dust.v * h
            // A reversal in the last few frames can carry momentum to
            // the previous endpoint. Stop there before pulling back.
            if dust.x <= 0 || dust.x >= 1 {
                dust = Spring(x: min(1, max(0, dust.x)))
            }
            // Loose cotton lags the bag's lurches and hangs with gravity as it
            // tips. It's heavy cloth: it follows slowly and settles in one
            // soft sway, with no flutter.
            drape.v += (-accel.dx * 0.004 - swingAccel * 0.55) * h
            drape.step(to: -swing.angle * 0.5, k: 38, c: 7.4, dt: h)
            drape.x = max(-0.6, min(0.6, drape.x))
            billow.v += -accel.dy * 0.0025 * h
            billow.step(to: 0, k: 70, c: 10, dt: h)
            billow.x = max(-0.4, min(0.4, billow.x))
            // Cord ends: thick cotton cord with leather tips, on ~6 cm of
            // cord, slightly different lengths; they swing and stop quickly.
            cordA.step(length: 70 * scale, gravity: Self.gravity, pivotAccel: pivotAccel(radius: 50),
                       damping: 3.2, drag: 0.9, dt: h)
            cordB.step(length: 80 * scale, gravity: Self.gravity, pivotAccel: pivotAccel(radius: 50),
                       damping: 3.6, drag: 0.9, dt: h)
            for i in 0..<2 {
                var p = i == 0 ? cordA : cordB
                if abs(p.angle) > 0.8 {
                    let over = p.angle - copysign(0.8, p.angle)
                    p.velocity -= (over * 160 + p.velocity * 8) * h
                }
                if i == 0 { cordA = p } else { cordB = p }
            }
            fullness.step(to: fullnessTarget, k: 30, c: 8, dt: h)
            // Handles are leather: they flop with a little bounce, and get
            // pushed around when the bag lurches or tips.
            let lurch = -pitch.v * 0.4
            frontHandle.v += lurch * h * 60
            backHandle.v -= lurch * h * 60
            frontHandle.step(to: frontHandleTarget, k: 38, c: 4.2, dt: h)
            backHandle.step(to: backHandleTarget, k: 45, c: 5, dt: h)
            hover.step(to: hovering ? 1 : 0, k: 210, c: 24, dt: h)
        }
    }

    private mutating func bounce() {
        let restitution = 0.5
        if origin.x < bounds.minX { origin.x = bounds.minX; velocity.dx = abs(velocity.dx) * restitution }
        if origin.x > bounds.maxX { origin.x = bounds.maxX; velocity.dx = -abs(velocity.dx) * restitution }
        if origin.y < bounds.minY { origin.y = bounds.minY; velocity.dy = abs(velocity.dy) * restitution }
        if origin.y > bounds.maxY { origin.y = bounds.maxY; velocity.dy = -abs(velocity.dy) * restitution }
    }

    // MARK: - Kicks

    mutating func jiggle(_ strength: Double = 1) {
        squash.v += 2.4 * strength
        frontHandle.v += 1.6 * strength
        backHandle.v -= 1.0 * strength
        lock.velocity += 2.2 * strength
        cloche.velocity -= 1.6 * strength
        charm.velocity += 2.8 * strength
        lockLift.v += 1.2 * strength
        clocheLift.v += 1.8 * strength
        billow.v += 1.0 * strength
        drape.v -= 0.5 * strength
        cordA.velocity += 1.8 * strength
        cordB.velocity -= 1.4 * strength
    }

    /// Let the weight land once, with lighter taps within a batch.
    mutating func catchFile(last: Bool) {
        let amount = last ? 1.0 : 0.26
        hop.v -= 1.45 * amount
        squash.v += 1.65 * amount
        frontHandle.v += 0.52 * amount
        backHandle.v -= 0.32 * amount
        lock.velocity += 0.9 * amount
        cloche.velocity -= 0.62 * amount
    }

    mutating func tap() {
        hop.v += 2.2
        jiggle(0.8)
    }

    mutating func tilt(_ amount: Double) {
        pitchHome = min(0.6, max(-0.35, pitchHome + amount))
    }

    var hasCustomView: Bool { yawHome != Self.restYaw || pitchHome != 0 || lastTurn != nil }

    mutating func resetView() {
        lastTurn = nil
        yawHome = Self.restYaw
        yaw.v = 0
        pitchHome = 0
    }

    mutating func spin(_ amount: Double) {
        lastTurn = time
        yaw.v += amount
    }
}
