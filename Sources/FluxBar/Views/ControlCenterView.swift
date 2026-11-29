import SwiftUI
import Combine
import AppKit
import ClipCore
import PowerCore
import NetCore

enum ControlSection: String, CaseIterable, Identifiable {
    case overview = "Overview", clipboard = "ClipBar", battery = "Battery", caffeine = "Caffeine"
    case network = "Network", modules = "Modules", system = "Appearance"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .battery: return "bolt.batteryblock.fill"
        case .caffeine: return "cup.and.saucer.fill"
        case .network: return "network"
        case .modules: return "slider.horizontal.3"
        case .system: return "paintbrush.pointed.fill"
        }
    }
    var tint: Color {
        switch self {
        case .overview, .system: return FluxPalette.crystal
        case .clipboard: return FluxPalette.clipboard
        case .battery: return FluxPalette.battery
        case .caffeine: return FluxPalette.caffeine
        case .network: return FluxPalette.network
        case .modules: return FluxPalette.code
        }
    }
    var subtitle: String {
        switch self {
        case .overview: return "A little clarity for everything your Mac is doing."
        case .clipboard: return "Find, organize, and keep the things you copy."
        case .battery: return "A healthier charge. A little more peace of mind."
        case .caffeine: return "Keep your Mac awake, on your terms."
        case .network: return "Your connection, in real time."
        case .modules: return "Choose what runs and how your history is kept."
        case .system: return "Make FluxBar feel at home on your Mac."
        }
    }
}

@MainActor
final class ControlNavigation: ObservableObject {
    static let shared = ControlNavigation()
    @Published var section: ControlSection? = .overview
}

struct ControlCenterView: View {
    @ObservedObject private var navigation = ControlNavigation.shared
    @ObservedObject private var updater = GitHubUpdater.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    private var section: ControlSection { navigation.section ?? .overview }
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 210)
            Rectangle().fill(Color.primary.opacity(0.07)).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                pageHeader
                Group {
                    switch section {
                    case .overview: FluxDashboard()
                    case .clipboard: PopoverRootView(viewModel: .shared)
                    case .battery: BatteryControlView()
                    case .caffeine: CaffeineControlView()
                    case .network: NetworkControlView()
                    case .modules: ModuleSettingsView()
                    case .system: SystemSettingsView()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.frame(maxWidth: 1180, maxHeight: .infinity).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(FluxGlassBackground())
        .frame(minWidth: 960, minHeight: 650)
        .tint(FluxPalette.crystal)
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                FluxIconBadge(symbol: "square.stack.3d.up.fill", tint: FluxPalette.crystal, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("FluxBar").font(.system(size: 18, weight: .semibold, design: .rounded))
                    Text("CONTROL CENTER").font(.system(size: 8.5, weight: .medium)).tracking(1.3).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 18).padding(.top, 23).padding(.bottom, 28)
            VStack(spacing: 5) {
                ForEach(ControlSection.allCases) { item in
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { navigation.section = item }
                    } label: {
                        HStack(spacing: 10) {
                            FluxIconBadge(symbol: item.icon, tint: item.tint, size: 28)
                            Text(item.rawValue).font(.system(size: 13, weight: section == item ? .semibold : .medium))
                            Spacer()
                            if section == item { Circle().fill(item.tint).frame(width: 5, height: 5) }
                        }.padding(.horizontal, 10).padding(.vertical, 7)
                            .background(section == item ? item.tint.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(section == item ? item.tint.opacity(0.14) : .clear))
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).accessibilityLabel(item.rawValue)
                        .accessibilityAddTraits(section == item ? .isSelected : [])
                }
            }.padding(.horizontal, 10)
            Spacer(minLength: 20)
            VStack(alignment: .leading, spacing: 9) {
                if case .available = updater.state {
                    Button { updater.checkForUpdates(userInitiated: true) } label: {
                        Label("Update available", systemImage: "arrow.down.circle.fill").font(.caption.weight(.medium))
                    }.buttonStyle(FluxActionStyle(tint: FluxPalette.crystal, prominent: true))
                }
                HStack {
                    Text("v\(updater.currentVersion)")
                    Spacer()
                    FluxMemoryBadge()
                }.font(.system(size: 10.5)).foregroundStyle(.secondary)
                Text("Small tools. A calmer Mac.").font(.system(size: 10)).foregroundStyle(.tertiary)
            }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                .padding(14)
        }.background {
            if reduceTransparency || contrast == .increased { Color(nsColor: .windowBackgroundColor) }
            else { VisualEffectView(material: .sidebar, blendingMode: .behindWindow, state: .active) }
        }
    }
    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(section.rawValue).font(.system(size: 25, weight: .semibold, design: .rounded))
                Text(section.subtitle).font(.system(size: 12)).foregroundStyle(FluxPalette.secondary(scheme))
            }
            Spacer(minLength: 8)
            if section == .overview { FluxPill(title: "All systems in view", tint: FluxPalette.battery, symbol: "circle.dotted") }
            else { FluxIconBadge(symbol: section.icon, tint: section.tint, size: 36) }
        }.padding(.horizontal, 26).padding(.top, 21).padding(.bottom, 22)
    }
}

struct FluxDashboard: View {
    var body: some View {
        ScrollView {
            FluxUniformGrid {
                DashboardNetworkCard()
                DashboardBatteryCard()
                DashboardCaffeineCard()
                DashboardClipboardCard()
            }
            HStack(spacing: 8) {
                Image(systemName: "menubar.rectangle").foregroundStyle(FluxPalette.crystal)
                Text("The menu bar keeps you in the loop. Everything is here when you need more control.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }.padding(.top, 18)
        }.padding(.horizontal, 26).padding(.bottom, 24)
    }
}

private struct DashboardNetworkCard: View {
    @StateObject private var telemetry = FluxTelemetry()
    @ObservedObject private var speed = SpeedMeterViewModel.shared
    @ObservedObject private var clips = ClipBarViewModel.shared
    var body: some View {
        FluxPanel(tint: FluxPalette.network, fillHeight: true) {
            VStack(alignment: .leading, spacing: 16) {
                FluxCardHeader(title: "Network", subtitle: speed.isSpeedMeterEnabled ? speed.interfaceInfo.displayName : "Monitoring is paused", symbol: "network", tint: FluxPalette.network) { ControlNavigation.shared.section = .network }
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Download", systemImage: "arrow.down").font(.caption).foregroundStyle(.secondary)
                        FluxRate(bytes: speed.currentSpeed.bytesInPerSec, useBits: clips.settings.networkUseBits)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Upload", systemImage: "arrow.up").font(.caption).foregroundStyle(.secondary)
                        FluxRate(bytes: speed.currentSpeed.bytesOutPerSec, useBits: clips.settings.networkUseBits)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.opacity(speed.isSpeedMeterEnabled ? 1 : 0.45)
                FluxSparkline(values: telemetry.samples.map { Double($0.bytesInPerSec) }).frame(minHeight: 46, maxHeight: .infinity)
                HStack {
                    Circle().fill(speed.isSpeedMeterEnabled && speed.interfaceInfo.isConnected ? FluxPalette.battery : .secondary).frame(width: 5, height: 5)
                    Text(speed.isSpeedMeterEnabled ? "Live network activity" : "Enable monitoring in Network").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Network overview")
    }
}

private struct DashboardBatteryCard: View {
    @ObservedObject private var battery = BatteryViewModel.shared
    var body: some View {
        FluxPanel(tint: FluxPalette.battery, fillHeight: true) {
            VStack(alignment: .leading, spacing: 16) {
                FluxCardHeader(title: "Battery", subtitle: battery.telemetry.isPluggedIn ? "Connected to power" : "Running on battery", symbol: "bolt.batteryblock.fill", tint: FluxPalette.battery) { ControlNavigation.shared.section = .battery }
                HStack(spacing: 16) {
                    ZStack {
                        FluxArc(fraction: Double(battery.telemetry.percentage) / 100, tint: battery.telemetry.isCharging ? FluxPalette.amber : FluxPalette.battery)
                        Text("\(battery.telemetry.percentage)%").font(.system(size: 27, weight: .semibold, design: .rounded)).fluxNumeric()
                    }.frame(width: 96, height: 96)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(battery.isLimiterEnabled ? "Charge cap is on" : "Charging normally").font(.system(size: 13, weight: .medium))
                        Text("\(Int(battery.telemetry.healthPercentage))% battery health").font(.caption).foregroundStyle(.secondary).fluxNumeric()
                        FluxPill(title: "Cap \(battery.chargeLimit)%", tint: FluxPalette.battery, symbol: "shield.lefthalf.filled")
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Slider(value: Binding(get: { Double(battery.chargeLimit) }, set: { battery.setChargeLimit(Int($0)) }), in: Double(battery.minimumLimit)...100, step: 1).tint(FluxPalette.battery)
                    Text("\(battery.chargeLimit)%").font(.caption.weight(.semibold)).fluxNumeric().frame(width: 35)
                }.disabled(battery.isAuthorizingHelper || battery.method == .unavailable)
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Battery overview")
    }
}

private struct DashboardCaffeineCard: View {
    @ObservedObject private var caffeine = CaffeineManager.shared
    @ObservedObject private var clips = ClipBarViewModel.shared
    var body: some View {
        FluxPanel(tint: FluxPalette.caffeine, fillHeight: true) {
            VStack(alignment: .leading, spacing: 16) {
                FluxCardHeader(title: "Caffeine", subtitle: caffeine.isActive ? "Your display stays awake" : "Ready when you are", symbol: "cup.and.saucer.fill", tint: FluxPalette.caffeine) { ControlNavigation.shared.section = .caffeine }
                HStack(spacing: 18) {
                    CaffeineDial(size: 88)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(caffeine.isActive ? "A little more focus." : "Make room to focus.").font(.system(size: 14, weight: .medium))
                        Toggle("Keep awake", isOn: $caffeine.isActive).toggleStyle(.switch).tint(FluxPalette.caffeine)
                            .disabled(!clips.settings.isCaffeineEnabled).font(.caption)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Button(minutes == 60 ? "1 hour" : "\(minutes) min") { setDuration(minutes) }
                            .buttonStyle(FluxActionStyle(tint: FluxPalette.caffeine, prominent: clips.settings.caffeineMinutes == minutes))
                    }
                    Spacer(minLength: 0)
                }
                Text("Presets apply to your next session.").font(.caption2).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Caffeine overview")
    }
    private func setDuration(_ minutes: Int) { var settings = clips.settings; settings.caffeineMinutes = minutes; clips.updateSettings(settings) }
}

private struct DashboardClipboardCard: View {
    @ObservedObject private var clips = ClipBarViewModel.shared
    var body: some View {
        FluxPanel(tint: FluxPalette.clipboard, fillHeight: true) {
            VStack(alignment: .leading, spacing: 16) {
                FluxCardHeader(title: "ClipBar", subtitle: "A home for what you copy", symbol: "doc.on.clipboard.fill", tint: FluxPalette.clipboard) { ControlNavigation.shared.section = .clipboard }
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("\(clips.databaseStats?.totalClips ?? 0)").font(.system(size: 32, weight: .semibold, design: .rounded)).fluxNumeric()
                    Text("saved clips").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                }
                ClipStorageBar(aggregates: clips.aggregates).frame(height: 7)
                HStack {
                    Label("\(clips.databaseStats?.pinnedClips ?? 0) pinned", systemImage: "pin.fill")
                    Spacer()
                    Text(clips.databaseStats?.formattedFileSize ?? "0 B").fluxNumeric()
                }.font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    ForEach([ClipType.text, .link, .image], id: \.self) { type in
                        HStack(spacing: 4) { Circle().fill(type.tint).frame(width: 5, height: 5); Text(type.title) }
                    }
                }.font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button { ControlNavigation.shared.section = .clipboard } label: { Label("Open ClipBar", systemImage: "arrow.up.right") }
                    .buttonStyle(FluxActionStyle(tint: FluxPalette.clipboard, prominent: true))
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("ClipBar overview")
    }
}

struct ClipStorageBar: View {
    let aggregates: [ClipAggregate]
    var body: some View {
        GeometryReader { geometry in
            let total = max(1, aggregates.reduce(Int64(0)) { $0 + $1.bytes })
            HStack(spacing: 2) {
                ForEach(ClipType.allCases) { type in
                    let bytes = aggregates.filter { $0.type == type.rawValue }.reduce(Int64(0)) { $0 + $1.bytes }
                    if bytes > 0 { Rectangle().fill(type.tint).frame(width: max(1, geometry.size.width * Double(bytes) / Double(total) - 2)) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.06)).clipShape(Capsule())
        }.accessibilityLabel("Clipboard storage by content type")
    }
}
