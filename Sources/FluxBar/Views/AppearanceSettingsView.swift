import SwiftUI
import AppKit
import ClipCore

struct ModuleSettingsView: View {
    @ObservedObject private var clips = ClipBarViewModel.shared
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                FluxPanel(tint: FluxPalette.code) {
                    VStack(alignment: .leading, spacing: 12) {
                        FluxCardHeader(title: "Make it your own", subtitle: "Enable the tools you need. Each has its own control page.", symbol: "square.grid.2x2.fill", tint: FluxPalette.code)
                        moduleRow("ClipBar", subtitle: "Save and search your clipboard history", section: .clipboard, enabled: fluxSetting(\.isClipboardEnabled))
                        Divider().opacity(0.4)
                        moduleRow("Network", subtitle: "Live transfer speeds and bandwidth history", section: .network, enabled: fluxSetting(\.isSpeedMeterEnabled))
                        Divider().opacity(0.4)
                        moduleRow("Caffeine", subtitle: "Keep your display awake for a while", section: .caffeine, enabled: fluxSetting(\.isCaffeineEnabled))
                        Divider().opacity(0.4)
                        HStack(spacing: 12) {
                            FluxIconBadge(symbol: ControlSection.battery.icon, tint: FluxPalette.battery)
                            VStack(alignment: .leading, spacing: 3) { Text("Battery").font(.callout.weight(.medium)); Text("Charge caps and battery health").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Button("Manage") { ControlNavigation.shared.section = .battery }.buttonStyle(FluxActionStyle(tint: FluxPalette.battery))
                        }.padding(.vertical, 6)
                    }
                }
                FluxPanel(tint: FluxPalette.clipboard) {
                    VStack(alignment: .leading, spacing: 14) {
                        FluxCardHeader(title: "Clipboard history", subtitle: "Keep the useful things. Let the rest go.", symbol: "clock.arrow.circlepath", tint: FluxPalette.clipboard)
                        FluxSettingsRow("Maximum history", subtitle: "0 keeps an unlimited number of unpinned clips.") {
                            Stepper(value: fluxSetting(\.maxHistory), in: 0...100_000, step: 100) { Text(clips.settings.maxHistory == 0 ? "Unlimited" : "\(clips.settings.maxHistory)").fluxNumeric() }.frame(width: 140)
                        }
                        FluxSettingsRow("Age limit", subtitle: "Delete unpinned clips after this many days. 0 means never.") {
                            Stepper(value: fluxSetting(\.retentionDays), in: 0...3650) { Text("\(clips.settings.retentionDays) days").fluxNumeric() }.frame(width: 140)
                        }
                        FluxSettingsRow("Size limit", subtitle: "Delete unpinned clips larger than this. 0 is unlimited.") {
                            Stepper(value: fluxSetting(\.maxClipMegabytes), in: 0...1000) { Text("\(clips.settings.maxClipMegabytes) MB").fluxNumeric() }.frame(width: 140)
                        }
                        Divider().opacity(0.4)
                        Text("Ignored apps").font(.callout.weight(.medium))
                        TextField("Bundle IDs, separated by commas", text: fluxSetting(\.ignoredBundleIDs), axis: .vertical)
                            .textFieldStyle(.roundedBorder).lineLimit(2...4).font(.system(.caption, design: .monospaced))
                        Label("Concealed and transient clipboard content is always excluded. Pinned clips are never pruned automatically.", systemImage: "lock.shield")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Apply retention rules now") {
                            Task {
                                do { _ = try await Task.detached { try DatabaseManager.shared.performCleanup() }.value; clips.refreshClips() }
                                catch { clips.errorMessage = error.localizedDescription }
                            }
                        }.buttonStyle(FluxActionStyle(tint: FluxPalette.clipboard))
                        if let error = clips.errorMessage { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                    }
                }
            }.padding(.horizontal, 26).padding(.bottom, 26)
        }
    }
    private func moduleRow(_ title: String, subtitle: String, section: ControlSection, enabled: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            FluxIconBadge(symbol: section.icon, tint: section.tint)
            VStack(alignment: .leading, spacing: 3) { Text(title).font(.callout.weight(.medium)); Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Button("Manage") { ControlNavigation.shared.section = section }.buttonStyle(FluxActionStyle(tint: section.tint))
            Toggle(title, isOn: enabled).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(section.tint)
        }.padding(.vertical, 6)
    }
}

struct SystemSettingsView: View {
    @ObservedObject private var clips = ClipBarViewModel.shared
    @State private var loginEnabled = LaunchAtLoginHelper.isEnabled
    @State private var loginStatus = LaunchAtLoginHelper.statusDescription
    @State private var message: String?
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                visibility
                login
                shortcuts
                cli
                FluxUpdateCard()
                HStack { Text("FluxBar \(GitHubUpdater.shared.currentVersion)").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Quit FluxBar") { NSApp.terminate(nil) }.buttonStyle(FluxActionStyle()) }
            }.padding(.horizontal, 26).padding(.bottom, 26)
        }
        .onAppear(perform: refreshLogin)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshLogin() }
    }
    private var visibility: some View {
        FluxPanel {
            VStack(alignment: .leading, spacing: 12) {
                FluxCardHeader(title: "A place in your menu bar", subtitle: "Choose what stays in view. All controls remain in the app.", symbol: "menubar.rectangle", tint: FluxPalette.crystal)
                FluxSettingsRow("Show FluxBar in the menu bar", subtitle: "Reopen the app, use flux open, or press your shortcut at any time.") {
                    Toggle("Menu bar visibility", isOn: fluxSetting(\.showInMenuBar)).labelsHidden().toggleStyle(.switch)
                }
                FluxSettingsRow("Show in Dock while the app window is open") { Toggle("Dock icon", isOn: fluxSetting(\.showDockWhenOpen)).labelsHidden().toggleStyle(.switch) }
                Divider().opacity(0.4)
                HStack(spacing: 24) {
                    iconToggle("Clipboard", symbol: "doc.on.clipboard", tint: FluxPalette.clipboard, value: fluxSetting(\.showClipboardModule))
                    iconToggle("Network", symbol: "network", tint: FluxPalette.network, value: fluxSetting(\.showNetworkModule))
                }
                HStack(spacing: 24) {
                    iconToggle("Battery", symbol: "battery.75", tint: FluxPalette.battery, value: fluxSetting(\.showBatteryModule))
                    iconToggle("Caffeine", symbol: "cup.and.saucer", tint: FluxPalette.caffeine, value: fluxSetting(\.showCaffeineModule))
                }
                Text("Caffeine appears in orange only while Keep Awake is on. Turning an icon off here keeps its module available in the app.")
                    .font(.caption).foregroundStyle(.secondary)
                Divider().opacity(0.4)
                Text("Icon order").font(.caption).foregroundStyle(.secondary)
                ForEach(orderedModules, id: \.self) { name in
                    HStack {
                        Text(name).font(.callout)
                        Spacer()
                        Button { move(name, by: -1) } label: { Image(systemName: "chevron.up") }.help("Move \(name) earlier")
                            .disabled(orderedModules.first == name)
                        Button { move(name, by: 1) } label: { Image(systemName: "chevron.down") }.help("Move \(name) later")
                            .disabled(orderedModules.last == name)
                    }.buttonStyle(.borderless).padding(.vertical, 3)
                }
            }
        }
    }
    private var login: some View {
        FluxPanel(tint: FluxPalette.battery) {
            VStack(alignment: .leading, spacing: 12) {
                FluxCardHeader(title: "Ready when you sign in", subtitle: "Launch at Login", symbol: "power.circle.fill", tint: FluxPalette.battery)
                FluxSettingsRow("Start FluxBar automatically") {
                    Toggle("Launch at Login", isOn: Binding(get: { loginEnabled }, set: { value in loginStatus = LaunchAtLoginHelper.setEnabled(value); loginEnabled = LaunchAtLoginHelper.isEnabled })).labelsHidden().toggleStyle(.switch).tint(FluxPalette.battery)
                }
                Label(loginStatus, systemImage: loginEnabled ? "checkmark.circle.fill" : "info.circle").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                HStack(spacing: 10) {
                    Button("Open Login Items", action: LaunchAtLoginHelper.openLoginItems).buttonStyle(FluxActionStyle())
                    Button("Install LaunchAgent fallback") {
                        do { try LaunchAtLoginHelper.installFallback(); refreshLogin() } catch { loginStatus = error.localizedDescription }
                    }.buttonStyle(FluxActionStyle()).disabled(LaunchAtLoginHelper.nativeStatus == .enabled)
                }
            }
        }
    }
    private var shortcuts: some View {
        FluxPanel(tint: FluxPalette.clipboard) {
            VStack(alignment: .leading, spacing: 12) {
                FluxCardHeader(title: "A shortcut to everything", subtitle: "Keyboard & clipboard access", symbol: "keyboard", tint: FluxPalette.clipboard)
                FluxSettingsRow("Open Control Center") {
                    HStack {
                        ShortcutRecorder(keyCode: clips.settings.shortcutKeyCode, modifiers: clips.settings.shortcutModifiers) { code, flags in
                            var settings = clips.settings; settings.shortcutKeyCode = code; settings.shortcutModifiers = flags
                            if let error = GlobalShortcut.shared.configure(settings) { message = error }
                            else { clips.updateSettings(settings); message = nil }
                        }.frame(width: 210, height: 26)
                        Button("Clear") { var settings = clips.settings; settings.shortcutKeyCode = -1; clips.updateSettings(settings) }.buttonStyle(.borderless)
                    }
                }
                Divider().opacity(0.4)
                FluxSettingsRow("Paste with Return", subtitle: "Allow Accessibility access to paste directly into your last app. Without it, clips still copy normally.") {
                    Button("Open Accessibility", action: ClipboardPasteTarget.openAccessibility).buttonStyle(FluxActionStyle())
                }
                if let error = clips.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            }
        }
    }
    private var cli: some View {
        FluxPanel(tint: FluxPalette.code) {
            VStack(alignment: .leading, spacing: 13) {
                FluxCardHeader(title: "FluxBar, from your terminal", subtitle: "Command line", symbol: "terminal.fill", tint: FluxPalette.code)
                Text(CLIInstaller.status).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                Button("Install / repair flux link") { do { message = try CLIInstaller.install() } catch { message = error.localizedDescription } }.buttonStyle(FluxActionStyle(tint: FluxPalette.code))
                if let message { Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            }
        }
    }
    private var orderedModules: [String] { clips.settings.moduleOrder.split(separator: ",").map(String.init) }
    private func move(_ name: String, by delta: Int) {
        var order = orderedModules
        guard let index = order.firstIndex(of: name), order.indices.contains(index + delta) else { return }
        order.swapAt(index, index + delta)
        var settings = clips.settings; settings.moduleOrder = order.joined(separator: ","); clips.updateSettings(settings)
    }
    private func refreshLogin() { loginEnabled = LaunchAtLoginHelper.isEnabled; loginStatus = LaunchAtLoginHelper.statusDescription }
    private func iconToggle(_ title: String, symbol: String, tint: Color, value: Binding<Bool>) -> some View {
        HStack(spacing: 10) { FluxIconBadge(symbol: symbol, tint: tint, size: 26); Text(title).font(.callout); Spacer(); Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(tint) }.frame(maxWidth: .infinity)
    }
}

struct FluxUpdateCard: View {
    @ObservedObject private var updater = GitHubUpdater.shared
    var body: some View {
        FluxPanel {
            VStack(alignment: .leading, spacing: 14) {
                FluxCardHeader(title: "Always getting a little better", subtitle: "Software updates · v\(updater.currentVersion)", symbol: "arrow.triangle.2.circlepath", tint: FluxPalette.crystal)
                Text(updater.statusText).font(.callout).textSelection(.enabled)
                switch updater.state {
                case .available(let update), .readyToInstall(let update, _):
                    ScrollView { Text(.init(update.notes.isEmpty ? "No release notes were provided." : update.notes)).font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 170)
                case .downloading(_, let progress): ProgressView(value: progress).tint(FluxPalette.crystal)
                case .checking, .installing: ProgressView().controlSize(.small)
                default: EmptyView()
                }
                FluxSettingsRow("Check for updates automatically") { Toggle("Automatic update checks", isOn: $updater.automaticallyChecks).labelsHidden().toggleStyle(.switch) }
                HStack(spacing: 10) {
                    Button("Check for updates…") { updater.checkForUpdates(userInitiated: true) }.buttonStyle(FluxActionStyle(prominent: true))
                    if case .available = updater.state { Button("Download update", action: updater.downloadAndInstall).buttonStyle(FluxActionStyle()) }
                    if case .readyToInstall = updater.state { Button("Install & relaunch", action: updater.installAndRelaunch).buttonStyle(FluxActionStyle(prominent: true)) }
                    if case .downloading = updater.state { Button("Cancel", action: updater.cancelDownload).buttonStyle(FluxActionStyle()) }
                    Spacer(minLength: 0)
                }
                if let last = updater.lastChecked { Text("Last checked \(last.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
}
