import AppKit
import SwiftUI
import Combine
import ClipCore
import QuartzCore

/// Geometry is kept independent of AppKit screens so display changes can be tested.
struct NotchGeometry {
    let screenFrame: CGRect
    let cameraWidth: CGFloat
    let topInset: CGFloat
    let cameraCenterX: CGFloat?

    init(screenFrame: CGRect, cameraWidth: CGFloat, topInset: CGFloat, cameraCenterX: CGFloat? = nil) {
        self.screenFrame = screenFrame
        self.cameraWidth = cameraWidth
        self.topInset = topInset
        self.cameraCenterX = cameraCenterX
    }

    var restingSize: CGSize { CGSize(width: max(400, cameraWidth + 240), height: max(32, topInset) + 4) }
    /// Physical notch footprint when idle, with a comfortable hover target.
    var idleSize: CGSize { CGSize(width: topInset > 0 ? cameraWidth + 36 : 220, height: max(32, topInset)) }
    var expandedSize: CGSize { CGSize(width: min(980, screenFrame.width - 32), height: min(570, screenFrame.height - max(32, topInset) - 80)) }
    func expandedSize(for tab: NotchTab) -> CGSize {
        let maxWidth = screenFrame.width - 32
        let maxHeight = screenFrame.height - max(32, topInset) - 80
        let target: CGSize
        switch tab {
        case .home: target = CGSize(width: 800, height: 515)
        case .media: target = CGSize(width: 600, height: 375)
        case .caffeine: target = CGSize(width: 600, height: 310)
        case .clipboard: target = CGSize(width: 920, height: 545)
        case .timer: target = CGSize(width: 640, height: 475)
        case .notes: target = CGSize(width: 660, height: 455)
        case .shelf, .favorites, .events, .progress, .notifications, .battery, .menu, .settings:
            target = CGSize(width: 720, height: 480)
        }
        return CGSize(width: min(target.width, maxWidth), height: min(target.height, maxHeight))
    }
    func frame(for size: CGSize) -> CGRect {
        let centerX = cameraCenterX ?? screenFrame.midX
        let x = round(centerX - size.width / 2)
        let y = round(screenFrame.maxY - size.height)
        return CGRect(x: x, y: y, width: round(size.width), height: round(size.height))
    }
    static func read(_ screen: NSScreen) -> Self {
        let width: CGFloat
        let centerX: CGFloat?
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            width = right.minX - left.maxX
            centerX = (left.maxX + right.minX) / 2
        } else {
            width = 180
            centerX = screen.frame.midX
        }
        return Self(screenFrame: screen.frame, cameraWidth: max(120, width), topInset: screen.safeAreaInsets.top, cameraCenterX: centerX)
    }
}

enum NotchTab: String, CaseIterable, Identifiable {
    case home = "Home", clipboard = "Clipboard", media = "Media", notifications = "Notifications"
    case shelf = "Shelf", notes = "Note", timer = "Timer", favorites = "Favorites"
    case events = "Agenda", progress = "Progress", battery = "Battery", caffeine = "Keep Awake", menu = "Menu Bar", settings = "Settings"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: return "house"; case .clipboard: return "doc.on.clipboard"; case .media: return "play.rectangle"
        case .notifications: return "bell"; case .shelf: return "tray"; case .notes: return "note.text"
        case .timer: return "timer"; case .favorites: return "star"; case .events: return "calendar"
        case .progress: return "arrow.down.circle"; case .battery: return "battery.75"; case .caffeine: return "cup.and.saucer"
        case .menu: return "menubar.rectangle"; case .settings: return "gearshape"
        }
    }
    var accent: Color {
        switch self {
        case .home: return .mint
        case .clipboard: return .cyan
        case .media: return .pink
        case .notifications: return .orange
        case .shelf: return .indigo
        case .notes: return .yellow
        case .timer: return .orange
        case .favorites: return .yellow
        case .events: return .red
        case .progress: return .mint
        case .battery: return .green
        case .caffeine: return .orange
        case .menu, .settings: return .cyan
        }
    }
}

@MainActor
final class NotchController: NSObject, ObservableObject {
    static let shared = NotchController()
    @Published private(set) var expanded = false
    @Published var selectedTab: NotchTab = .home
    @Published var pinned = false
    var draggingFiles = false
    @Published private(set) var geometry = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900), cameraWidth: 180, topInset: 32)
    private var panel: NotchPanel?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var transitionTask: Task<Void, Never>?
    private var subscriptions = Set<AnyCancellable>()
    private var hoverSuppressedUntilExit = false
    private var pointerTimer: Timer?
    private var autoCloseState = NotchAutoCloseState()
    private var lastTargetFrame: CGRect?

    var isVisible: Bool { expanded }
    var hasCompactIndicators: Bool {
        NotchMediaService.shared.isPlaying
            || NotchTimerService.shared.compactText != nil
            || CaffeineManager.shared.isActive
            || NotchSystemMonitor.shared.cameraActive
            || NotchSystemMonitor.shared.microphoneActive
            || NotchNotificationStore.shared.banner != nil
            || NotchSystemMonitor.shared.hud != nil
            || NotchProgressStore.shared.items.contains(where: { $0.status == "running" })
    }
    var collapsedHeight: CGFloat {
        let base = max(28, geometry.topInset)
        let extra: CGFloat = NotchNotificationStore.shared.banner != nil ? 98
            : NotchSystemMonitor.shared.hud != nil ? 50 : 0
        return base + extra
    }
    var collapsedSize: CGSize {
        let width = hasCompactIndicators ? geometry.restingSize.width : geometry.idleSize.width
        return CGSize(width: width, height: collapsedHeight)
    }

    func start() {
        guard panel == nil else { return }
        let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)
        let hosting = NSHostingView(rootView: NotchRootView(controller: self))
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        panel.contentView = hosting
        self.panel = panel
        position()
        panel.orderFrontRegardless()
        NotchSystemMonitor.shared.start()
        NotchMediaService.shared.start()
        NotchNotificationStore.shared.start()
        NotchEventsStore.shared.start()
        NotchProgressStore.shared.start()
        _ = NotchShelfStore.shared
        NotchNotificationStore.shared.$banner.map { $0?.id }.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.resize(animated: true) }.store(in: &subscriptions)
        NotchSystemMonitor.shared.$hud.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.resize(animated: true) }.store(in: &subscriptions)
        NotchProgressStore.shared.$items.map { $0.contains(where: { $0.status == "running" }) }.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.resize(animated: true) }.store(in: &subscriptions)
        $selectedTab.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            guard self?.expanded == true else { return }
            self?.resize(animated: true)
        }.store(in: &subscriptions)
        NotchMediaService.shared.$sessions.map { $0.contains(where: \.playing) }.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            guard self?.expanded == false else { return }
            self?.resize(animated: true)
        }.store(in: &subscriptions)
        CaffeineManager.shared.$isActive.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            guard self?.expanded == false else { return }
            self?.resize(animated: true)
        }.store(in: &subscriptions)
        NotchTimerService.shared.$deadline.map { $0 != nil }.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            guard self?.expanded == false else { return }
            self?.resize(animated: true)
        }.store(in: &subscriptions)
        NotchTimerService.shared.$isRinging.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] ringing in
            guard ringing else { return }
            self?.open(.timer)
        }.store(in: &subscriptions)
        NotchSystemMonitor.shared.$cameraActive.dropFirst().removeDuplicates().receive(on: RunLoop.main).sink { active in
            if active { NotchNotificationStore.shared.post(id: "camera:\(Date().timeIntervalSince1970)", title: "Camera turned on", message: "An app is using your camera.") }
        }.store(in: &subscriptions)
        NotchSystemMonitor.shared.$microphoneActive.dropFirst().removeDuplicates().receive(on: RunLoop.main).sink { active in
            if active { NotchNotificationStore.shared.post(id: "microphone:\(Date().timeIntervalSince1970)", title: "Microphone turned on", message: NotchSystemMonitor.shared.microphoneApps.joined(separator: ", ").isEmpty ? "An app is using your microphone." : NotchSystemMonitor.shared.microphoneApps.joined(separator: ", ")) }
        }.store(in: &subscriptions)

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseDown, .rightMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            Task { @MainActor in self?.pointerChanged(click: event.type == .leftMouseDown || event.type == .rightMouseDown) }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.pointerChanged(click: event.type == .leftMouseDown || event.type == .rightMouseDown)
            return event
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.window === self.panel, event.keyCode == 53 else { return event }
            if self.selectedTab == .clipboard && (ClipBarViewModel.shared.selectionMode || !ClipBarViewModel.shared.selectedIDs.isEmpty) { return event }
            self.close(); return nil
        }) { monitors.append(monitor) }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.position() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .notchShelfDragDidBegin, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.transitionTask?.cancel(); self?.transitionTask = nil; self?.draggingFiles = true }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .notchShelfDragDidEnd, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.fileDragEnded() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.position(); self?.panel?.orderFrontRegardless(); NotchSystemMonitor.shared.start(); NotchMediaService.shared.start() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in NotchSystemMonitor.shared.stop(); NotchMediaService.shared.stop() }
        })
        $pinned.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            guard self?.expanded == true else { return }
            self?.pointerChanged()
        }.store(in: &subscriptions)
    }

    func open(_ tab: NotchTab? = nil, keyboard: Bool = false) {
        transitionTask?.cancel(); transitionTask = nil
        hoverSuppressedUntilExit = false
        if let tab { selectedTab = tab }
        guard let panel else { return }
        if !expanded {
            ClipboardPasteTarget.shared.rememberFrontmost()
            TransientUIResources.cancelCleanup()
            expanded = true
            autoCloseState.reset()
            startPointerTracking()
            PasteboardService.shared.checkForChanges()
            ClipBarViewModel.shared.setPopoverVisible(true)
            SpeedMeterViewModel.shared.setPopoverVisible(true)
            BatteryViewModel.shared.setPopoverVisible(true)
            resize(animated: true)
        }
        panel.orderFrontRegardless()
        if keyboard { panel.makeKey() }
    }

    func close() {
        transitionTask?.cancel(); transitionTask = nil
        guard expanded else { return }
        hoverSuppressedUntilExit = true
        pinned = false; expanded = false
        pointerTimer?.invalidate(); pointerTimer = nil
        autoCloseState.reset()
        panel?.resignKey()
        ClipBarViewModel.shared.setPopoverVisible(false)
        SpeedMeterViewModel.shared.setPopoverVisible(ControlCenterController.shared.isVisible)
        BatteryViewModel.shared.setPopoverVisible(ControlCenterController.shared.isVisible)
        ThumbnailCache.shared.clear()
        TransientUIResources.scheduleCleanup()
        resize(animated: true)
    }

    func stop() {
        transitionTask?.cancel()
        pointerTimer?.invalidate(); pointerTimer = nil
        monitors.forEach(NSEvent.removeMonitor); monitors.removeAll()
        for observer in observers { NotificationCenter.default.removeObserver(observer); NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers.removeAll()
        subscriptions.removeAll()
        NotchMediaService.shared.stop()
        NotchSystemMonitor.shared.stop()
        panel?.orderOut(nil); panel = nil
    }

    private func position() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else { return }
        geometry = .read(screen)
        resize(animated: false)
    }

    private func resize(animated: Bool) {
        guard let panel else { return }
        let size = expanded ? geometry.expandedSize(for: selectedTab) : collapsedSize
        let frame = geometry.frame(for: size)
        guard lastTargetFrame != frame else { return }
        lastTargetFrame = frame
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated && !reduceMotion else { panel.setFrame(frame, display: true); return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = expanded ? 0.22 : 0.18
            context.allowsImplicitAnimation = true
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().setFrame(frame, display: true)
        }
    }

    /// Sample while open even when another app stops delivering mouse events.
    private func startPointerTracking() {
        pointerTimer?.invalidate()
        pointerTimer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pointerChanged() }
        }
        if let pointerTimer { RunLoop.main.add(pointerTimer, forMode: .common) }
    }

    private func pointerChanged(click: Bool = false) {
        guard let panel else { return }
        let point = NSEvent.mouseLocation
        let target = expanded ? panel.frame : geometry.frame(for: collapsedSize).insetBy(dx: -28, dy: -10)
        let inside = target.contains(point)
        let blocked = pinned || draggingFiles || panel.attachedSheet != nil || NSApp.modalWindow != nil
        if !inside { hoverSuppressedUntilExit = false }
        if expanded {
            if click && !inside && !blocked { close(); return }
            if autoCloseState.shouldClose(inside: inside, blocked: blocked, uptime: ProcessInfo.processInfo.systemUptime) { close() }
            return
        }
        if inside {
            guard !hoverSuppressedUntilExit, UserDefaults.standard.object(forKey: "notch.hoverEnabled") as? Bool != false,
                  transitionTask == nil else { return }
            transitionTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds: 120_000_000) } catch { return }
                guard let self, self.geometry.frame(for: self.collapsedSize).insetBy(dx: -28, dy: -10).contains(NSEvent.mouseLocation) else {
                    self?.transitionTask = nil; return
                }
                self.open()
            }
        } else {
            transitionTask?.cancel(); transitionTask = nil
        }
    }

    func fileDragEnded() { draggingFiles = false; pointerChanged() }

    #if DEBUG
    func capture(to directory: URL, terminateAfter: Bool = false) {
        Task { @MainActor in
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for tab in NotchTab.allCases {
                    open(tab); pinned = true
                    // Build each review frame fresh: cacheDisplay on current macOS
                    // can omit unchanged SwiftUI layers from successive captures.
                    let hosting = NSHostingView(rootView: NotchRootView(controller: self))
                    hosting.sizingOptions = []
                    panel?.contentView = hosting
                    try await Task.sleep(nanoseconds: 500_000_000)
                    guard let panel, let view = panel.contentView else { continue }
                    view.layoutSubtreeIfNeeded()
                    try captureFrame(panel: panel, view: view, to: directory.appendingPathComponent("notch-\(tab.id).png"))
                }
                close()
                NotchNotificationStore.shared.post(id: "review-banner", title: "Auvylet is ready", message: "Hover to see your notifications. Click an alert to open its app.")
                try await Task.sleep(nanoseconds: 400_000_000)
                close()
                try await Task.sleep(nanoseconds: 300_000_000)
                if let panel, let view = panel.contentView {
                    try captureFrame(panel: panel, view: view, to: directory.appendingPathComponent("notch-banner.png"))
                }
                NotchNotificationStore.shared.dismissBanner()
                if terminateAfter { NSApp.terminate(nil) }
            } catch { NSLog("Notch capture: %@", error.localizedDescription) }
        }
    }

    private func captureFrame(panel: NSWindow, view: NSView, to url: URL) throws {
        // Capture only this process's panel. AppKit's cacheDisplay may omit
        // unchanged layer-backed SwiftUI content on current macOS releases.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l", String(panel.windowNumber), url.path]
        try process.run(); process.waitUntilExit()
        if process.terminationStatus != 0, let data = FluxUICapture.png(window: panel, view: view) { try data.write(to: url) }
    }
    #endif
}

private final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
