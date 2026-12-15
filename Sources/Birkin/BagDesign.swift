import SceneKit
import simd

/// Which bag is on the desk. The Birkin comes in its four classic sizes;
/// the others are each their own model.
enum BagStyle: String, CaseIterable, Identifiable {
    case birkin25, birkin30, birkin35, birkin40, flap, ladyDior, tabby, bonnie

    var id: String { rawValue }

    enum Family: String, CaseIterable, Identifiable {
        case birkin, flap, ladyDior, tabby, bonnie
        var id: String { rawValue }
        var name: String {
            switch self {
            case .birkin: "Birkin"
            case .flap: "Classic Flap"
            case .ladyDior: "Lady Dior"
            case .tabby: "Tabby"
            case .bonnie: "Bonnie"
            }
        }
        /// What picking the family gives you.
        var defaultStyle: BagStyle {
            switch self {
            case .birkin: .birkin30
            case .flap: .flap
            case .ladyDior: .ladyDior
            case .tabby: .tabby
            case .bonnie: .bonnie
            }
        }
    }

    var family: Family {
        switch self {
        case .birkin25, .birkin30, .birkin35, .birkin40: .birkin
        case .flap: .flap
        case .ladyDior: .ladyDior
        case .tabby: .tabby
        case .bonnie: .bonnie
        }
    }

    /// Families shown in the picker (a family appears once its model is finished).
    static let families: [Family] = [.birkin, .flap, .ladyDior, .tabby, .bonnie]

    static let birkinSizes: [BagStyle] = [.birkin25, .birkin30, .birkin35, .birkin40]

    /// Birkin size in centimetres, as on the label.
    var birkinSize: Int? {
        switch self {
        case .birkin25: 25
        case .birkin30: 30
        case .birkin35: 35
        case .birkin40: 40
        default: nil
        }
    }

    var name: String { birkinSize.map { "Birkin \($0)" } ?? family.name }

    /// How big the bag (and its window) is on screen, relative to a Birkin 30.
    /// Bigger bags really are bigger, but not so much a 40 swamps the desk.
    var screenScale: Double {
        switch self {
        case .birkin25: 0.86
        case .birkin30: 1
        case .birkin35: 1.12
        case .birkin40: 1.25
        default: 1
        }
    }

    /// The Birkin model is a 30; the other sizes are its real proportions
    /// (W × H × D: 25×20×13, 30×22×16, 35×25×18, 40×30×21 cm), divided by
    /// how much bigger the window gets.
    var birkinProportions: SIMD3<Float> {
        let real: SIMD3<Float> = switch self {
        case .birkin25: [25 / 30, 20 / 22, 13 / 16]
        case .birkin35: [35 / 30, 25 / 22, 18 / 16]
        case .birkin40: [40 / 30, 30 / 22, 21 / 16]
        default: [1, 1, 1]
        }
        return real / Float(screenScale)
    }

    static func with(id: String?) -> BagStyle { BagStyle(rawValue: id ?? "") ?? .birkin30 }
}

/// The shared materials a bag is made from. They're repainted by `BagRig.apply`
/// whenever the colour, leather, hardware or stitching changes.
struct BagKit {
    /// Add everything here. Bag space: origin at the bottom centre, +y up,
    /// +z towards the viewer, 1 unit = 30 cm.
    let root: SCNNode
    /// Main panels (true-scale grain).
    let leather: SCNMaterial
    /// Straps, tabs and smaller pieces of the same leather.
    let trim: SCNMaterial
    /// Handles: drier, deeper grain.
    let handleLeather: SCNMaterial
    /// Lining seen inside the mouth.
    let interior: SCNMaterial
    /// Underside of a flap (same colour, a shade deeper, fine goatskin).
    let flapInterior: SCNMaterial
    let metal: SCNMaterial
    /// Painted edges (tranche).
    let edge: SCNMaterial
    let thread: SCNMaterial
}

/// Everything that moves, as the physics sees it this frame.
struct BagPose {
    /// 0 closed … 1 fully open (the bag opens for a click or a file drop).
    var open: Float = 0
    /// Current swing of the bag (radians, about the view axis), so hanging
    /// things can counter-rotate to hang straight down.
    var roll: Float = 0
    /// World angles of two independent dangling pendulums (charms, tassels…).
    var lockAngle: Float = 0
    var clocheAngle: Float = 0
    /// How far those dangling pieces are lifted out from the bag.
    var lockLift: Float = 0
    var clocheLift: Float = 0
    /// Handles hinge at their bases (radians, + leans towards the viewer).
    var frontHandleTilt: Float = 0
    var backHandleTilt: Float = 0
    /// How stuffed the bag is, 0…1.
    var full: Float = 0
    /// Small give in a closed flap when the bag is jerked.
    var flapFlex: Float = 0
}

/// A bag other than the Birkin. `BagRig` gives it the studio (lights,
/// camera, dust bag, contact shadow, materials) and it builds and poses
/// its own geometry.
protocol BagDesign: AnyObject {
    /// From the bottom of the bag to where it hangs from (top of the handle
    /// or chain), in units. The Birkin's is 1.27. Keep it under ~1.4.
    var hangTop: Float { get }
    /// Overall scale in the scene, so a smaller bag still reads at a similar
    /// size to the Birkin on screen.
    var displayScale: Float { get }
    /// Height (bag space) a dropped file falls to and vanishes at: just inside the mouth.
    var mouthY: Float { get }
    /// Height (bag space) dropped files start falling from.
    var dropStartY: Float { get }
    /// Where a keychain clips on.
    var charmMount: CharmMount { get }
    func build(_ kit: BagKit)
    func pose(_ pose: BagPose)
}

enum BagDesigns {
    static func make(_ style: BagStyle) -> BagDesign? {
        switch style {
        case .birkin25, .birkin30, .birkin35, .birkin40: nil
        case .flap: ClassicFlap()
        case .ladyDior: LadyDior()
        case .tabby: Tabby()
        case .bonnie: Bonnie()
        }
    }
}
