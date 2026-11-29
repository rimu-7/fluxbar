import SwiftUI
import ClipCore
import PowerCore

public struct BatteryPopoverView: View {
    @ObservedObject var batteryVM: BatteryViewModel
    @ObservedObject var clipVM: ClipBarViewModel
    public init(batteryVM: BatteryViewModel, clipVM: ClipBarViewModel) { self.batteryVM = batteryVM; self.clipVM = clipVM }
    public var body: some View {
        Form {
            Section("Battery") {
                LabeledContent("Charge", value: "\(batteryVM.telemetry.percentage)%")
                LabeledContent("Power Source", value: batteryVM.telemetry.powerSource)
                LabeledContent("State", value: batteryVM.isBypassActive ? "Holding charge on adapter" : batteryVM.telemetry.chargingState.rawValue)
                LabeledContent("Health", value: String(format: "%.1f%%", batteryVM.telemetry.healthPercentage))
                LabeledContent("Cycle Count", value: String(batteryVM.telemetry.cycleCount))
                LabeledContent("Temperature", value: String(format: "%.1f °C", batteryVM.telemetry.temperature))
                LabeledContent("Power", value: String(format: "%.1f W", batteryVM.telemetry.wattage))
                if let minutes = batteryVM.telemetry.timeRemainingMinutes { LabeledContent("Time Remaining", value: "\(minutes) min") }
            }
            Section("Charge Limit") {
                Toggle("Limit Charging", isOn: Binding(get: { batteryVM.isLimiterEnabled }, set: batteryVM.setLimiterEnabled))
                HStack {
                    Slider(value: Binding(get: { Double(batteryVM.chargeLimit) }, set: { batteryVM.setChargeLimit(Int($0)) }), in: Double(batteryVM.minimumLimit)...100, step: 1)
                    Text("\(batteryVM.chargeLimit)%").frame(width: 45)
                }
                HStack { ForEach(batteryVM.availablePresets, id: \.self) { preset in Button("\(preset)%") { batteryVM.setChargeLimit(preset) }.controlSize(.small) } }
                Button("Top Up to 100%") { batteryVM.setLimiterEnabled(false) }
                Button("Resume Charge Limit") { batteryVM.setLimiterEnabled(true) }
                Text("To discharge, unplug your power adapter. The limiter resumes normal charging below the cap.").font(.caption).foregroundStyle(.secondary)
                if batteryVM.method == .helper && (!batteryVM.isHelperInstalled || batteryVM.helperNeedsUpdate) {
                    Button("Set Up / Update Battery Controls…", action: batteryVM.authorizeHelper).disabled(batteryVM.isAuthorizingHelper)
                }
                if batteryVM.isHelperInstalled {
                    HStack {
                        Button("Repair Battery Helper…", action: batteryVM.authorizeHelper)
                        Button("Remove Battery Helper…", action: batteryVM.uninstallHelper)
                    }.disabled(batteryVM.isAuthorizingHelper)
                }
                if let message = batteryVM.statusMessage { Text(message).font(.caption).textSelection(.enabled) }
            }
        }.formStyle(.grouped).monospacedDigit()
    }
}
