import AppKit
import SwiftUI
import ClipCore
import UniformTypeIdentifiers

struct NotchRootView: View {
    @ObservedObject var controller: NotchController
    @ObservedObject private var caffeine = CaffeineManager.shared
    @ObservedObject private var timer = NotchTimerService.shared
    @ObservedObject private var battery = BatteryViewModel.shared
    @ObservedObject private var notifications = NotchNotificationStore.shared
    @ObservedObject private var system = NotchSystemMonitor.shared
    @ObservedObject private var progress = NotchProgressStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dropping = false

    var body: some View {
        VStack(spacing: 0) {
            compactHeader.frame(height: max(28, controller.geometry.topInset))
            if let banner = notifications.banner {
                notificationBanner(banner)
            } else if system.hud != nil {
                NotchVolumeHUD().padding(.horizontal, 24).frame(height: 50)
            } else if !controller.expanded, let item = progress.items.first(where: { $0.status == "running" }) {
                compactProgress(item)
            }
            if controller.expanded {
                navigation
                Divider().overlay(Color.white.opacity(0.06)).padding(.horizontal, 24)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 18)
                    .clipped()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(dropping ? Color(white: 0.1) : .black)
        .clipShape(NotchSilhouette(radius: controller.expanded ? 24 : 12))
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
        .tint(.mint)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: notifications.banner?.id)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropping) { providers in
            controller.open(.shelf)
            return NotchShelfStore.shared.receive(providers)
        }
        .onChange(of: dropping) { targeted in if targeted && !controller.expanded { controller.open(.shelf) } }
    }

    private func compactProgress(_ item: NotchProgressRecord) -> some View {
        Button { controller.open(.progress, keyboard: true) } label: {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle").foregroundStyle(.mint)
                    Text(item.title).lineLimit(1)
                    Spacer(minLength: 0)
                    if let fraction = item.fraction { Text("\(Int(fraction * 100))%").monospacedDigit() }
                    else { ProgressView().controlSize(.mini) }
                }.font(.system(size: 11))
                if let fraction = item.fraction { ProgressView(value: fraction).tint(.mint) }
            }.padding(.horizontal, 24).frame(height: 54).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Open progress and downloads").onHover { if $0 { controller.open(.progress) } }
    }

    private var compactHeader: some View {
        HStack(spacing: 0) {
            if controller.expanded || controller.hasCompactIndicators {
                HStack(spacing: 9) {
                    if controller.expanded {
                        Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.mint)
                        Text("Auvylet").font(.system(size: 12, weight: .semibold))
                        Spacer(minLength: 0)
                    } else {
                        NotchMediaCompactView()
                    }
                }.frame(maxWidth: .infinity)
                Color.clear.frame(width: controller.geometry.cameraWidth + 12)
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    if system.cameraActive {
                        Circle().fill(.green).frame(width: 6, height: 6)
                            .help("Camera in use")
                            .accessibilityLabel("Camera in use")
                    }
                    if system.microphoneActive {
                        let micText = system.microphoneApps.isEmpty ? "Microphone in use" : system.microphoneApps.joined(separator: ", ")
                        Circle().fill(.orange).frame(width: 6, height: 6)
                            .help(micText)
                            .accessibilityLabel(micText)
                    }
                    if let countdown = timer.compactText {
                        Button { controller.open(.timer, keyboard: true) } label: {
                            Text(countdown).font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).foregroundStyle(timer.isRinging ? .orange : .mint)
                        }.buttonStyle(.plain).help("Open timer")
                    } else if caffeine.isActive {
                        Image(systemName: "cup.and.saucer.fill").foregroundStyle(.orange).help("Keeping your Mac awake")
                    }
                    if controller.expanded {
                        HStack(spacing: 5) {
                            Text("\(battery.telemetry.percentage)%").font(.system(size: 11, weight: .medium)).monospacedDigit()
                            Image(systemName: battery.telemetry.isPluggedIn ? "battery.100.bolt" : "battery.75").foregroundStyle(.mint)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Battery \(battery.telemetry.percentage) percent")
                    }
                }.frame(maxWidth: .infinity)
            } else {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, (controller.expanded || controller.hasCompactIndicators) ? (controller.expanded ? 26 : 16) : 0)
        .contentShape(Rectangle())
        .onTapGesture { if !controller.expanded { controller.open(keyboard: true) } }
    }

    private var navigation: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(NotchTab.allCases.filter { $0 != .settings }) { tab in
                        Button { controller.selectedTab = tab } label: {
                            Image(systemName: tab.symbol).font(.system(size: 15, weight: .medium))
                                .frame(width: 38, height: 34)
                                .foregroundStyle(controller.selectedTab == tab ? .white : .white.opacity(0.55))
                                .background(controller.selectedTab == tab ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(alignment: .topTrailing) {
                                    if tab == .notifications && notifications.unreadCount > 0 {
                                        Text("\(min(99, notifications.unreadCount))").font(.system(size: 8, weight: .bold)).padding(3).background(.mint, in: Circle()).foregroundStyle(.black).offset(x: 1, y: -1)
                                    }
                                }
                        }.buttonStyle(.plain).help(tab.rawValue).accessibilityLabel(tab.rawValue)
                            .accessibilityAddTraits(controller.selectedTab == tab ? .isSelected : [])
                    }
                }
            }
            Spacer(minLength: 6)
            Button { controller.pinned.toggle() } label: { Image(systemName: controller.pinned ? "pin.fill" : "pin").foregroundStyle(controller.pinned ? .mint : .white.opacity(0.55)).frame(width: 30, height: 32) }
                .buttonStyle(.plain).help(controller.pinned ? "Allow the notch to close when you leave" : "Keep the notch open")
            Button { controller.selectedTab = .settings } label: {
                Image(systemName: "gearshape")
                    .foregroundStyle(controller.selectedTab == .settings ? .white : .white.opacity(0.65))
                    .frame(width: 30, height: 32)
                    .background(controller.selectedTab == .settings ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).help("Settings").accessibilityLabel("Settings")
            Button { controller.close() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 32) }.buttonStyle(.plain).help("Close notch (Esc)")
        }.padding(.horizontal, 22).padding(.top, 6).padding(.bottom, 12)
    }

    private func notificationBanner(_ item: NotchNotification) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button { notifications.open(item) } label: {
                HStack(spacing: 10) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 30, height: 30)
                    } else { Image(systemName: "bell.fill").foregroundStyle(.mint).frame(width: 30, height: 30) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(item.message).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(2).multilineTextAlignment(.leading)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { notifications.dismissBanner() } label: { Image(systemName: "xmark").font(.system(size: 10)).padding(5) }.buttonStyle(.plain).help("Dismiss banner")
        }.padding(.horizontal, 24).frame(height: 98)
            .onHover { inside in if inside { controller.open(.notifications) } }
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
    }

    @ViewBuilder private var content: some View {
        switch controller.selectedTab {
        case .home: home
        case .clipboard: PopoverRootView(viewModel: .shared).onAppear { ClipBarViewModel.shared.refreshClips() }
        case .media: NotchMediaView().padding(.horizontal, 24).padding(.bottom, 24)
        case .notifications: NotchNotificationsView().padding(.horizontal, 6).padding(.bottom, 6)
        case .shelf: NotchShelfView().padding(.horizontal, 6).padding(.bottom, 6)
        case .notes: NotchNotesView().padding(.horizontal, 4).padding(.bottom, 4)
        case .timer: NotchTimerView().padding(.horizontal, 4).padding(.bottom, 4)
        case .favorites: NotchFavoritesView().padding(.horizontal, 4).padding(.bottom, 4)
        case .events: NotchEventsView().padding(.horizontal, 6).padding(.bottom, 6)
        case .progress: NotchProgressView().padding(.horizontal, 6).padding(.bottom, 6)
        case .battery: BatteryControlView()
        case .caffeine: keepAwake
        case .menu: NotchMenuExtrasView().padding(.horizontal, 6).padding(.bottom, 6)
        case .settings: NotchSettingsView()
        }
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    NotchMediaView().frame(maxWidth: .infinity, alignment: .topLeading)
                    NotchSystemView().frame(width: 260, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Label("Quick access", systemImage: "cursorarrow").foregroundStyle(.white.opacity(0.65)).font(.system(size: 12, weight: .medium))
                    HStack(spacing: 14) { homeAction(.clipboard); homeAction(.shelf); homeAction(.notes); homeAction(.timer); homeAction(.favorites); homeAction(.events) }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 20))
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up.doc").foregroundStyle(.mint)
                    Text("Drop files onto the notch to keep them on your Shelf.").foregroundStyle(.secondary)
                    Spacer()
                    if ClipBarViewModel.shared.settings.shortcutKeyCode >= 0 {
                        Text("\(ShortcutRecorder.title(ClipBarViewModel.shared.settings.shortcutKeyCode, ClipBarViewModel.shared.settings.shortcutModifiers)) to open").foregroundStyle(.secondary)
                    }
                }.font(.system(size: 11))
            }.padding(.horizontal, 24).padding(.bottom, 24)
        }
    }

    private func homeAction(_ tab: NotchTab) -> some View {
        Button { controller.selectedTab = tab } label: {
            VStack(spacing: 7) { Image(systemName: tab.symbol).font(.system(size: 18, weight: .medium)); Text(tab.rawValue).font(.system(size: 10.5, weight: .medium)) }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(.white.opacity(0.88))
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06)))
        }.buttonStyle(.plain).help("Open \(tab.rawValue)")
    }

    private var keepAwake: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 6) { Text("Keep your Mac awake").font(.title2.weight(.semibold)); Text(caffeine.isActive ? "Your Mac and display will stay awake." : "For a presentation, a download, or a little more focus.").foregroundStyle(.secondary) }
                Spacer()
                Toggle("Keep awake", isOn: $caffeine.isActive).toggleStyle(.switch).labelsHidden().disabled(!ClipBarViewModel.shared.settings.isCaffeineEnabled)
            }
            HStack(spacing: 12) {
                ForEach([30, 60, 120, 300, 0], id: \.self) { minutes in
                    Button(minutes == 0 ? "Until I stop" : minutes < 60 ? "30 min" : "\(minutes / 60) h") {
                        if caffeine.isActive { caffeine.isActive = false }
                        var settings = ClipBarViewModel.shared.settings
                        settings.caffeineMinutes = minutes; settings.isCaffeineEnabled = true
                        ClipBarViewModel.shared.updateSettings(settings)
                        caffeine.isActive = true
                    }.buttonStyle(.bordered).tint(.orange)
                }
            }
            if let end = caffeine.endsAt { Text("Stops \(end.formatted(date: .omitted, time: .shortened))").foregroundStyle(.orange) }
            if caffeine.isActive { Button("Stop keeping awake") { caffeine.isActive = false }.buttonStyle(.bordered) }
            Spacer()
        }.padding(.horizontal, 28).padding(.bottom, 24)
    }
}

private struct NotchSettingsView: View {
    @AppStorage("notch.hoverEnabled") private var hoverEnabled = true
    @ObservedObject private var clipVM = ClipBarViewModel.shared
    @State private var launchAtLogin = LaunchAtLoginHelper.isEnabled
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Auvylet Settings").font(.title3.weight(.semibold))
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Open notch on hover", isOn: $hoverEnabled)
                    Toggle("Launch Auvylet at login", isOn: Binding(
                        get: { launchAtLogin },
                        set: { enabled in
                            _ = LaunchAtLoginHelper.setEnabled(enabled)
                            launchAtLogin = LaunchAtLoginHelper.isEnabled
                        }
                    ))
                    Toggle("Show network speed in menu bar", isOn: Binding(
                        get: { clipVM.settings.showInMenuBar && clipVM.settings.showNetworkModule },
                        set: { enabled in
                            var s = clipVM.settings
                            s.showInMenuBar = enabled
                            s.showNetworkModule = enabled
                            s.isSpeedMeterEnabled = enabled
                            clipVM.updateSettings(s)
                        }
                    ))
                    HStack {
                        Text("Global clipboard shortcut").font(.callout)
                        Spacer()
                        ShortcutRecorder(
                            keyCode: clipVM.settings.shortcutKeyCode,
                            modifiers: clipVM.settings.shortcutModifiers
                        ) { code, mods in
                            var s = clipVM.settings
                            s.shortcutKeyCode = code
                            s.shortcutModifiers = mods
                            clipVM.updateSettings(s)
                        }
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

                HStack(spacing: 12) {
                    Button("Clipboard permissions", action: ClipboardPasteTarget.openAccessibility)
                }.buttonStyle(.bordered)
                FluxUpdateCard()
                HStack {
                    Text("Auvylet \(GitHubUpdater.shared.currentVersion)").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit Auvylet") { NSApp.terminate(nil) }
                }
            }.padding(.horizontal, 26).padding(.bottom, 22)
        }
    }
}

/// Rounded lower corners and inward top shoulders join the screen's camera housing.
private struct NotchSilhouette: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX, y: 0))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - 8, y: 9), control: CGPoint(x: rect.maxX - 8, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX - 8, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r - 8, y: rect.maxY), control: CGPoint(x: rect.maxX - 8, y: rect.maxY))
        p.addLine(to: CGPoint(x: r + 8, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: 8, y: rect.maxY - r), control: CGPoint(x: 8, y: rect.maxY))
        p.addLine(to: CGPoint(x: 8, y: 9))
        p.addQuadCurve(to: .zero, control: CGPoint(x: 8, y: 0))
        p.closeSubpath()
        return p
    }
}
