import SwiftUI
import ClipCore

public struct CaffeinePopoverView: View {
    @ObservedObject private var caffeine = CaffeineManager.shared
    @ObservedObject private var clips = ClipBarViewModel.shared
    public init() {}
    public var body: some View {
        Form {
            Section("Caffeine") {
                Toggle("Keep display awake", isOn: $caffeine.isActive).disabled(!clips.settings.isCaffeineEnabled)
                if let since = caffeine.activeSince { HStack { Text("Time awake"); Spacer(); Text(since, style: .timer).monospacedDigit() } }
                if let end = caffeine.endsAt { LabeledContent("Ends", value: end.formatted(date: .omitted, time: .shortened)) }
                Stepper("Duration: \(clips.settings.caffeineMinutes) minutes", value: Binding(get: { clips.settings.caffeineMinutes }, set: { value in var settings = clips.settings; settings.caffeineMinutes = value; clips.updateSettings(settings) }), in: 0...1440, step: 15)
                Text("Duration applies to the next session. Set 0 for unlimited time.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Text("Your display stays awake while Caffeine is active, even after closing this popover. It stops at the timer, at your low battery threshold, or when FluxBar quits.").foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}
