import SwiftUI
import NetCore
import ClipCore

public struct SpeedMeterPopoverView: View {
    @ObservedObject var speedVM: SpeedMeterViewModel
    @ObservedObject var clipVM: ClipBarViewModel
    @State private var confirmReset = false
    public init(speedVM: SpeedMeterViewModel, clipVM: ClipBarViewModel) { self.speedVM = speedVM; self.clipVM = clipVM }
    public var body: some View {
        Form {
            Section("Live Network · \(speedVM.interfaceInfo.displayName)") {
                LabeledContent("Monitor", value: speedVM.isSpeedMeterEnabled ? "Running" : "Paused")
                if let error = speedVM.samplingError { Text(error).font(.caption).foregroundStyle(.secondary) }
                LabeledContent("Connection", value: speedVM.interfaceInfo.isConnected ? "Connected" : "Offline")
                LabeledContent("Download", value: rate(speedVM.currentSpeed.bytesInPerSec))
                LabeledContent("Upload", value: rate(speedVM.currentSpeed.bytesOutPerSec))
            }
            Section("Bandwidth Usage") {
                usage("This Month", speedVM.monthUsage)
                usage("Today", speedVM.todayUsage)
                usage("This Session", speedVM.sessionUsage)
            }
            Section {
                Toggle("Network monitor", isOn: Binding(get: { clipVM.settings.isSpeedMeterEnabled }, set: { value in var settings = clipVM.settings; settings.isSpeedMeterEnabled = value; clipVM.updateSettings(settings) }))
                Toggle("Use bits per second", isOn: Binding(get: { clipVM.settings.networkUseBits }, set: { value in var settings = clipVM.settings; settings.networkUseBits = value; clipVM.updateSettings(settings) }))
                Button("Reset Usage Statistics…") { confirmReset = true }
            }
        }.formStyle(.grouped).monospacedDigit()
        .confirmationDialog("Reset all bandwidth usage statistics?", isPresented: $confirmReset) { Button("Reset All", role: .destructive, action: speedVM.resetAllUsage) }
    }
    private func usage(_ title: String, _ usage: BandwidthUsage) -> some View {
        LabeledContent(title, value: "↓ \(usage.formattedDownload)   ↑ \(usage.formattedUpload)")
    }
    private func rate(_ value: UInt64) -> String {
        guard speedVM.isSpeedMeterEnabled, speedVM.interfaceInfo.isConnected else { return "—" }
        let rate = FluxSpeedMenuBarRenderer.formatRate(Double(value), useBits: clipVM.settings.networkUseBits)
        return "\(rate.value) \(rate.unit)"
    }
}
