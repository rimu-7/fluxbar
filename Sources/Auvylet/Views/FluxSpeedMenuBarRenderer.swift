import AppKit
import Foundation

/// A template image gives macOS control of light/dark menu-bar contrast.
public enum FluxSpeedMenuBarRenderer {
    public static let canvasSize = NSSize(width: 72, height: 22)
    public struct FormattedSpeedState: Equatable, Sendable {
        public let uploadValue: String
        public let uploadUnit: String
        public let isUploadDimmed: Bool
        public let downloadValue: String
        public let downloadUnit: String
        public let isDownloadDimmed: Bool
        public init(uploadValue: String, uploadUnit: String, isUploadDimmed: Bool,
                    downloadValue: String, downloadUnit: String, isDownloadDimmed: Bool) {
            self.uploadValue = uploadValue; self.uploadUnit = uploadUnit; self.isUploadDimmed = isUploadDimmed
            self.downloadValue = downloadValue; self.downloadUnit = downloadUnit; self.isDownloadDimmed = isDownloadDimmed
        }
    }
    public static func format(uploadBytes: Double, downloadBytes: Double, useBits: Bool = false) -> FormattedSpeedState {
        let up = formatRate(uploadBytes, useBits: useBits)
        let down = formatRate(downloadBytes, useBits: useBits)
        return FormattedSpeedState(uploadValue: up.value, uploadUnit: up.unit, isUploadDimmed: up.isDimmed,
            downloadValue: down.value, downloadUnit: down.unit, isDownloadDimmed: down.isDimmed)
    }
    public static func formatRate(_ bytesPerSec: Double, useBits: Bool = false) -> (value: String, unit: String, isDimmed: Bool) {
        let base = useBits ? 1000.0 : 1024.0
        let units = useBits ? ["Kb/s", "Mb/s", "Gb/s", "Tb/s"] : ["KB/s", "MB/s", "GB/s", "TB/s"]
        guard bytesPerSec.isFinite, bytesPerSec > 0 else { return ("0.0", units[0], true) }
        var value = bytesPerSec / base * (useBits ? 8 : 1)
        var index = 0
        while (value * 10).rounded() >= 10_000 && index < units.count - 1 { value /= base; index += 1 }
        let rounded = (min(value, 999.9) * 10).rounded() / 10
        return (String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rounded), units[index], rounded == 0)
    }
    public static func renderImage(for state: FormattedSpeedState) -> NSImage {
        let image = NSImage(size: canvasSize, flipped: true) { _ in
            renderRow(arrow: "↑", value: state.uploadValue, unit: state.uploadUnit, isDimmed: state.isUploadDimmed, y: 1)
            renderRow(arrow: "↓", value: state.downloadValue, unit: state.downloadUnit, isDimmed: state.isDownloadDimmed, y: 11)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Upload \(state.uploadValue) \(state.uploadUnit), download \(state.downloadValue) \(state.downloadUnit)"
        return image
    }
    private static func renderRow(arrow: String, value: String, unit: String, isDimmed: Bool, y: CGFloat) {
        let color = NSColor.black.withAlphaComponent(isDimmed ? 0.60 : 1)
        func draw(_ text: String, x: CGFloat, width: CGFloat, font: NSFont, alignment: NSTextAlignment) {
            let style = NSMutableParagraphStyle(); style.alignment = alignment
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
            let height = (text as NSString).size(withAttributes: attributes).height
            (text as NSString).draw(in: NSRect(x: x, y: y + (10 - height) / 2, width: width, height: height), withAttributes: attributes)
        }
        draw(arrow, x: 0, width: 10, font: .systemFont(ofSize: 9, weight: .semibold), alignment: .center)
        draw(value, x: 10, width: 32, font: .monospacedDigitSystemFont(ofSize: 9, weight: .medium), alignment: .right)
        draw(unit, x: 45, width: 27, font: .systemFont(ofSize: 8.5, weight: .medium), alignment: .left)
    }
}
