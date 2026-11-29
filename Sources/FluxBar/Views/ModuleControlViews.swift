import SwiftUI
import ClipCore
import NetCore
import PowerCore

struct BatteryControlView: View {
    @ObservedObject private var battery = BatteryViewModel.shared
    private var tint: Color { battery.telemetry.isCharging ? FluxPalette.amber : FluxPalette.battery }
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                FluxPanel(tint: tint) {
                    HStack(spacing: 30) {
                        ZStack {
                            FluxArc(fraction: Double(battery.telemetry.percentage) / 100, tint: tint, lineWidth: 12)
                            VStack(spacing: 4) {
                                Text("\(battery.telemetry.percentage)%").font(.system(size: 38, weight: .semibold, design: .rounded)).fluxNumeric()
                                Text("CHARGE").font(.system(size: 9, weight: .medium)).tracking(1).foregroundStyle(.secondary)
                            }
                        }.frame(width: 170, height: 170)
                        VStack(alignment: .leading, spacing: 13) {
                            FluxPill(title: battery.isBypassActive ? "Holding at your cap" : battery.telemetry.chargingState.rawValue, tint: tint, symbol: "bolt.fill")
                            Text(battery.telemetry.isPluggedIn ? "Power, with a little balance." : "Ready for the day ahead.")
                                .font(.system(size: 22, weight: .medium, design: .rounded))
                            Text(battery.telemetry.isPluggedIn ? "Your Mac is connected to a power adapter." : "Your Mac is running on its internal battery.").font(.callout).foregroundStyle(.secondary)
                            HStack(spacing: 20) {
                                batteryFact("Health", "\(Int(battery.telemetry.healthPercentage))%")
                                batteryFact("Cycles", "\(battery.telemetry.cycleCount)")
                                batteryFact("Temperature", String(format: "%.1f°", battery.telemetry.temperature))
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(.vertical, 8)
                }
                FluxPanel(tint: FluxPalette.battery) {
                    VStack(alignment: .leading, spacing: 16) {
                        FluxCardHeader(title: "Charge limit", subtitle: "Spend less time sitting at a full charge.", symbol: "battery.75", tint: FluxPalette.battery)
                        FluxSettingsRow("Protect with a charge cap", subtitle: battery.method == .unavailable ? "Charge controls are not supported by this Mac." : "The limit continues working when FluxBar is closed.") {
                            Toggle("Charge cap", isOn: Binding(get: { battery.isLimiterEnabled }, set: battery.setLimiterEnabled)).labelsHidden().toggleStyle(.switch).tint(FluxPalette.battery)
                        }
                        HStack(alignment: .firstTextBaseline) {
                            Text("Target charge").font(.callout)
                            Spacer()
                            Text("\(battery.chargeLimit)%").font(.system(size: 28, weight: .semibold, design: .rounded)).foregroundStyle(FluxPalette.battery).fluxNumeric()
                        }
                        Slider(value: Binding(get: { Double(battery.chargeLimit) }, set: { battery.setChargeLimit(Int($0)) }), in: Double(battery.minimumLimit)...100, step: 1)
                            .tint(FluxPalette.battery).accessibilityLabel("Battery charge cap")
                        FluxGlassGroup {
                            HStack(spacing: 8) {
                                ForEach(battery.availablePresets, id: \.self) { value in
                                    Button("\(value)%") { battery.setChargeLimit(value) }
                                        .buttonStyle(FluxActionStyle(tint: FluxPalette.battery, prominent: battery.chargeLimit == value))
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        Divider().opacity(0.4)
                        HStack(spacing: 10) {
                            Button { battery.setLimiterEnabled(false) } label: { Label("Top up to 100%", systemImage: "battery.100.bolt") }
                                .buttonStyle(FluxActionStyle(tint: FluxPalette.amber))
                            Button("Resume charge cap") { battery.setLimiterEnabled(true) }.buttonStyle(FluxActionStyle(tint: FluxPalette.battery, prominent: true))
                            Spacer()
                        }
                        Text("Top up turns the cap off until you resume it. To discharge, unplug your power adapter.").font(.caption).foregroundStyle(.secondary)
                    }.disabled(battery.isAuthorizingHelper || battery.method == .unavailable)
                }
                FluxUniformGrid(spacing: 18) {
                    FluxPanel(tint: tint, fillHeight: true) {
                        VStack(alignment: .leading, spacing: 15) {
                            FluxCardHeader(title: "Power details", subtitle: "Live readings from your Mac", symbol: "bolt.circle.fill", tint: tint)
                            LabeledContent("Source", value: battery.telemetry.powerSource)
                            LabeledContent("Power", value: String(format: "%.1f W", battery.telemetry.wattage))
                            LabeledContent("Voltage", value: String(format: "%.2f V", Double(battery.telemetry.voltage) / 1000))
                            if let minutes = battery.telemetry.timeRemainingMinutes { LabeledContent("Time remaining", value: "\(minutes) min") }
                        }.font(.callout).fluxNumeric()
                    }
                    FluxPanel(tint: FluxPalette.battery, fillHeight: true) {
                        VStack(alignment: .leading, spacing: 13) {
                            FluxCardHeader(title: "Battery controls", subtitle: battery.method == .macOS ? "Managed by macOS" : "Charge-limit helper", symbol: "checkmark.shield.fill", tint: FluxPalette.battery)
                            if battery.method == .helper {
                                Button(battery.isHelperInstalled ? "Repair / update controls…" : "Set up battery controls…", action: battery.authorizeHelper)
                                    .buttonStyle(FluxActionStyle(tint: FluxPalette.battery, prominent: true))
                                if battery.isHelperInstalled { Button("Remove battery helper…", action: battery.uninstallHelper).buttonStyle(FluxActionStyle(tint: .red)) }
                            } else { Text(battery.method == .macOS ? "This Mac uses its native charge limit. No helper is needed." : "This hardware and macOS combination does not expose supported charge controls.").font(.caption).foregroundStyle(.secondary) }
                            if battery.isAuthorizingHelper { ProgressView().controlSize(.small) }
                            if let message = battery.statusMessage { Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                        }.disabled(battery.isAuthorizingHelper)
                    }
                }
            }.padding(.horizontal, 26).padding(.bottom, 26)
        }
    }
    private func batteryFact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(value).font(.system(size: 17, weight: .semibold)).fluxNumeric(); Text(label).font(.caption).foregroundStyle(.secondary) }
    }
}

struct NetworkControlView: View {
    @StateObject private var telemetry = FluxTelemetry()
    @ObservedObject private var clips = ClipBarViewModel.shared
    @ObservedObject private var speed = SpeedMeterViewModel.shared
    @State private var confirmReset = false
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                FluxPanel(tint: FluxPalette.network) {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack {
                            FluxCardHeader(title: "Live throughput", subtitle: speed.interfaceInfo.displayName, symbol: "network", tint: FluxPalette.network)
                            FluxPill(title: !speed.isSpeedMeterEnabled ? "Paused" : speed.interfaceInfo.isConnected ? "Connected" : "Offline", tint: speed.isSpeedMeterEnabled && speed.interfaceInfo.isConnected ? FluxPalette.battery : FluxPalette.amber, symbol: "circle.fill")
                        }
                        HStack(spacing: 24) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Download", systemImage: "arrow.down.circle.fill").font(.callout).foregroundStyle(FluxPalette.network)
                                FluxRate(bytes: speed.currentSpeed.bytesInPerSec, useBits: clips.settings.networkUseBits, size: 40)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Upload", systemImage: "arrow.up.circle.fill").font(.callout).foregroundStyle(FluxPalette.crystal)
                                FluxRate(bytes: speed.currentSpeed.bytesOutPerSec, useBits: clips.settings.networkUseBits, size: 40, tint: FluxPalette.crystal)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.opacity(speed.isSpeedMeterEnabled ? 1 : 0.4)
                        FluxSparkline(values: telemetry.samples.map { Double($0.bytesInPerSec) }).frame(height: 100)
                        HStack {
                            Text("RECENT ACTIVITY").font(.system(size: 9, weight: .medium)).tracking(0.7)
                            Spacer()
                            Text("\(telemetry.samples.count) live sample\(telemetry.samples.count == 1 ? "" : "s")").fluxNumeric()
                        }.font(.caption2).foregroundStyle(.secondary)
                        if let error = speed.samplingError { Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(FluxPalette.amber) }
                    }
                }
                FluxUniformGrid(columns: 3, spacing: 14) {
                    usageCard("Today", speed.todayUsage, symbol: "sun.max.fill")
                    usageCard("This month", speed.monthUsage, symbol: "calendar")
                    usageCard("This session", speed.sessionUsage, symbol: "clock.fill")
                }
                FluxPanel(tint: FluxPalette.network) {
                    VStack(alignment: .leading, spacing: 10) {
                        FluxCardHeader(title: "Monitor preferences", subtitle: "Keep the details at your own pace.", symbol: "slider.horizontal.3", tint: FluxPalette.network)
                        FluxSettingsRow("Network monitoring", subtitle: "When paused, the configured menu bar item shows Off.") {
                            Toggle("Network monitoring", isOn: fluxSetting(\.isSpeedMeterEnabled)).labelsHidden().toggleStyle(.switch).tint(FluxPalette.network)
                        }
                        Divider().opacity(0.4)
                        FluxSettingsRow("Show network speed in the menu bar") { Toggle("Network menu bar item", isOn: fluxSetting(\.showNetworkModule)).labelsHidden().toggleStyle(.switch).tint(FluxPalette.network) }
                        FluxSettingsRow("Refresh interval") {
                            Picker("Refresh interval", selection: fluxSetting(\.networkRefreshSeconds)) {
                                Text("1s").tag(1.0); Text("2s").tag(2.0); Text("5s").tag(5.0); Text("10s").tag(10.0)
                            }.pickerStyle(.segmented).frame(width: 200)
                        }
                        FluxSettingsRow("Speed units") {
                            Picker("Speed units", selection: fluxSetting(\.networkUseBits)) { Text("Bytes / s").tag(false); Text("Bits / s").tag(true) }.pickerStyle(.segmented).frame(width: 200)
                        }
                        Divider().opacity(0.4)
                        Button("Reset usage history…") { confirmReset = true }.buttonStyle(FluxActionStyle(tint: .red))
                    }
                }
            }.padding(.horizontal, 26).padding(.bottom, 26)
        }.confirmationDialog("Reset all bandwidth usage statistics?", isPresented: $confirmReset) { Button("Reset all usage", role: .destructive, action: speed.resetAllUsage) }
    }
    private func usageCard(_ label: String, _ usage: BandwidthUsage, symbol: String) -> some View {
        FluxPanel(tint: FluxPalette.network, padding: 16, fillHeight: true) {
            VStack(alignment: .leading, spacing: 12) {
                Label(label, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
                Text(usage.formattedTotal).font(.system(size: 21, weight: .semibold, design: .rounded)).fluxNumeric()
                Text("↓ \(usage.formattedDownload)  ↑ \(usage.formattedUpload)").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }
}

struct CaffeineControlView: View {
    @ObservedObject private var caffeine = CaffeineManager.shared
    @ObservedObject private var clips = ClipBarViewModel.shared
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                FluxPanel(tint: FluxPalette.caffeine) {
                    HStack(spacing: 36) {
                        CaffeineDial(size: 170)
                        VStack(alignment: .leading, spacing: 17) {
                            FluxPill(title: caffeine.isActive ? "Keeping your display awake" : "Normal display sleep", tint: FluxPalette.caffeine, symbol: "cup.and.saucer.fill")
                            Text(caffeine.isActive ? "Stay in your flow." : "A little extra focus.").font(.system(size: 26, weight: .medium, design: .rounded))
                            Text("For a presentation, a long read, or one more idea. Your display stays awake until you choose otherwise.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Toggle("Keep display awake", isOn: $caffeine.isActive).toggleStyle(.switch).tint(FluxPalette.caffeine).disabled(!clips.settings.isCaffeineEnabled)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(.vertical, 12)
                }
                FluxPanel(tint: FluxPalette.caffeine) {
                    VStack(alignment: .leading, spacing: 16) {
                        FluxCardHeader(title: "Your next session", subtitle: "Choose a duration before turning Caffeine on.", symbol: "timer", tint: FluxPalette.caffeine)
                        FluxGlassGroup {
                            HStack(spacing: 10) {
                                ForEach([15, 30, 60, 120], id: \.self) { minutes in
                                    Button(minutes >= 60 ? "\(minutes / 60) hour\(minutes == 60 ? "" : "s")" : "\(minutes) min") { var settings = clips.settings; settings.caffeineMinutes = minutes; clips.updateSettings(settings) }
                                        .buttonStyle(FluxActionStyle(tint: FluxPalette.caffeine, prominent: clips.settings.caffeineMinutes == minutes))
                                }
                                Button("Unlimited") { var settings = clips.settings; settings.caffeineMinutes = 0; clips.updateSettings(settings) }.buttonStyle(FluxActionStyle(tint: FluxPalette.caffeine, prominent: clips.settings.caffeineMinutes == 0))
                                Spacer(minLength: 0)
                            }
                        }
                        FluxSettingsRow("Default duration", subtitle: "Changes apply to the next session. 0 means no time limit.") {
                            Stepper(value: fluxSetting(\.caffeineMinutes), in: 0...1440, step: 15) { Text("\(clips.settings.caffeineMinutes) min").fluxNumeric() }.frame(width: 115)
                        }
                        Divider().opacity(0.4)
                        FluxSettingsRow("Low battery safeguard", subtitle: "Automatically stop on battery at this level. 0 disables the safeguard.") {
                            HStack { Slider(value: Binding(get: { Double(clips.settings.caffeineLowBattery) }, set: { fluxSetting(\.caffeineLowBattery).wrappedValue = Int($0) }), in: 0...100, step: 5).tint(FluxPalette.caffeine).frame(width: 125); Text("\(clips.settings.caffeineLowBattery)%").font(.caption).fluxNumeric().frame(width: 34) }
                        }
                        FluxSettingsRow("Caffeine module") { Toggle("Caffeine module", isOn: fluxSetting(\.isCaffeineEnabled)).labelsHidden().toggleStyle(.switch).tint(FluxPalette.caffeine) }
                    }
                }
                Label("Caffeine ends when its timer expires, your battery reaches the safeguard, or FluxBar quits.", systemImage: "checkmark.shield")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 26).padding(.bottom, 26)
        }
    }
}

struct CaffeineDial: View {
    var size: CGFloat
    @ObservedObject private var caffeine = CaffeineManager.shared
    var body: some View {
        Group {
            if caffeine.isActive {
                TimelineView(.periodic(from: .now, by: 1)) { context in dial(at: context.date) }
            } else { dial(at: Date()) }
        }.frame(width: size, height: size)
    }
    private func dial(at date: Date) -> some View {
        let duration = caffeine.endsAt.flatMap { end in caffeine.activeSince.map { end.timeIntervalSince($0) } }
        let remaining = caffeine.endsAt.map { max(0, $0.timeIntervalSince(date)) }
        let progress = remaining.flatMap { remaining in duration.map { remaining / max(1, $0) } } ?? (caffeine.isActive ? 1 : 0)
        return ZStack {
            Circle().stroke(FluxPalette.caffeine.opacity(0.12), lineWidth: size > 100 ? 10 : 6)
            Circle().trim(from: 0, to: progress).stroke(FluxPalette.caffeine.gradient, style: StrokeStyle(lineWidth: size > 100 ? 10 : 6, lineCap: .round)).rotationEffect(.degrees(-90))
            VStack(spacing: 5) {
                Image(systemName: "cup.and.saucer.fill").symbolRenderingMode(.hierarchical).fluxActiveSymbol(caffeine.isActive).font(.system(size: size > 100 ? 26 : 19)).foregroundStyle(FluxPalette.caffeine)
                if let remaining { Text(String(format: "%02d:%02d", Int(remaining) / 60, Int(remaining) % 60)).font(.system(size: size > 100 ? 25 : 12, weight: .medium, design: .rounded)).fluxNumeric() }
                else { Text(caffeine.isActive ? "Unlimited" : "Off").font(.system(size: size > 100 ? 16 : 11, weight: .medium)).foregroundStyle(.secondary) }
            }
        }.padding(6).accessibilityElement(children: .combine)
    }
}
