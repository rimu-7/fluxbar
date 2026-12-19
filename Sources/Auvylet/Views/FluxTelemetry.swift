import SwiftUI
import Combine
import NetCore
import ClipCore

/// Small, view-owned history. It observes existing telemetry and never starts a monitor.
@MainActor
final class FluxTelemetry: ObservableObject {
    @Published private(set) var samples: [NetworkSpeed] = []
    private var subscription: AnyCancellable?
    init() {
        subscription = SpeedMeterViewModel.shared.$currentSpeed.sink { [weak self] speed in
            guard let self, self.samples.last?.timestamp != speed.timestamp else { return }
            self.samples.append(speed)
            if self.samples.count > 48 { self.samples.removeFirst(self.samples.count - 48) }
        }
    }
}

/// Keep the five-second badge update out of the window's observation graph.
struct FluxMemoryBadge: View {
    @State private var bytes: Int64 = 0
    var body: some View {
        Label(ClipCore.ClipFormatting.bytes(bytes), systemImage: "memorychip").monospacedDigit()
            .help("Current physical memory footprint, including compressed memory")
            .task {
                while !Task.isCancelled {
                    bytes = Self.footprint()
                    do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
                }
            }
    }
    static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}

struct FluxSparkline: View {
    let values: [Double]
    var tint: Color = FluxPalette.network
    var body: some View {
        GeometryReader { geometry in
            let points = vertices(in: geometry.size)
            if points.count > 1 {
                Path { path in
                    path.move(to: CGPoint(x: points[0].x, y: geometry.size.height))
                    points.forEach { path.addLine(to: $0) }
                    path.addLine(to: CGPoint(x: points.last!.x, y: geometry.size.height)); path.closeSubpath()
                }.fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.015)], startPoint: .top, endPoint: .bottom))
                Path { path in path.addLines(points) }.stroke(tint, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            } else {
                Rectangle().fill(tint.opacity(0.16)).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }.accessibilityLabel("Recent network activity").accessibilityValue("\(values.count) live samples")
    }
    private func vertices(in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let maximum = max(values.max() ?? 0, 1024)
        return values.enumerated().map { index, value in
            CGPoint(x: size.width * Double(index) / Double(values.count - 1), y: size.height - 3 - (size.height - 6) * min(1, max(0, value / maximum)))
        }
    }
}

struct FluxRate: View {
    @Environment(\.colorScheme) private var scheme
    let bytes: UInt64
    var useBits = false
    var size: CGFloat = 28
    var tint: Color = FluxPalette.network
    var body: some View {
        let rate = FluxSpeedMenuBarRenderer.formatRate(Double(bytes), useBits: useBits)
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(rate.value).font(.system(size: size, weight: .semibold, design: .rounded)).fluxNumeric()
            Text(rate.unit).font(.system(size: size < 22 ? 10 : 12, weight: .medium)).foregroundStyle(.secondary)
        }.foregroundStyle(FluxPalette.ink(tint, scheme: scheme)).lineLimit(1).minimumScaleFactor(0.75)
    }
}

struct FluxArc: View {
    let fraction: Double
    let tint: Color
    var lineWidth: CGFloat = 9
    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75).stroke(tint.opacity(0.12), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            Circle().trim(from: 0, to: min(1, max(0, fraction)) * 0.75)
                .stroke(tint.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }.rotationEffect(.degrees(135)).padding(lineWidth / 2).accessibilityHidden(true)
    }
}
