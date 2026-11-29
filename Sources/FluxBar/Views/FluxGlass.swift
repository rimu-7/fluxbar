import SwiftUI
import AppKit
import ClipCore

/// Presentation tokens shared by the app window, clipboard workspace and menu HUD.
enum FluxPalette {
    static let crystal = Color(red: 0.231, green: 0.510, blue: 0.965)
    static let network = Color(red: 0.055, green: 0.647, blue: 0.914)
    static let battery = Color(red: 0.063, green: 0.725, blue: 0.506)
    static let caffeine = Color(red: 0.976, green: 0.451, blue: 0.086)
    static let clipboard = Color(red: 0.388, green: 0.400, blue: 0.945)
    static let code = Color(red: 0.078, green: 0.722, blue: 0.651)
    static let image = Color(red: 0.545, green: 0.361, blue: 0.965)
    static let amber = Color(red: 0.961, green: 0.620, blue: 0.043)
    static let rose = Color(red: 0.957, green: 0.247, blue: 0.369)
    static func ink(_ tint: Color, scheme: ColorScheme) -> Color {
        guard scheme == .light else { return tint }
        return Color(nsColor: NSColor(tint).blended(withFraction: 0.30, of: .black) ?? .labelColor)
    }
    static func secondary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white.opacity(0.82) : .black.opacity(0.65)
    }
}

extension ClipType {
    var tint: Color {
        switch self {
        case .text: return FluxPalette.clipboard
        case .link: return FluxPalette.crystal
        case .code: return FluxPalette.code
        case .color: return FluxPalette.rose
        case .image: return FluxPalette.image
        case .file: return FluxPalette.amber
        }
    }
    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .color: return "paintpalette.fill"
        case .image: return "photo.fill"
        case .file: return "doc.fill"
        }
    }
}

struct FluxGlassBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            if reduceTransparency || contrast == .increased { Color(nsColor: .windowBackgroundColor) }
            else {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, state: .active)
                (scheme == .dark ? Color.black.opacity(0.28) : Color.white.opacity(0.025))
            }
        }.ignoresSafeArea()
    }
}

private struct FluxGlassModifier: ViewModifier {
    let tint: Color?
    let radius: CGFloat
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: radius))
                .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.primary.opacity(0.32)))
        } else { supportedGlass(content) }
    }
    @ViewBuilder private func supportedGlass(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(tint?.opacity(0.16)).interactive(interactive), in: RoundedRectangle(cornerRadius: radius))
        } else { fallback(content) }
        #else
        fallback(content)
        #endif
    }
    private func fallback(_ content: Content) -> some View {
        content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
            .background((tint ?? .clear).opacity(0.07), in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(LinearGradient(
                colors: [.white.opacity(scheme == .dark ? 0.24 : 0.65), .white.opacity(0.05)],
                startPoint: .topLeading, endPoint: .bottomTrailing)))
            .shadow(color: .black.opacity(scheme == .dark ? 0.12 : 0.045), radius: 10, x: 0, y: 4)
    }
}

struct FluxGlassGroup<Content: View>: View {
    let spacing: CGFloat
    let content: Content
    init(spacing: CGFloat = 10, @ViewBuilder content: () -> Content) { self.spacing = spacing; self.content = content() }
    @ViewBuilder var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) { GlassEffectContainer(spacing: spacing) { content } }
        else { content }
        #else
        content
        #endif
    }
}

private struct FluxNumericModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 14.0, *), !reduceMotion { content.monospacedDigit().contentTransition(.numericText()) }
        else { content.monospacedDigit() }
    }
}
extension View {
    func fluxGlass(tint: Color? = nil, radius: CGFloat = 12, interactive: Bool = false) -> some View {
        modifier(FluxGlassModifier(tint: tint, radius: radius, interactive: interactive))
    }
    func fluxNumeric() -> some View { modifier(FluxNumericModifier()) }
}

struct FluxPanel<Content: View>: View {
    let tint: Color
    let padding: CGFloat
    let fillHeight: Bool
    let content: Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    init(tint: Color = FluxPalette.crystal, padding: CGFloat = 20, fillHeight: Bool = false, @ViewBuilder content: () -> Content) {
        self.tint = tint; self.padding = padding; self.fillHeight = fillHeight; self.content = content()
    }
    var body: some View {
        content.padding(padding).frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .background {
                // The window already supplies native behind-window blur. A second
                // blur per information card needlessly allocates large backing surfaces.
                RoundedRectangle(cornerRadius: 18).fill(Color(nsColor: .controlBackgroundColor).opacity(opaque || contrast == .increased ? 1 : (scheme == .dark ? 0.32 : 0.38)))
                RoundedRectangle(cornerRadius: 18).fill(tint.opacity(scheme == .dark ? 0.055 : 0.025))
            }
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(contrast == .increased ? Color.primary.opacity(0.35) : .white.opacity(scheme == .dark ? (hovered ? 0.29 : 0.15) : 0.7)))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: hovered)
            .onHover { hovered = $0 }
    }
}

struct FluxIconBadge: View {
    @Environment(\.colorScheme) private var scheme
    let symbol: String
    let tint: Color
    var size: CGFloat = 34
    var body: some View {
        Image(systemName: symbol).symbolRenderingMode(.hierarchical)
            .font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(FluxPalette.ink(tint, scheme: scheme))
            .frame(width: size, height: size)
            .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: size * 0.30))
            .overlay(RoundedRectangle(cornerRadius: size * 0.30).strokeBorder(tint.opacity(0.13)))
            .accessibilityHidden(true)
    }
}

struct FluxPill: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let tint: Color
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).symbolRenderingMode(.hierarchical).foregroundStyle(FluxPalette.ink(tint, scheme: scheme)) }
            Text(title).fluxNumeric().foregroundStyle(.primary)
        }.font(.caption.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(FluxPalette.ink(tint, scheme: scheme)).fluxGlass(tint: tint, radius: 20)
    }
}

struct FluxActionStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    var tint: Color = FluxPalette.crystal
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(.primary)
            .fluxGlass(tint: prominent ? tint : nil, radius: 10, interactive: true)
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct FluxCardHeader: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    var action: (() -> Void)? = nil
    var body: some View {
        HStack(spacing: 10) {
            FluxIconBadge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(FluxPalette.secondary(scheme)) }
            }
            Spacer(minLength: 4)
            if let action {
                Button(action: action) { Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)).padding(6) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Open \(title)").accessibilityLabel("Open \(title)")
            }
        }
    }
}

struct FluxSettingsRow<Control: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    var subtitle: String = ""
    let control: Control
    init(_ title: String, subtitle: String = "", @ViewBuilder control: () -> Control) {
        self.title = title; self.subtitle = subtitle; self.control = control()
    }
    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(FluxPalette.secondary(scheme)).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            control.controlSize(.small)
        }.padding(.vertical, 7)
    }
}

@MainActor
func fluxSetting<T>(_ path: WritableKeyPath<AppSettings, T>) -> Binding<T> {
    let model = ClipBarViewModel.shared
    return Binding(get: { model.settings[keyPath: path] }, set: { value in
        var settings = model.settings; settings[keyPath: path] = value; model.updateSettings(settings)
    })
}

private struct FluxActiveSymbolModifier: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 14.0, *), !reduceMotion { content.symbolEffect(.bounce, value: active) }
        else { content }
    }
}
extension View {
    func fluxActiveSymbol(_ active: Bool) -> some View { modifier(FluxActiveSymbolModifier(active: active)) }
}

#if DEBUG
/// Debug-only capture of this process's own window. The legacy CoreGraphics
/// entry point is resolved at runtime so current SDK availability annotations
/// do not prevent capturing older systems. It never requests desktop access.
@MainActor
enum FluxUICapture {
    static func png(window: NSWindow?, view: NSView) -> Data? {
        autoreleasepool { capture(window: window, view: view) }
    }
    private static func capture(window: NSWindow?, view: NSView) -> Data? {
        if let window, let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") {
            typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            let capture = unsafeBitCast(address, to: Capture.self)
            if let image = capture(.null, CGWindowListOption.optionIncludingWindow.rawValue,
                                   UInt32(window.windowNumber), CGWindowImageOption.boundsIgnoreFraming.rawValue)?.takeRetainedValue() {
                return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            }
        }
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])
    }
}
#endif
