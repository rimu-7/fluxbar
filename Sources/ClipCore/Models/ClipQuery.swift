import Foundation

public enum ClipType: String, CaseIterable, Identifiable, Sendable {
    case text, link, code, color, image, file
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }

    /// Classification runs once at capture/migration, never in a row's render path.
    public static func classify(_ content: String, supplied: String = "text", fileURL: String? = nil) -> ClipType {
        if fileURL != nil || supplied == "file" { return .file }
        if supplied == "image" { return .image }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: text), ["http", "https", "mailto", "ftp"].contains(url.scheme?.lowercased() ?? ""), !text.contains(where: \.isWhitespace) { return .link }
        if text.range(of: "^#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$", options: .regularExpression) != nil { return .color }
        if supplied == "code" || (text.contains("\n") && ["func ", "def ", "class ", "import ", "const ", "let ", "var ", "return ", "=>", "</", "SELECT ", "CREATE ", "{"].contains(where: text.contains)) { return .code }
        return .text
    }
}

public enum ClipSizeFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All Sizes", small = "< 10 KB", medium = "10 KB – 500 KB", large = "500 KB – 5 MB", huge = "> 5 MB"
    public var id: String { rawValue }
    public var range: (minimum: Int64?, maximum: Int64?) {
        switch self {
        case .all: return (nil, nil)
        case .small: return (nil, 10_000)
        case .medium: return (10_000, 500_000)
        case .large: return (500_000, 5_000_001)
        case .huge: return (5_000_001, nil)
        }
    }
}

public struct ClipQuery: Equatable, Sendable {
    public var pinned: Bool
    public var search: String
    public var type: ClipType?
    public var minimumBytes: Int64?
    public var maximumBytes: Int64?
    public init(pinned: Bool = false, search: String = "", type: ClipType? = nil, minimumBytes: Int64? = nil, maximumBytes: Int64? = nil) {
        self.pinned = pinned; self.search = search; self.type = type
        self.minimumBytes = minimumBytes; self.maximumBytes = maximumBytes
    }
}

public struct ClipAggregate: Sendable, Equatable {
    public let pinned: Bool
    public let type: String
    public let count: Int
    public let bytes: Int64
}

public enum ClipFormatting {
    private static let lock = NSLock()
    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter(); formatter.unitsStyle = .abbreviated; return formatter
    }()
    public static func relativeTime(_ date: Date) -> String {
        lock.lock(); defer { lock.unlock() }
        return relative.localizedString(for: date, relativeTo: Date())
    }
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()
    public static func bytes(_ value: Int64) -> String {
        lock.lock(); defer { lock.unlock() }
        return byteFormatter.string(fromByteCount: value)
    }
}
