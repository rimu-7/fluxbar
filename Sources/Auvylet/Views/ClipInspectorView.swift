import SwiftUI
import AppKit
import ImageIO
import ClipCore

private struct ClipPreviewData: Sendable {
    let text: String
    let highlighted: AttributedString
    let thumbnail: Data?
    let dimensions: String?
    let wordCount: Int
    let truncated: Bool
    static let keywords = try! NSRegularExpression(pattern: "\\b(func|let|var|const|class|struct|enum|import|return|if|else|for|while|def|async|await|public|private|true|false|nil|SELECT|FROM|WHERE)\\b")
    static let strings = try! NSRegularExpression(pattern: "\"[^\"\\n]*\"|'[^'\\n]*'")
    static func load(id: Int64, scheme: ColorScheme) throws -> ClipPreviewData {
        guard let clip = try DatabaseManager.shared.fetchClip(id: id) else { throw DatabaseError(message: "This clip is no longer in history.") }
        try Task.checkCancellation()
        let text = String(clip.content.prefix(50_000))
        var styled = AttributedString(text)
        if clip.formatType == "code" {
            let range = NSRange(text.startIndex..., in: text)
            for (regex, color) in [(keywords, FluxPalette.image), (strings, FluxPalette.code)] {
                for match in regex.matches(in: text, range: range) {
                    if let stringRange = Range(match.range, in: text), let styledRange = Range(stringRange, in: styled) { styled[styledRange].foregroundColor = FluxPalette.ink(color, scheme: scheme) }
                }
            }
        }
        var thumbnail: Data?
        var dimensions: String?
        if clip.formatType == "image", let bytes = clip.resolvedRtfData {
            thumbnail = ThumbnailService.createDownsampledThumbnailData(from: bytes, maxPixelSize: 900)
            if let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
               let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
               let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int {
                dimensions = "\(width) × \(height) px"
            }
        }
        try Task.checkCancellation()
        var checked = 0
        var words = 0
        var inWord = false
        for character in clip.content {
            checked += 1
            if checked % 8192 == 0 { try Task.checkCancellation() }
            if character.isWhitespace { inWord = false }
            else if !inWord { words += 1; inWord = true }
        }
        return ClipPreviewData(text: text, highlighted: styled, thumbnail: thumbnail, dimensions: dimensions, wordCount: words, truncated: clip.charCount > text.count)
    }
}

private actor ClipPreviewLoader {
    static let shared = ClipPreviewLoader()
    func load(id: Int64, scheme: ColorScheme) throws -> ClipPreviewData {
        try Task.checkCancellation()
        return try ClipPreviewData.load(id: id, scheme: scheme)
    }
}

struct ClipInspectorView: View {
    let item: ClipListSummary?
    var onCopy: (() -> Void)?
    @State private var data: ClipPreviewData?
    @State private var image: NSImage?
    @State private var loading = false
    @State private var error: String?
    @State private var copiedValue: String?
    @Environment(\.colorScheme) private var scheme
    private var type: ClipType { ClipType(rawValue: item?.formatType ?? "text") ?? .text }
    var body: some View {
        FluxPanel(tint: type.tint, padding: 16) {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Label("Preview", systemImage: "sidebar.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if let item { Text(item.formatType.uppercased()).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(type.tint).padding(.horizontal, 7).padding(.vertical, 4).background(type.tint.opacity(0.10), in: Capsule()) }
                }
                if let item {
                    if loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else if let error { Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else if let data { content(data, item: item).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
                    Divider().opacity(0.4)
                    HStack(spacing: 12) {
                        stat("Size", ClipFormatting.bytes(item.byteSize))
                        stat("Chars", "\(item.charCount)")
                        if let data { stat("Words", "\(data.wordCount)") }
                    }
                    if let name = item.sourceAppName { Label(name, systemImage: "app").font(.caption).foregroundStyle(.secondary) }
                    if let onCopy { Button(action: onCopy) { Label("Copy clip", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }.buttonStyle(FluxActionStyle(tint: type.tint, prominent: true)) }
                } else {
                    VStack(spacing: 13) {
                        FluxIconBadge(symbol: "doc.text.magnifyingglass", tint: FluxPalette.clipboard, size: 50)
                        Text("A closer look").font(.headline)
                        Text("Select a clip to see its contents and details here.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.task(id: "\(item?.id ?? -1)-\(scheme == .dark)") { await load() }
    }
    @ViewBuilder private func content(_ preview: ClipPreviewData, item: ClipListSummary) -> some View {
        if type == .image {
            VStack(spacing: 12) {
                if let image { Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10)) }
                else { Label("Image preview unavailable", systemImage: "photo").foregroundStyle(.secondary) }
                if let dimensions = preview.dimensions { Text(dimensions).font(.caption).foregroundStyle(.secondary).fluxNumeric() }
                Spacer(minLength: 0)
            }
        } else if type == .color, let color = ParsedClipColor(preview.text) {
            VStack(alignment: .leading, spacing: 14) {
                RoundedRectangle(cornerRadius: 14).fill(color.color).frame(height: 155).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.08)))
                colorButton(color.hex, label: "HEX")
                colorButton(color.rgb, label: "RGB")
                colorButton(color.hsl, label: "HSL")
                Spacer(minLength: 0)
            }
        } else if type == .link, let url = URL(string: preview.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            VStack(alignment: .leading, spacing: 16) {
                FluxIconBadge(symbol: "link", tint: FluxPalette.crystal, size: 45)
                Text(url.host ?? "Link").font(.headline)
                Text(preview.text).font(.callout).textSelection(.enabled).foregroundStyle(.secondary).lineLimit(8)
                Link(destination: url) { Label("Open link", systemImage: "arrow.up.right") }.buttonStyle(FluxActionStyle(tint: FluxPalette.crystal))
                Spacer(minLength: 0)
            }
        } else if type == .file {
            VStack(alignment: .leading, spacing: 14) {
                FluxIconBadge(symbol: "doc.fill", tint: FluxPalette.amber, size: 50)
                Text(preview.text).font(.headline).textSelection(.enabled).lineLimit(6)
                if let raw = item.fileURL, let url = URL(string: raw) {
                    Text(url.path).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(8)
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.buttonStyle(FluxActionStyle(tint: FluxPalette.amber))
                }
                Spacer(minLength: 0)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(type == .code ? preview.highlighted : AttributedString(preview.text))
                        .font(type == .code ? .system(size: 11, design: .monospaced) : .system(size: 12))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    if preview.truncated { Text("Preview limited to the first 50,000 characters. Copy clip keeps the complete content.").font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
    }
    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(value).font(.system(size: 11, weight: .medium, design: .monospaced)).fluxNumeric(); Text(label).font(.system(size: 9)).foregroundStyle(.secondary) }
    }
    private func colorButton(_ value: String, label: String) -> some View {
        Button {
            PasteboardService.shared.copyToPasteboard(content: value)
            copiedValue = label
        } label: {
            HStack { Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary); Spacer(); Text(value).font(.system(size: 10, design: .monospaced)); Image(systemName: copiedValue == label ? "checkmark" : "doc.on.doc").font(.system(size: 9)) }
        }.buttonStyle(FluxActionStyle(tint: FluxPalette.rose))
    }
    private func load() async {
        data = nil; image = nil; error = nil; copiedValue = nil
        guard let id = item?.id else { return }
        loading = true
        do {
            let preview = try await ClipPreviewLoader.shared.load(id: id, scheme: scheme)
            guard !Task.isCancelled else { return }
            data = preview; image = preview.thumbnail.flatMap(NSImage.init(data:)); loading = false
        } catch { if !Task.isCancelled { self.error = error.localizedDescription; loading = false } }
    }
}

private struct ParsedClipColor {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double
    init?(_ string: String) {
        var hex = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hex.hasPrefix("#") else { return nil }; hex.removeFirst()
        if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let number = UInt64(hex, radix: 16) else { return nil }
        let hasAlpha = hex.count == 8
        let rgb = hasAlpha ? number >> 8 : number
        red = Double((rgb >> 16) & 255) / 255; green = Double((rgb >> 8) & 255) / 255; blue = Double(rgb & 255) / 255
        alpha = hasAlpha ? Double(number & 255) / 255 : 1
    }
    var color: Color { Color(red: red, green: green, blue: blue, opacity: alpha) }
    var hex: String {
        let base = String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
        return alpha < 1 ? base + String(format: "%02X", Int((alpha * 255).rounded())) : base
    }
    var rgb: String {
        let components = "\(Int(red * 255)), \(Int(green * 255)), \(Int(blue * 255))"
        return alpha < 1 ? "rgba(\(components), \(String(format: "%.3f", alpha)))" : "rgb(\(components))"
    }
    var hsl: String {
        let maximum = max(red, green, blue), minimum = min(red, green, blue), delta = maximum - minimum
        let lightness = (maximum + minimum) / 2
        let saturation = delta == 0 ? 0 : delta / (1 - abs(2 * lightness - 1))
        var hue = 0.0
        if delta != 0 {
            if maximum == red { hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6) }
            else if maximum == green { hue = (blue - red) / delta + 2 }
            else { hue = (red - green) / delta + 4 }
            hue *= 60; if hue < 0 { hue += 360 }
        }
        let components = "\(Int(hue.rounded())), \(Int((saturation * 100).rounded()))%, \(Int((lightness * 100).rounded()))%"
        return alpha < 1 ? "hsla(\(components), \(String(format: "%.3f", alpha)))" : "hsl(\(components))"
    }
}
