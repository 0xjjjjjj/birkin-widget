import AppKit
import SwiftUI
import simd

/// The atelier: choose the colour, leather and hardware of your Birkin.
/// Liquid-glass card, boutique typography, Apple restraint.
struct StudioView: View {
    @ObservedObject var model: BagModel
    /// The floating card next to the bag draws its own glass;
    /// the menu bar version sits in a popover and always shows settings.
    var floating = true
    @State private var showMore: Bool
    /// Double-click a colour to tune its hue and intensity.
    @State private var adjusting: Bool
    @State private var lastSwatch: (id: Leather.ID, time: TimeInterval)?

    init(model: BagModel, floating: Bool = true, expanded: Bool = false, adjusting: Bool = false) {
        self.model = model
        self.floating = floating
        _showMore = State(initialValue: expanded)
        _adjusting = State(initialValue: adjusting)
    }

    var body: some View {
        VStack(spacing: 10) {
            bags.padding(.horizontal, 12).padding(.vertical, 10).background(LiquidGlass(cornerRadius: 26))
            colors.padding(14).background(LiquidGlass(cornerRadius: 26))
            textures.padding(.horizontal, 12).padding(.vertical, 10).background(LiquidGlass(cornerRadius: 30))
            hardware.background(LiquidGlass(cornerRadius: 26))
            if floating {
                settingsMorph
            } else {
                settings.padding(.horizontal, 16).padding(.vertical, 10)
                    .background(LiquidGlass(cornerRadius: 22))
            }
        }
        .frame(width: 300)
        .padding(floating ? 26 : 12)
    }

    private func grid(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 0), count: count)
    }

    // MARK: Bag

    private var bags: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: grid(max(5, BagStyle.families.count)), spacing: 0) {
                ForEach(BagStyle.families) { family in
                    Enamel(selected: family == model.style.family) {
                        ZStack {
                            Circle().fill(.white.opacity(0.55))
                            BagGlyph(family: family)
                                .fill(Color(nsColor: model.bagColor))
                                .overlay(BagGlyph(family: family).stroke(.black.opacity(0.18), lineWidth: 0.5))
                                .padding(5)
                        }
                    }
                    .onTapGesture {
                        guard family != model.style.family else { return }
                        select { model.style = family.defaultStyle }
                    }
                    .help(family.name)
                }
            }
            // Measured with every row showing (see StudioPanelController).
            if model.style.family == .birkin || adjusting {
                HStack(spacing: 6) {
                    ForEach(BagStyle.birkinSizes) { size in
                        let on = size == model.style
                        Text("\(size.birkinSize ?? 0)")
                            .font(.system(size: 11, weight: on ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(on ? .primary : .secondary)
                            .frame(maxWidth: .infinity, minHeight: 22)
                            .background(Capsule().fill(.white.opacity(on ? 0.5 : 0)))
                            .overlay(Capsule().strokeBorder(.white.opacity(on ? 0.6 : 0), lineWidth: 0.5))
                            .contentShape(Capsule())
                            .onTapGesture { if !on { select { model.style = size } } }
                            .help(size.name)
                    }
                }
                .padding(.horizontal, 4)
                .transition(.opacity)
            }
            #if DEBUG
            LazyVGrid(columns: grid(Charm.allCases.count), spacing: 0) {
                ForEach(Charm.allCases) { charm in
                    Enamel(selected: charm == model.charm) {
                        ZStack {
                            Circle().fill(.white.opacity(0.55))
                            CharmGlyph(charm: charm, color: Color(nsColor: model.bagColor))
                                .padding(5)
                        }
                    }
                    .onTapGesture { select { model.charm = charm } }
                    .help(charm.name)
                }
            }
            #endif
        }
    }

    // MARK: Colour & leather

    private var colors: some View {
        VStack(spacing: 14) {
            LazyVGrid(columns: grid(7), spacing: 12) {
                ForEach(Leather.all) { leather in
                    Enamel(selected: leather == model.leather) {
                        Circle().fill(Color(nsColor: leather == model.leather ? model.bagColor : leather.color))
                    }
                    .onTapGesture {
                        // Apply the first tap immediately. Only a second tap
                        // on the same swatch opens or closes the tuner.
                        let now = ProcessInfo.processInfo.systemUptime
                        if let lastSwatch, lastSwatch.id == leather.id, model.leather == leather,
                           now - lastSwatch.time <= NSEvent.doubleClickInterval {
                            self.lastSwatch = nil
                            select { withAnimation(.easeOut(duration: 0.15)) { adjusting.toggle() } }
                        } else {
                            lastSwatch = (leather.id, now)
                            if model.leather != leather { select { model.leather = leather } }
                        }
                    }
                    .help(leather.name)
                }
            }
            if adjusting {
                ColorTuner(base: model.leather.color, tint: $model.tint)
                    .transition(.asymmetric(insertion: .scale(scale: 0.96, anchor: .top).combined(with: .opacity),
                                            removal: .opacity))
            }
        }
    }

    private var textures: some View {
        LazyVGrid(columns: grid(LeatherTexture.allCases.count), spacing: 0) {
            ForEach(LeatherTexture.allCases) { texture in
                Enamel(selected: texture == model.texture) {
                    LeatherSwatch(texture: texture, color: model.bagColor)
                }
                .onTapGesture { if model.texture != texture { select { model.texture = texture } } }
                .help("\(texture.name) — \(texture.subtitle)")
            }
        }
    }

    // MARK: Hardware

    @Namespace private var hardwareThumb

    private var hardware: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: grid(Hardware.allCases.count), spacing: 0) {
                ForEach(Hardware.allCases) { metal in
                    Enamel(selected: metal == model.hardware) {
                        Circle().fill(metal.gradient)
                    }
                    .onTapGesture { select { model.hardware = metal } }
                    .help(metal.name)
                }
            }
            LazyVGrid(columns: grid(Stitching.allCases.count), spacing: 0) {
                ForEach(Stitching.allCases) { thread in
                    Enamel(selected: thread == model.stitching) {
                        ZStack {
                            Circle().fill(Color(nsColor: model.leather.color))
                            Circle()
                                .inset(by: 6)
                                .stroke(Color(nsColor: thread.color(on: model.leather.color)),
                                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2.6, 2.4]))
                        }
                    }
                    .onTapGesture { select { model.stitching = thread } }
                    .help(thread.name)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    @Namespace private var morph

    /// Like the Dynamic Island: the little glass capsule stretches into the
    /// settings panel on a soft spring, and the controls fade in once it lands.
    private var settingsMorph: some View {
        ZStack(alignment: .top) {
            if showMore {
                settings
                    .padding(.horizontal, 16).padding(.top, 30).padding(.bottom, 10)
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.16)),
                        removal: .opacity.animation(.easeIn(duration: 0.1))))
            }
            Button {
                withAnimation(.spring(response: 0.48, dampingFraction: 0.74)) { showMore.toggle() }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(showMore ? 180 : 0))
                    .frame(width: 34, height: 22)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, showMore ? 6 : 0)
            .help(showMore ? "Hide settings" : "Settings")
        }
        .frame(maxWidth: showMore ? .infinity : 34)
        .background(
            LiquidGlass(cornerRadius: showMore ? 22 : 11, shadow: showMore)
                .matchedGeometryEffect(id: "settings", in: morph)
        )
    }

    private var settings: some View {
        VStack(spacing: 0) {
            row("Size") {
                Slider(value: $model.scale, in: BagScale.range)
                    .frame(width: 120)
                    .help("You can also pinch the bag, or ⌥-scroll over it")
            }
            row("In dust bag") { Toggle("", isOn: $model.inDustBag).labelsHidden() }
            row("Float gently") { Toggle("", isOn: $model.idleFloat).labelsHidden() }
            row("Stay above windows") { Toggle("", isOn: $model.alwaysOnTop).labelsHidden() }
            row("Open at login") { Toggle("", isOn: $model.launchAtLogin).labelsHidden() }
            row("Folder") {
                Menu(model.customFolder?.lastPathComponent ?? "Default") {
                    Button("Default") { model.useOwnFolder() }
                    Button("Choose…") { model.chooseFolder() }
                }
                .fixedSize()
                .disabled(model.isAdding)
                .help(model.customFolder.map { ($0.path as NSString).abbreviatingWithTildeInPath }
                      ?? "Kept inside Birkin, ready to go back where it came from")
            }
            UpdateRow(updater: model.updater)
            HStack(spacing: 12) {
                GlassIconButton(symbol: "location.fill", label: "Bring here") { model.onBringHere?() }
                if model.customFolder == nil {
                    GlassIconButton(symbol: "tray.and.arrow.up.fill", label: "Empty bag") { model.takeOutAll() }
                        .disabled(model.items.isEmpty || model.isAdding)
                }
                GlassIconButton(symbol: "folder", label: "Open in Finder") { model.openBag() }
                GlassIconButton(symbol: "bag.badge.plus", label: "Duplicate") { model.onDuplicate?() }
                Spacer()
                if !model.isPrimary {
                    GlassIconButton(symbol: "bag.badge.minus", label: "Put away") { model.onPutAway?() }
                        .disabled(model.isAdding)
                }
                GlassIconButton(symbol: "power", label: "Quit") { NSApp.terminate(nil) }
            }
            .padding(.top, 10)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
    }

    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(title).font(.system(size: 12))
            Spacer()
            control()
        }
        .frame(height: 28)
    }

    private func binding<V>(_ keyPath: ReferenceWritableKeyPath<BagModel, V>) -> Binding<V> {
        Binding(get: { model[keyPath: keyPath] }, set: { v in select { model[keyPath: keyPath] = v } })
    }

    private func select(_ change: () -> Void) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        // Only the selection ring needs a spring. Animating the whole
        // panel also redraws every tinted swatch and glass background.
        change()
    }
}

/// Liquid glass: real frosted material, a specular edge catching light along
/// the top, a faint inner sheen and a soft floating shadow.
struct LiquidGlass: View {
    var cornerRadius: CGFloat
    var shadow = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Glass(material: .fullScreenUI)
            .clipShape(shape)
            // Faint white body so it reads as glass on any desktop.
            .overlay(shape.fill(.white.opacity(0.07)))
            // Light pooling along the top, like a thick glass lens.
            .overlay(
                shape.fill(
                    LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.06), .clear],
                                   startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45))
                )
                .blendMode(.plusLighter)
            )
            // Specular rim: bright where light hits the top edge, faint below.
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.25),
                                            .white.opacity(0.08), .white.opacity(0.35)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
            .overlay(shape.inset(by: 1).strokeBorder(.black.opacity(0.06), lineWidth: 0.5))
            .shadow(color: .black.opacity(shadow ? 0.16 : 0), radius: 22, y: 10)
            .shadow(color: .black.opacity(shadow ? 0.06 : 0), radius: 2, y: 1)
    }
}

/// Round glass button with an SF Symbol, like Control Center's controls.
private struct GlassIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let open = hovering && enabled
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                if open {
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize()
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .leading)).animation(.easeOut(duration: 0.2).delay(0.06)),
                            removal: .opacity.animation(.easeIn(duration: 0.08))))
                }
            }
            .foregroundStyle(.primary.opacity(enabled ? 0.8 : 0.3))
            .padding(.horizontal, open ? 13 : 0)
            .frame(minWidth: 34, minHeight: 34)
            .background(LiquidGlass(cornerRadius: 17, shadow: false))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { hovering = h } }
    }
}

/// A glossy enamel swatch. Selected: a hairline gold ring and a soft lift.
/// Hue and intensity, as two glass capsule sliders whose tracks show the
/// colours you'd get, plus a reset that appears once you've changed it.
private struct ColorTuner: View {
    let base: NSColor
    @Binding var tint: Tint

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 10) {
                GlassSlider(value: $tint.hue, range: -0.5...0.5, stops: stops { Tint(hue: $0, intensity: tint.intensity) },
                            thumb: Color(nsColor: tint.apply(to: base)))
                GlassSlider(value: $tint.intensity, range: 0...1.6, stops: stops(range: 0...1.6) { Tint(hue: tint.hue, intensity: $0) },
                            thumb: Color(nsColor: tint.apply(to: base)))
            }
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { tint = .none }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(.ultraThinMaterial))
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .opacity(tint == .none ? 0 : 1)
            .scaleEffect(tint == .none ? 0.7 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: tint == .none)
            .help("Reset")
        }
    }

    private func stops(range: ClosedRange<Double> = -0.5...0.5, _ make: (Double) -> Tint) -> [Color] {
        (0...12).map { i in
            let v = range.lowerBound + (range.upperBound - range.lowerBound) * Double(i) / 12
            return Color(nsColor: make(v).apply(to: base))
        }
    }
}

/// A capsule track filled with its gradient under a glass sheen, and a
/// floating glass thumb tinted with the current colour.
private struct GlassSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let stops: [Color]
    let thumb: Color
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, knob: CGFloat = 22
            let f = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.35), .clear, .black.opacity(0.08)],
                                                           startPoint: .top, endPoint: .bottom)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 0.6))
                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
                    .frame(height: 10)
                Circle()
                    .fill(thumb)
                    .padding(4)
                    .background(Circle().fill(.regularMaterial))
                    .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: 0.6))
                    .shadow(color: .black.opacity(dragging ? 0.28 : 0.18), radius: dragging ? 6 : 3, y: dragging ? 3 : 1.5)
                    .frame(width: knob, height: knob)
                    .scaleEffect(dragging ? 1.15 : 1)
                    .offset(x: CGFloat(f) * (w - knob))
                    .animation(.spring(response: 0.25, dampingFraction: 0.7), value: dragging)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    dragging = true
                    let t = min(1, max(0, (g.location.x - knob / 2) / (w - knob)))
                    var v = range.lowerBound + Double(t) * (range.upperBound - range.lowerBound)
                    // Gentle detent at the original colour.
                    let home = range.contains(1) && range.lowerBound >= 0 ? 1.0 : 0.0
                    if abs(v - home) < (range.upperBound - range.lowerBound) * 0.02 {
                        if abs(value - home) > 1e-9 { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                        v = home
                    }
                    value = v
                }
                .onEnded { _ in dragging = false })
        }
        .frame(height: 24)
    }
}

private struct Enamel<Fill: View>: View {
    let selected: Bool
    @ViewBuilder var fill: Fill
    @State private var hovering = false

    var body: some View {
        ZStack {
            fill
                .overlay(
                    // Glaze: a highlight up top and a little depth below.
                    Circle().fill(
                        LinearGradient(colors: [.white.opacity(0.38), .clear, .black.opacity(0.1)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                )
                .overlay(Circle().strokeBorder(.black.opacity(0.08), lineWidth: 0.5))
                .frame(width: 26, height: 26)
                .shadow(color: .black.opacity(selected ? 0.22 : 0.12), radius: selected ? 5 : 2, y: selected ? 3 : 1)
            Circle()
                .strokeBorder(Hardware.gold.gradient, lineWidth: 1.2)
                .frame(width: 33, height: 33)
                .opacity(selected ? 1 : 0)
                .scaleEffect(selected ? 1 : 0.85)
        }
        .frame(width: 34, height: 34)
        .scaleEffect(selected ? 1.04 : (hovering ? 1.06 : 1))
        .offset(y: selected ? -1 : 0)
        .animation(.spring(response: 0.18, dampingFraction: 0.85), value: selected)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
        .onHover { hovering = $0 }
        .contentShape(Circle())
    }
}

extension Hardware {
    /// Polished metal, for the hardware chips and the selection ring.
    var gradient: LinearGradient {
        switch self {
        case .gold:
            return LinearGradient(colors: [Color(red: 1, green: 0.92, blue: 0.68), Color(red: 0.86, green: 0.66, blue: 0.3),
                                    Color(red: 0.98, green: 0.84, blue: 0.52)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        default:
            let base = Color(nsColor: color)
            let light = Color(nsColor: color.blended(withFraction: 0.45, of: .white) ?? color)
            let dark = Color(nsColor: color.blended(withFraction: 0.3, of: .black) ?? color)
            return LinearGradient(colors: [light, dark, base], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// Version, and an update button when a newer release is out.
private struct UpdateRow: View {
    @ObservedObject var updater: Updater

    var body: some View {
        HStack {
            Text("Version \(updater.currentVersion)").font(.system(size: 12))
            Spacer()
            switch updater.state {
            case .available(let version):
                Button("Update to \(version)") { updater.install() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            case .installing:
                ProgressView().controlSize(.small)
                Text("Updating…").font(.system(size: 11)).foregroundStyle(.secondary)
            case .checking:
                ProgressView().controlSize(.small)
            case .upToDate:
                Button("Up to date") { updater.check() }
                    .buttonStyle(.borderless).font(.system(size: 11)).foregroundStyle(.secondary)
            case .failed:
                Button("Retry") { updater.check() }
                    .buttonStyle(.borderless).font(.system(size: 11))
            case .idle:
                Button("Check for Updates") { updater.check() }
                    .buttonStyle(.borderless).font(.system(size: 11))
            }
        }
        .frame(height: 28)
    }
}


// MARK: - Texture previews

/// Small lit swatches of each leather, shaded from its normal map.
@MainActor
enum TexturePreview {
    /// Shaded once per leather, in grey: diffuse light (tinted on the GPU with
    /// the bag's colour) and the specular highlight added on top. Changing
    /// colour or dragging the tint sliders costs nothing.
    private static var cache: [LeatherTexture: (shade: NSImage, spec: NSImage)] = [:]

    static func layers(_ texture: LeatherTexture) -> (shade: NSImage, spec: NSImage) {
        if let hit = cache[texture] { return hit }
        let normal = Textures.normalMap(for: texture)
        let size = 96
        var src = [UInt8](repeating: 0, count: 256 * 256 * 4)
        if let ctx = CGContext(data: &src, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 256 * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            // Show about 4 cm of leather, whatever size the source covers
            // (a scanned hide spans 30 cm or more; procedural tiles ~5 cm).
            let covers = 30 / Double(texture.tiling)
            let fraction = min(1, 10.7 / covers)
            let side = 256 / fraction
            ctx.draw(normal, in: CGRect(x: 0, y: 256 - side, width: side, height: side))
        }
        let light = simd_normalize(SIMD3<Double>(-0.45, 0.55, 0.7))
        let half = simd_normalize(light + SIMD3(0, 0, 1))
        let gloss = 1 - Double(texture.roughness)
        let bump = Double(texture.normalIntensity)
        var shade = [UInt8](repeating: 255, count: size * size * 4)
        var spec = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let i = (y * 256 + x) * 4
                var n = SIMD3<Double>(Double(src[i]) / 127.5 - 1, Double(src[i + 1]) / 127.5 - 1, Double(src[i + 2]) / 127.5 - 1)
                n = simd_normalize(SIMD3(n.x * bump, n.y * bump, n.z))
                let fx = Double(x) / Double(size) - 0.35, fy = Double(y) / Double(size) - 0.3
                let vignette = 1 - 0.35 * (fx * fx + fy * fy)
                let d = min(1, (0.45 + 0.6 * max(0, simd_dot(n, light))) * vignette)
                let sp = min(1, pow(max(0, simd_dot(n, half)), 8 + gloss * 60) * (0.1 + gloss * 0.6))
                let o = (y * size + x) * 4
                let dv = UInt8(d * 255), sv = UInt8(sp * 255)
                shade[o] = dv; shade[o + 1] = dv; shade[o + 2] = dv
                spec[o] = sv; spec[o + 1] = sv; spec[o + 2] = sv
            }
        }
        func image(_ px: [UInt8]) -> NSImage {
            let provider = CGDataProvider(data: Data(px) as CFData)!
            let cg = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                             provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
            return NSImage(cgImage: cg, size: NSSize(width: size, height: size))
        }
        let result = (image(shade), image(spec))
        cache[texture] = result
        return result
    }
}

/// A leather swatch: grey shading tinted with the colour, highlight on top.
private struct LeatherSwatch: View {
    let texture: LeatherTexture
    let color: NSColor

    var body: some View {
        let layers = TexturePreview.layers(texture)
        ZStack {
            Image(nsImage: layers.shade).resizable().interpolation(.high)
                .colorMultiply(Color(nsColor: color))
            Image(nsImage: layers.spec).resizable().interpolation(.high)
                .blendMode(.plusLighter)
        }
        .compositingGroup()
        .clipShape(Circle())
    }
}

// MARK: - Floating panel

final class StudioPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Shows the studio in a floating glass card next to the bag.
@MainActor
final class StudioPanelController {
    private let model: BagModel
    private var panel: StudioPanel?
    private var monitors: [Any] = []

    private var onFirstOpen: (() -> Void)?

    init(model: BagModel, onFirstOpen: @escaping () -> Void) {
        self.model = model
        self.onFirstOpen = onFirstOpen
    }

    var isOpen: Bool { panel?.isVisible == true }
    private var cachedSize: CGSize?

    /// Room for everything at once (settings and colour tuner showing).
    private func fullSize() -> CGSize {
        if let cachedSize { return cachedSize }
        let size = NSHostingView(rootView: StudioView(model: model, floating: true, expanded: true, adjusting: true)).fittingSize
        cachedSize = size
        return size
    }

    /// Builds the panel and lays out its content once, off screen.
    func prewarm() {
        guard panel == nil else { return }
        let panel = makePanel()
        self.panel = panel
        let size = fullSize()
        let host = NSHostingView(rootView: StudioView(model: model, floating: true)
            .frame(width: size.width, height: size.height, alignment: .top))
        host.wantsLayer = true
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        host.display()
    }

    func toggle(near bagFrame: NSRect, expanded: Bool = false) {
        isOpen ? close() : open(near: bagFrame, expanded: expanded)
    }

    func open(near bagFrame: NSRect, expanded: Bool = false) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // Fresh content each time, so it opens collapsed or with settings showing.
        let size = fullSize()
        let host = NSHostingView(rootView: StudioView(model: model, floating: true, expanded: expanded)
            .frame(width: size.width, height: size.height, alignment: .top))
        host.wantsLayer = true
        panel.contentView = host
        let screen = NSScreen.screens.first { $0.frame.intersects(bagFrame) } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        var x = bagFrame.maxX - bagFrame.width * 0.18
        if x + size.width > vf.maxX { x = bagFrame.minX + bagFrame.width * 0.18 - size.width }
        var y = bagFrame.midY - size.height / 2
        x = min(max(x, vf.minX), vf.maxX - size.width)
        y = min(max(y, vf.minY), vf.maxY - size.height)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        if let layer = panel.contentView?.layer {
            let pop = CASpringAnimation(keyPath: "transform.scale")
            pop.fromValue = 0.94
            pop.toValue = 1
            pop.damping = 16
            pop.stiffness = 260
            pop.duration = pop.settlingDuration
            layer.add(pop, forKey: "pop")
        }
        installDismissMonitors()
        onFirstOpen?()
        onFirstOpen = nil
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        removeMonitors()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated { panel.orderOut(nil) }
        })
    }

    private func makePanel() -> StudioPanel {
        let panel = StudioPanel(
            contentRect: NSRect(x: 0, y: 0, width: 304, height: 280),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: StudioView(model: model, floating: true))
        host.wantsLayer = true
        panel.contentView = host
        return panel
    }

    private func installDismissMonitors() {
        removeMonitors()
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) {
            monitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] event in
            if event.keyCode == 53 {  // Esc
                MainActor.assumeIsolated { self?.close() }
                return nil
            }
            return event
        }) {
            monitors.append(m)
        }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }
}

/// Tiny outline of each bag for the picker.
struct BagGlyph: Shape {
    let family: BagStyle.Family

    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * w, y: r.minY + y * h) }
        var path = Path()
        switch family {
        case .birkin:
            // Trapezoid body, flap line and two handles.
            path.move(to: p(0.14, 0.88)); path.addLine(to: p(0.86, 0.88))
            path.addLine(to: p(0.78, 0.42)); path.addLine(to: p(0.22, 0.42)); path.closeSubpath()
            path.addPath(handle(p(0.36, 0.43), p(0.64, 0.43), top: p(0.5, 0.14), width: 0.05 * w))
        case .flap:
            path.addRoundedRect(in: CGRect(x: r.minX + 0.1 * w, y: r.minY + 0.46 * h, width: 0.8 * w, height: 0.4 * h),
                                cornerSize: CGSize(width: 0.06 * w, height: 0.06 * w))
            // Chain strap.
            path.addPath(handle(p(0.17, 0.47), p(0.83, 0.47), top: p(0.5, 0.06), width: 0.035 * w))
        case .ladyDior:
            path.addRoundedRect(in: CGRect(x: r.minX + 0.16 * w, y: r.minY + 0.36 * h, width: 0.68 * w, height: 0.52 * h),
                                cornerSize: CGSize(width: 0.08 * w, height: 0.08 * w))
            path.addPath(handle(p(0.3, 0.37), p(0.7, 0.37), top: p(0.5, 0.12), width: 0.05 * w))
        case .tabby:
            path.addRoundedRect(in: CGRect(x: r.minX + 0.1 * w, y: r.minY + 0.5 * h, width: 0.8 * w, height: 0.36 * h),
                                cornerSize: CGSize(width: 0.16 * w, height: 0.16 * w))
            path.addPath(handle(p(0.16, 0.54), p(0.84, 0.54), top: p(0.5, 0.1), width: 0.05 * w))
        case .bonnie:
            // Soft rounded top, one handle.
            path.move(to: p(0.12, 0.86))
            path.addLine(to: p(0.88, 0.86))
            path.addCurve(to: p(0.12, 0.86), control1: p(0.95, 0.28), control2: p(0.05, 0.28))
            path.closeSubpath()
            path.addPath(handle(p(0.34, 0.47), p(0.66, 0.47), top: p(0.5, 0.18), width: 0.055 * w))
        }
        return path
    }

    /// A handle arc as a filled band.
    private func handle(_ a: CGPoint, _ b: CGPoint, top: CGPoint, width: CGFloat) -> Path {
        var arc = Path()
        arc.move(to: a)
        let c = CGPoint(x: top.x, y: 2 * top.y - (a.y + b.y) / 2)
        arc.addQuadCurve(to: b, control: c)
        return arc.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

#if DEBUG
/// Tiny drawing of each keychain for the picker.
struct CharmGlyph: View {
    let charm: Charm
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: Color) {
                ctx.fill(Path(ellipseIn: CGRect(x: x * w - r, y: y * h - r, width: r * 2, height: r * 2)), with: .color(c))
            }
            func eyes(_ y: CGFloat, _ spread: CGFloat) {
                dot(0.5 - spread, y, 1.1, .black.opacity(0.85))
                dot(0.5 + spread, y, 1.1, .black.opacity(0.85))
            }
            let ink = Color.black.opacity(0.18)
            switch charm {
            case .none:
                var slash = Path()
                slash.move(to: CGPoint(x: 0.25 * w, y: 0.75 * h))
                slash.addLine(to: CGPoint(x: 0.75 * w, y: 0.25 * h))
                ctx.stroke(slash, with: .color(.secondary), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            case .cherry:
                var stems = Path()
                stems.move(to: CGPoint(x: 0.5 * w, y: 0.2 * h))
                stems.addQuadCurve(to: CGPoint(x: 0.34 * w, y: 0.58 * h), control: CGPoint(x: 0.38 * w, y: 0.32 * h))
                stems.move(to: CGPoint(x: 0.5 * w, y: 0.2 * h))
                stems.addQuadCurve(to: CGPoint(x: 0.66 * w, y: 0.64 * h), control: CGPoint(x: 0.62 * w, y: 0.34 * h))
                ctx.stroke(stems, with: .color(Color(red: 0.36, green: 0.42, blue: 0.18)), lineWidth: 0.9)
                ctx.fill(Path(ellipseIn: CGRect(x: 0.5 * w, y: 0.16 * h, width: 0.2 * w, height: 0.09 * h)),
                         with: .color(Color(red: 0.3, green: 0.58, blue: 0.24)))
                let red = Color(red: 0.74, green: 0.04, blue: 0.09)
                dot(0.34, 0.66, 0.15 * w, red)
                dot(0.66, 0.72, 0.15 * w, red)
                dot(0.3, 0.62, 0.035 * w, .white.opacity(0.7))
                dot(0.62, 0.68, 0.035 * w, .white.opacity(0.7))
            case .bunny, .bear:
                let bunny = charm == .bunny
                let fur = bunny ? Color(red: 0.97, green: 0.95, blue: 0.9) : Color(red: 0.74, green: 0.55, blue: 0.38)
                if bunny {
                    for sx in [-1.0, 1.0] {
                        var ear = Path(ellipseIn: CGRect(x: -0.07 * w, y: 0, width: 0.14 * w, height: 0.34 * h))
                        ear = ear.applying(CGAffineTransform(rotationAngle: sx * 1.0)
                            .concatenating(CGAffineTransform(translationX: (0.5 + sx * 0.1) * w, y: 0.3 * h)))
                        ctx.fill(ear, with: .color(fur))
                        ctx.stroke(ear, with: .color(ink), lineWidth: 0.4)
                    }
                } else {
                    dot(0.33, 0.27, 0.08 * w, fur)
                    dot(0.67, 0.27, 0.08 * w, fur)
                }
                let body = Path(ellipseIn: CGRect(x: 0.3 * w, y: 0.5 * h, width: 0.4 * w, height: 0.38 * h))
                ctx.fill(body, with: .color(fur))
                ctx.stroke(body, with: .color(ink), lineWidth: 0.4)
                let head = Path(ellipseIn: CGRect(x: 0.28 * w, y: 0.2 * h, width: 0.44 * w, height: 0.38 * h))
                ctx.fill(head, with: .color(fur))
                ctx.stroke(head, with: .color(ink), lineWidth: 0.4)
                if !bunny { dot(0.5, 0.45, 0.08 * w, Color(red: 0.94, green: 0.86, blue: 0.74)) }
                eyes(0.37, 0.08)
                dot(0.5, 0.43, 1.0, bunny ? Color(red: 0.96, green: 0.6, blue: 0.64) : .black.opacity(0.85))
            case .flowers:
                for (x, y, r) in [(0.36, 0.38, 0.17), (0.66, 0.5, 0.17), (0.46, 0.72, 0.17)] {
                    var petals = Path()
                    for i in 0..<5 {
                        let a = Double(i) / 5 * 2 * .pi - .pi / 2
                        let c = CGPoint(x: (x + r * 0.5 * cos(a)) * w, y: (y + r * 0.5 * sin(a)) * h)
                        petals.addEllipse(in: CGRect(x: c.x - r * 0.52 * w, y: c.y - r * 0.52 * h, width: r * 1.04 * w, height: r * 1.04 * h))
                    }
                    ctx.fill(petals, with: .color(.white))
                    ctx.stroke(petals, with: .color(Color(red: 0.85, green: 0.68, blue: 0.3)), lineWidth: 0.6)
                    ctx.fill(petals, with: .color(.white))
                    dot(x, y, 0.05 * w, Color(red: 0.85, green: 0.68, blue: 0.3))
                }
            case .pom:
                for i in 0..<14 {
                    let a = Double(i) / 14 * 2 * .pi
                    dot(0.5 + 0.2 * cos(a), 0.55 + 0.2 * sin(a), 3.4, color)
                }
                dot(0.5, 0.55, 6.5, color)
            }
        }
    }
}
#endif
