import SwiftUI
import ClipCore

public struct ClipRowView: View {
    public let item: ClipListSummary
    public let isSelected: Bool
    public let quickIndex: Int?
    public let isCopied: Bool
    public let onSelect: () -> Void
    public let onCopy: () -> Void
    public let onTogglePin: () -> Void
    public let onDelete: () -> Void
    var selectionMode = false
    var isChecked = false
    var onCheck: (() -> Void)?
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme
    private var type: ClipType { ClipType(rawValue: item.formatType) ?? .text }
    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let onCheck {
                Button(action: onCheck) { Image(systemName: isChecked ? "checkmark.circle.fill" : "circle").font(.system(size: 16)).foregroundStyle(isChecked ? FluxPalette.crystal : .secondary) }
                    .buttonStyle(.plain).opacity(hovered || selectionMode || isChecked ? 1 : 0)
                    .frame(width: 18, height: 32).accessibilityLabel(isChecked ? "Deselect clip" : "Select clip")
            }
            if let filename = item.thumbnailFilename { ClipThumbnail(filename: filename).frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 9)) }
            else { FluxIconBadge(symbol: type.symbol, tint: type.tint, size: 32) }
            VStack(alignment: .leading, spacing: 8) {
                Text(item.previewText).font(item.isCodeSnippet ? .system(size: 11.5, design: .monospaced) : .system(size: 12.5))
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 7) {
                    Text(type.title).font(.system(size: 9, weight: .medium)).foregroundStyle(FluxPalette.ink(type.tint, scheme: scheme))
                    Text(ClipFormatting.bytes(item.byteSize)).font(.system(size: 9.5, design: .monospaced)).fluxNumeric()
                        .padding(.horizontal, 5).padding(.vertical, 2).background(.primary.opacity(0.045), in: Capsule())
                    Spacer(minLength: 0)
                    Text(item.relativeTimeText).font(.system(size: 9.5)).lineLimit(1)
                }.foregroundStyle(.secondary)
            }.contentShape(Rectangle()).onTapGesture(perform: onSelect)
            VStack(spacing: 8) {
                if item.isPinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(FluxPalette.amber) }
                if hovered || isSelected {
                    HStack(spacing: 7) {
                        Button(action: onCopy) { Image(systemName: isCopied ? "checkmark" : "doc.on.doc") }.help("Copy clip")
                        Button(action: onTogglePin) { Image(systemName: item.isPinned ? "pin.slash" : "pin") }.help(item.isPinned ? "Unpin clip" : "Pin clip")
                        Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }.help("Delete clip")
                    }.font(.system(size: 10)).buttonStyle(.borderless)
                } else if let quickIndex { Text("⌘\(quickIndex)").font(.system(size: 9)).foregroundStyle(.tertiary) }
            }.frame(width: 58, alignment: .trailing)
        }.padding(.horizontal, 11).padding(.vertical, 12)
            .background(isSelected ? FluxPalette.crystal.opacity(0.085) : hovered ? Color.primary.opacity(0.035) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isSelected ? FluxPalette.crystal.opacity(0.23) : .clear))
            .onHover { hovered = $0 }
            .accessibilityAction(named: Text("Copy clip"), onCopy)
            .accessibilityAction(named: Text(item.isPinned ? "Unpin clip" : "Pin clip"), onTogglePin)
            .contextMenu {
                Button("Copy", action: onCopy)
                Button(item.isPinned ? "Unpin" : "Pin", action: onTogglePin)
                Button("Delete", role: .destructive, action: onDelete)
            }
    }
}

struct ClipThumbnail: View {
    let filename: String
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Image(systemName: "photo").foregroundStyle(FluxPalette.image) }
        }.clipped().task(id: filename) { image = await ThumbnailCache.shared.load(filename) }
    }
}

final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "com.fluxbar.thumbnails", qos: .utility)
    init() { cache.countLimit = 100; cache.totalCostLimit = 2_000_000 }
    func clear() { cache.removeAllObjects() }
    func load(_ filename: String) async -> NSImage? {
        if let image = cache.object(forKey: filename as NSString) { return image }
        return await withCheckedContinuation { continuation in
            queue.async {
                let image = ThumbnailService.loadThumbnail(filename: filename)
                if let image { self.cache.setObject(image, forKey: filename as NSString, cost: 80 * 80 * 4) }
                continuation.resume(returning: image)
            }
        }
    }
}
