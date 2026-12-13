import SwiftUI
import AppKit
import ClipCore
import NetCore
import PowerCore

public enum FluxBarTab: String, CaseIterable, Identifiable, Sendable {
    case clipboard = "Clipboard", battery = "Battery", speedMeter = "Speed", caffeine = "Caffeine"
    public var id: String { rawValue }
    public var iconName: String {
        switch self { case .clipboard: return "doc.on.doc"; case .battery: return "battery.75"; case .speedMeter: return "network"; case .caffeine: return "cup.and.saucer" }
    }
    public var accentColor: Color {
        switch self { case .clipboard: return FluxPalette.clipboard; case .battery: return FluxPalette.battery; case .speedMeter: return FluxPalette.network; case .caffeine: return FluxPalette.caffeine }
    }
}
public typealias NotchKitTab = FluxBarTab

/// Glanceable status and instant actions. All configuration lives in the app window.
public struct FluxBarMainPopoverView: View {
    @ObservedObject var clipVM: ClipBarViewModel
    @ObservedObject var speedVM: SpeedMeterViewModel
    @ObservedObject var batteryVM: BatteryViewModel
    @ObservedObject var statusManager: StatusBarManager
    @ObservedObject private var caffeine = CaffeineManager.shared
    @ObservedObject private var updater = GitHubUpdater.shared
    @StateObject private var telemetry = FluxTelemetry()
    @StateObject private var history = MenuBarClipboardViewModel()
    @State private var pinned = false
    @State private var expanded = false
    var maximumHeight: CGFloat = 740

    public var body: some View {
        VStack(spacing: 13) {
            header
            if !expanded {
                FluxUniformGrid(spacing: 10) {
                    networkTile
                    batteryTile
                    caffeineTile
                    clipboardTile
                }
            }
            quickFeed
            Button { expanded.toggle() } label: {
                HStack {
                    Text(expanded ? "Show less" : "Show all clips")
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }.font(.caption.weight(.medium))
            }.buttonStyle(FluxActionStyle(tint: FluxPalette.clipboard))
            .help(expanded ? "Return to the status overview" : "Browse clipboard history in this menu")
        }.padding(14)
            .frame(width: 360, height: expanded ? min(740, maximumHeight) : nil)
            .background(FluxGlassBackground()).tint(FluxPalette.crystal)
            .task(id: HistoryMode(pinned: pinned, expanded: expanded)) { await refreshHistory() }
            .onReceive(NotificationCenter.default.publisher(for: .clipSuiteDidRecordClip)) { _ in
                Task { await refreshHistory() }
            }
            .onDisappear { history.cancel() }
    }
    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill").foregroundStyle(FluxPalette.crystal).symbolRenderingMode(.hierarchical)
            Text("FluxBar").font(.system(size: 14, weight: .semibold, design: .rounded))
            Spacer(minLength: 0)
            if case .available = updater.state {
                Button { ControlCenterController.shared.show(section: .system) } label: { Image(systemName: "arrow.down.circle.fill").foregroundStyle(FluxPalette.crystal) }.buttonStyle(.plain).help("Update available")
            }
            Button { ControlCenterController.shared.show() } label: { Label("Control Center", systemImage: "macwindow").font(.system(size: 10.5, weight: .semibold)) }
                .buttonStyle(FluxActionStyle()).keyboardShortcut("o", modifiers: .command)
            Button { statusManager.closePopover() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary) }.buttonStyle(.plain).help("Close overview").accessibilityLabel("Close overview")
        }
    }
    private var networkTile: some View {
        FluxPanel(tint: FluxPalette.network, padding: 12, fillHeight: true) {
            VStack(alignment: .leading, spacing: 8) {
                tileHeader("Network", "network", FluxPalette.network, section: .network)
                if speedVM.isSpeedMeterEnabled {
                    FluxRate(bytes: speedVM.currentSpeed.bytesInPerSec, useBits: clipVM.settings.networkUseBits, size: 20)
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up").foregroundStyle(FluxPalette.network)
                        FluxRate(bytes: speedVM.currentSpeed.bytesOutPerSec, useBits: clipVM.settings.networkUseBits, size: 12)
                    }
                } else { Text("Paused").font(.system(size: 19, weight: .medium)).foregroundStyle(.secondary) }
                FluxSparkline(values: telemetry.samples.map { Double($0.bytesInPerSec) }).frame(height: 20)
            }.frame(maxWidth: .infinity, minHeight: 91, alignment: .topLeading)
        }
    }
    private var batteryTile: some View {
        FluxPanel(tint: FluxPalette.battery, padding: 12, fillHeight: true) {
            VStack(alignment: .leading, spacing: 9) {
                tileHeader("Battery", "battery.75", FluxPalette.battery, section: .battery)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(batteryVM.telemetry.percentage)%").font(.system(size: 22, weight: .semibold, design: .rounded)).fluxNumeric()
                    Spacer(minLength: 0)
                    Text("Cap \(batteryVM.chargeLimit)%").font(.system(size: 9)).foregroundStyle(.secondary).fluxNumeric()
                }
                ProgressView(value: Double(batteryVM.telemetry.percentage), total: 100).tint(batteryVM.telemetry.isCharging ? FluxPalette.amber : FluxPalette.battery)
                Button(batteryVM.isLimiterEnabled ? "Top up" : "Resume cap") { batteryVM.setLimiterEnabled(!batteryVM.isLimiterEnabled) }
                    .buttonStyle(.borderless).font(.system(size: 10, weight: .medium)).foregroundStyle(FluxPalette.battery).disabled(batteryVM.isAuthorizingHelper || batteryVM.method == .unavailable)
            }.frame(maxWidth: .infinity, minHeight: 91, alignment: .topLeading)
        }
    }
    private var caffeineTile: some View {
        FluxPanel(tint: FluxPalette.caffeine, padding: 12, fillHeight: true) {
            VStack(alignment: .leading, spacing: 9) {
                tileHeader("Caffeine", "cup.and.saucer.fill", FluxPalette.caffeine, section: .caffeine)
                Text(caffeine.isActive ? "Keeping awake" : "Ready to focus").font(.system(size: 12, weight: .medium))
                if caffeine.isActive, let end = caffeine.endsAt {
                    Text(end, style: .timer).font(.caption).foregroundStyle(FluxPalette.caffeine).fluxNumeric()
                } else { Text(caffeine.isActive ? "Unlimited session" : "Display sleeps normally").font(.system(size: 9.5)).foregroundStyle(.secondary) }
                Toggle("Keep awake", isOn: $caffeine.isActive).font(.system(size: 10)).toggleStyle(.switch).controlSize(.mini).tint(FluxPalette.caffeine).disabled(!clipVM.settings.isCaffeineEnabled)
            }.frame(maxWidth: .infinity, minHeight: 83, alignment: .topLeading)
        }
    }
    private var clipboardTile: some View {
        FluxPanel(tint: FluxPalette.clipboard, padding: 12, fillHeight: true) {
            VStack(alignment: .leading, spacing: 9) {
                tileHeader("ClipBar", "doc.on.clipboard.fill", FluxPalette.clipboard, section: .clipboard)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(clipVM.databaseStats?.totalClips ?? 0)").font(.system(size: 22, weight: .semibold, design: .rounded)).fluxNumeric()
                    Text("clips").font(.caption).foregroundStyle(.secondary)
                }
                Text(clipVM.databaseStats?.formattedFileSize ?? "0 B").font(.caption).foregroundStyle(.secondary).fluxNumeric()
                ClipStorageBar(aggregates: clipVM.aggregates).frame(height: 4)
            }.frame(maxWidth: .infinity, minHeight: 83, alignment: .topLeading)
        }
    }
    private var quickFeed: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(expanded ? "Clipboard history" : "Quick clipboard").font(.system(size: 11, weight: .semibold))
                Spacer()
                if clipVM.copiedClipId != nil { Label("Copied", systemImage: "checkmark").font(.system(size: 10)).foregroundStyle(FluxPalette.battery) }
                Button { pinned.toggle() } label: { Label(pinned ? "Pinned" : "Recent", systemImage: pinned ? "pin.fill" : "clock").font(.system(size: 10)) }
                    .buttonStyle(.plain).padding(.horizontal, 8).padding(.vertical, 5).fluxGlass(tint: pinned ? FluxPalette.amber : nil, radius: 12, interactive: true)
            }.padding(.bottom, 2)
            if expanded {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        historyRows
                        if history.hasMorePages && history.errorMessage == nil {
                            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 8)
                        } else if !history.clips.isEmpty && !history.isLoading && history.errorMessage == nil {
                            Text("End of history").font(.system(size: 10)).foregroundStyle(.secondary).padding(.vertical, 8)
                        }
                    }.padding(.trailing, 6)
                }
                .frame(maxHeight: .infinity)
                .id(pinned)
                .accessibilityLabel(pinned ? "Pinned clipboard history" : "Recent clipboard history")
            } else {
                historyRows
            }
        }
    }

    @ViewBuilder private var historyRows: some View {
        if history.clips.isEmpty && history.errorMessage == nil {
            Text(history.isLoading ? "Loading clipboard…" : (pinned ? "Pin clips in ClipBar to keep them here." : "Copy something to begin your history."))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 65, alignment: .center)
        }
        ForEach(expanded ? history.clips : Array(history.clips.prefix(5)), id: \.stableId) { clip in
            Button { clipVM.copyClip(clip) } label: {
                HStack(spacing: 8) {
                    FluxIconBadge(symbol: (ClipType(rawValue: clip.formatType) ?? .text).symbol, tint: (ClipType(rawValue: clip.formatType) ?? .text).tint, size: 23)
                    Text(clip.previewText.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 11)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if clipVM.copiedClipId == clip.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(FluxPalette.battery) }
                    else { Text(ClipFormatting.bytes(clip.byteSize)).font(.system(size: 9)).foregroundStyle(.secondary).fluxNumeric() }
                }.padding(.vertical, 4).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Copy clip")
                .onAppear {
                    if expanded && clip.stableId == history.clips.last?.stableId {
                        Task { await history.loadMore() }
                    }
                }
        }
        if history.errorMessage != nil {
            VStack(spacing: 5) {
                Text("Couldn’t load clipboard history.").font(.caption).foregroundStyle(.secondary)
                Button("Try again") {
                    Task {
                        if history.clips.isEmpty || !history.hasMorePages { await refreshHistory() }
                        else { await history.loadMore() }
                    }
                }.buttonStyle(.borderless).font(.caption)
            }.frame(maxWidth: .infinity).padding(.vertical, 8)
        }
    }
    private func tileHeader(_ title: String, _ symbol: String, _ tint: Color, section: ControlSection) -> some View {
        Button { ControlCenterController.shared.show(section: section) } label: {
            HStack(spacing: 5) { Image(systemName: symbol).foregroundStyle(tint); Text(title).foregroundStyle(.secondary); Spacer(minLength: 0); Image(systemName: "arrow.up.right").font(.system(size: 8)).foregroundStyle(.tertiary) }.font(.system(size: 10, weight: .medium))
        }.buttonStyle(.plain).help("Open \(title) controls")
    }
    private func refreshHistory() async {
        await history.refresh(pinned: pinned, expanded: expanded)
    }

    private struct HistoryMode: Equatable {
        let pinned: Bool
        let expanded: Bool
    }
}
public typealias NotchKitMainPopoverView = FluxBarMainPopoverView
