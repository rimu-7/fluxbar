import AppKit
import SwiftUI
import Combine
import CoreAudio
import AVFoundation
import Darwin

/// Reads system counters only; never opens a capture stream or records audio/video.
@MainActor
final class NotchSystemMonitor: ObservableObject {
    static let shared = NotchSystemMonitor()
    @Published private(set) var cpuUsage: Double = 0
    @Published private(set) var memoryUsed: UInt64 = 0
    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    @Published private(set) var cameraActive = false
    @Published private(set) var microphoneActive = false
    @Published private(set) var microphoneApps: [String] = []
    @Published private(set) var volume: Double = 0
    @Published private(set) var hud: String?
    @Published private(set) var muted = false
    private var brightnessMonitor: Any?
    private var localBrightnessMonitor: Any?
    private let hostPort = mach_host_self()
    private var timer: Timer?
    private var previousCPU: [UInt64]?
    private var previousVolume: Double?
    private var hudDismiss: Task<Void, Never>?
    private var tick = 0

    func start() {
        guard timer == nil else { return }
        sample()
        brightnessMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            Task { @MainActor in self?.handleBrightness(event) }
        }
        localBrightnessMonitor = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            self?.handleBrightness(event); return event
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        if let timer {
            timer.tolerance = 0.25
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    func stop() {
        timer?.invalidate(); timer = nil; previousCPU = nil
        if let brightnessMonitor { NSEvent.removeMonitor(brightnessMonitor); self.brightnessMonitor = nil }
        if let localBrightnessMonitor { NSEvent.removeMonitor(localBrightnessMonitor); self.localBrightnessMonitor = nil }
        hudDismiss?.cancel(); hud = nil
    }
    private func handleBrightness(_ event: NSEvent) {
        guard event.subtype.rawValue == 8, ((event.data1 & 0xff00) >> 8) == 0x0a else { return }
        let key = (event.data1 & 0xffff0000) >> 16
        if key == 2 { showHUD("Brightness increased") }
        if key == 3 { showHUD("Brightness decreased") }
    }

    private func sample() {
        if tick % 4 == 0 {
            if NotchController.shared.expanded { sampleResources() }
            samplePrivacy()
        }
        tick &+= 1
        let device: AudioDeviceID = readAudio(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        if device != 0 {
            let scalar: Float32? = readAudio(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
            if let scalar {
                let mute: UInt32 = readAudio(device, kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput) ?? 0
                muted = mute != 0
                volume = muted ? 0 : Double(scalar)
                if let previousVolume, abs(previousVolume - volume) > 0.005 { showHUD("Volume") }
                previousVolume = volume
            }
        }
    }
    func setVolume(_ value: Double) {
        let clamped = Float32(min(1, max(0, value)))
        let device: AudioDeviceID = readAudio(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        guard device != 0 else { return }
        if muted && clamped > 0 { setMute(false) }
        _ = writeAudio(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput, value: clamped)
        volume = Double(clamped)
        previousVolume = volume
    }

    func toggleMute() {
        setMute(!muted)
    }

    private func setMute(_ shouldMute: Bool) {
        let device: AudioDeviceID = readAudio(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        guard device != 0 else { return }
        let flag: UInt32 = shouldMute ? 1 : 0
        _ = writeAudio(device, kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput, value: flag)
        muted = shouldMute
        if shouldMute {
            volume = 0
        } else {
            let scalar: Float32? = readAudio(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
            volume = Double(scalar ?? 0.5)
        }
        previousVolume = volume
    }

    private func writeAudio<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, value: T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(object, &address) else { return false }
        var copy = value
        let size = UInt32(MemoryLayout<T>.size)
        return withUnsafePointer(to: &copy) { ptr in
            AudioObjectSetPropertyData(object, &address, 0, nil, size, ptr) == noErr
        }
    }
    private func showHUD(_ title: String) {
        hud = title
        hudDismiss?.cancel()
        hudDismiss = Task { try? await Task.sleep(nanoseconds: 1_800_000_000); if !Task.isCancelled { hud = nil } }
    }
    func refreshResourcesNow() { sampleResources() }
    private func sampleResources() {
        var cpu = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let cpuResult = withUnsafeMutablePointer(to: &cpu) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(hostPort, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        if cpuResult == KERN_SUCCESS {
            let current = [UInt64(cpu.cpu_ticks.0), UInt64(cpu.cpu_ticks.1), UInt64(cpu.cpu_ticks.2), UInt64(cpu.cpu_ticks.3)]
            if let previousCPU {
                let differences = zip(current, previousCPU).map { $0 >= $1 ? $0 - $1 : 0 }
                let total = differences.reduce(0, +)
                if total > 0 { cpuUsage = 1 - Double(differences[2]) / Double(total) }
            }
            previousCPU = current
        }
        var vm = vm_statistics64_data_t()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) { host_statistics64(hostPort, HOST_VM_INFO64, $0, &vmCount) }
        }
        if result == KERN_SUCCESS {
            // App Memory + Wired + physical compressor pages. File cache and purgeable
            // pages are excluded, matching Activity Monitor's definition of Memory Used.
            let appPages = UInt64(vm.internal_page_count) > UInt64(vm.purgeable_count) ? UInt64(vm.internal_page_count) - UInt64(vm.purgeable_count) : 0
            memoryUsed = min(memoryTotal, (appPages + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * UInt64(vm_kernel_page_size))
        }
    }
    private func samplePrivacy() {
        let videoDevices = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .externalUnknown], mediaType: .video, position: .unspecified).devices
        cameraActive = videoDevices.contains { $0.isInUseByAnotherApplication }
        if #available(macOS 14.2, *) {
            let processes = audioObjects(kAudioHardwarePropertyProcessObjectList)
            var names = Set<String>()
            var active = false
            for object in processes {
                let running: UInt32 = readAudio(object, kAudioProcessPropertyIsRunningInput) ?? 0
                guard running != 0 else { continue }
                active = true
                let pid: pid_t = readAudio(object, kAudioProcessPropertyPID) ?? 0
                if let name = NSRunningApplication(processIdentifier: pid)?.localizedName { names.insert(name) }
            }
            microphoneActive = active
            microphoneApps = names.sorted()
        } else {
            let audioDevices = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInMicrophone, .externalUnknown], mediaType: .audio, position: .unspecified).devices
            microphoneActive = audioDevices.contains { $0.isInUseByAnotherApplication }
            microphoneApps = []
        }
    }
    private func readAudio<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        return withUnsafeTemporaryAllocation(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment) { buffer in
            var size = UInt32(MemoryLayout<T>.size)
            guard let base = buffer.baseAddress,
                  AudioObjectGetPropertyData(object, &address, 0, nil, &size, base) == noErr else { return nil }
            return base.load(as: T.self)
        }
    }
    private func audioObjects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        guard size >= MemoryLayout<AudioObjectID>.size else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let result = objects.withUnsafeMutableBytes { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, $0.baseAddress!) }
        return result == noErr ? objects : []
    }
}

struct NotchSystemView: View {
    @ObservedObject private var system = NotchSystemMonitor.shared
    @ObservedObject private var battery = BatteryViewModel.shared
    var body: some View {
        VStack(spacing: 16) {
            meter("CPU", icon: "cpu", value: String(format: "%.0f%%", system.cpuUsage * 100), fraction: system.cpuUsage, colors: [.cyan, .blue])
            meter("Memory", icon: "memorychip", value: String(format: "%.1f / %.0f GB", Double(system.memoryUsed) / 1_073_741_824, Double(system.memoryTotal) / 1_073_741_824), fraction: Double(system.memoryUsed) / Double(system.memoryTotal), colors: [.purple, .pink])
            meter("Battery", icon: battery.telemetry.isPluggedIn ? "battery.100.bolt" : "battery.75", value: "\(battery.telemetry.percentage)%", fraction: Double(battery.telemetry.percentage) / 100, colors: [.green, .mint])
        }
        .padding(16)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color.cyan.opacity(0.08), Color.purple.opacity(0.06), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
            }
        )
        .onAppear { system.start(); system.refreshResourcesNow() }
    }
    private func meter(_ name: String, icon: String, value: String, fraction: Double, colors: [Color]) -> some View {
        let primary = colors.first ?? .mint
        return VStack(spacing: 7) {
            HStack {
                Label(name, systemImage: icon).foregroundStyle(primary)
                Spacer()
                Text(value).foregroundStyle(.white).monospacedDigit()
            }.font(.system(size: 12, weight: .semibold))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, g.size.width * min(1, max(0, fraction))))
                        .shadow(color: primary.opacity(0.35), radius: 4)
                }
            }.frame(height: 5)
        }
    }
}

struct NotchPrivacyView: View {
    @ObservedObject private var system = NotchSystemMonitor.shared
    var body: some View {
        HStack(spacing: 8) {
            if system.cameraActive { Label("Camera in use", systemImage: "video.fill").foregroundStyle(.green) }
            if system.microphoneActive { Label(system.microphoneApps.isEmpty ? "Microphone in use" : system.microphoneApps.joined(separator: ", "), systemImage: "mic.fill").foregroundStyle(.orange).lineLimit(1) }
        }.font(.caption).onAppear { system.start() }
    }
}

struct NotchVolumeHUD: View {
    @ObservedObject private var system = NotchSystemMonitor.shared
    var body: some View {
        if let title = system.hud {
            HStack(spacing: 10) {
                if title.hasPrefix("Brightness") {
                    Image(systemName: "sun.max.fill"); Text(title)
                } else {
                    let level = min(1, max(0, system.volume))
                    Image(systemName: level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    ProgressView(value: level).tint(.white)
                    Text("\(Int(level * 100))%").monospacedDigit()
                }
            }
                .font(.caption).padding(14).background(.black, in: RoundedRectangle(cornerRadius: 16)).accessibilityLabel(title.hasPrefix("Brightness") ? title : "\(title) \(Int(system.volume * 100)) percent")
        }
    }
}
