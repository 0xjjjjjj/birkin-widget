import CoreGraphics
import Foundation

/// One weave for both faces, with the carriage printed into the front
/// panel's UVs so the ink bends with the cloth even in the pooled folds.
enum DustCloth {
    static let plain = makeCloth(printed: false)
    static let birkin = makeCloth(printed: true)

    private static func makeCloth(printed: Bool) -> CGImage? {
        let side = 1024
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 2 * side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: 8 * side, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // A broken twill. Alternate the direction of the floats at each
        // stripe, with a slightly cooler warp and a warmer weft.
        let tile = 64
        var bytes = [UInt8](repeating: 255, count: tile * tile * 4)
        for y in 0..<tile {
            for x in 0..<tile {
                let diagonal = x % 32 < 16 ? x : 31 - x % 32
                let warp = (diagonal + y) % 8 < 4
                let yarn = warp ? x : y
                let light = (yarn % 2 == 0 ? 3 : -3) + (x % 16 == 0 ? -4 : 0)
                let i = (y * tile + x) * 4
                bytes[i] = UInt8((warp ? 228 : 211) + light)
                bytes[i + 1] = UInt8((warp ? 222 : 202) + light)
                bytes[i + 2] = UInt8((warp ? 211 : 187) + light)
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let swatch = CGImage(width: tile, height: tile, bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: tile * 4, space: space, bitmapInfo: context.bitmapInfo,
                                    provider: provider, decode: nil, shouldInterpolate: false,
                                    intent: .defaultIntent) else { return nil }
        context.draw(swatch, in: CGRect(x: 0, y: 0, width: tile, height: tile), byTiling: true)
        if printed {
            context.translateBy(x: 512, y: 494)
            context.scaleBy(x: 1.27, y: -1.14)
            drawCarriage(in: context)
        }
        return context.makeImage()
    }

    /// Small two-ring equestrian seal in espresso ink. Coordinates run
    /// down from the centre of the seal, with the wheels on the left.
    private static func drawCarriage(in c: CGContext) {
        c.setFillColor(red: 0.24, green: 0.135, blue: 0.085, alpha: 0.96)
        c.setStrokeColor(red: 0.24, green: 0.135, blue: 0.085, alpha: 0.96)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ width: CGFloat) {
            c.setLineWidth(width)
            c.strokeEllipse(in: CGRect(x: x - r, y: y - r, width: 2*r, height: 2*r))
        }
        func line(_ width: CGFloat, _ points: CGPoint...) {
            c.setLineWidth(width)
            c.addLines(between: points)
            c.strokePath()
        }
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        ring(0, 0, 96, 4.5)
        ring(0, 0, 88, 1.7)
        line(2.5, p(-74, 9), p(74, 9))
        // Spoked wheels, leaf springs, carriage and raised driver's seat.
        for (x,r): (CGFloat,CGFloat) in [(-54, 16), (-18, 12)] {
            let y = 8 - r
            ring(x, y, r, 2.8)
            for i in 0..<6 {
                let a = CGFloat(i) * .pi / 6
                let dx = cos(a) * r, dy = sin(a) * r
                line(1.2, p(x - dx, y - dy), p(x + dx, y + dy))
            }
            ring(x, y, 2, 2)
        }
        line(2.4, p(-54,-8), p(-38,-5), p(-29,-16), p(-18,-4), p(-9,-15), p(30,-19))
        line(3, p(-68,-30), p(-54,-29), p(-48,-19), p(-32,-19), p(-27,-33), p(-16,-32))
        line(5, p(-49,-24), p(-33,-24))
        line(2, p(-64,-31), p(-60,-42), p(-42,-42), p(-39,-31))
        line(5, p(-58,-37), p(-44,-37))
        // Horse in profile, harness and reins.
        c.move(to: p(1,-18))
        c.addCurve(to: p(25,-29), control1: p(-7,-39), control2: p(17,-25))
        c.addCurve(to: p(44,-45), control1: p(36,-32), control2: p(32,-51))
        for q in [p(45,-51),p(48,-43),p(55,-34),p(52,-31),p(43,-35),p(39,-20),p(33,-12),p(29,-17)] {
            c.addLine(to: q)
        }
        c.addCurve(to: p(1,-18), control1: p(20,-10), control2: p(11,-16))
        c.fillPath()
        line(3.4, p(5,-21), p(1,-6), p(-3,6), p(0,6))
        line(2.3, p(9,-17), p(9,-7), p(17,6), p(20,6))
        line(3.2, p(34,-18), p(35,-5), p(32,6), p(36,6))
        line(2.4, p(37,-19), p(46,-12), p(42,-4), p(45,-4))
        line(3, p(5,-28), p(-2,-28), p(-9,-18), p(-13,-17))
        line(1.6, p(-28,-30), p(9,-33), p(48,-39), p(59,-24))
        // Groom with hat.
        line(2.3, p(55,-40), p(67,-40))
        c.fill(CGRect(x: 58, y: -47, width: 7, height: 12))
        line(6, p(61,-31), p(62,-13))
        line(2.5, p(61,-29), p(54,-21), p(50,-23))
        line(3, p(60,-16), p(57,6), p(54,6))
        line(3, p(63,-15), p(66,6), p(63,6))
        // Slab serifs stay legible at the widget's small sizes.
        for x: CGFloat in [-17,17] {
            line(8, p(x,26), p(x,64))
            for y: CGFloat in [25,65] { line(4, p(x-9,y), p(x+9,y)) }
        }
        line(4.5, p(-17,44), p(17,44))
    }
}
