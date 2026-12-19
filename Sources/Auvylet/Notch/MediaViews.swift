import AppKit
import SwiftUI

struct NotchMediaView: View {
    @ObservedObject private var media = NotchMediaService.shared
    @ObservedObject private var system = NotchSystemMonitor.shared
    @State private var seeking = false
    @State private var seekPosition = 0.0
    @State private var showSources = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let session = media.selected {
                HStack(spacing: 16) {
                    NotchArtwork(session: session)
                        .frame(width: 84, height: 84)
                        .shadow(color: .pink.opacity(0.25), radius: 12, y: 4)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .lineLimit(2)
                                Text("\(session.artist) · \(session.appName)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.white.opacity(0.68))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(session.playing ? "Playing" : "Paused")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(session.playing ? .mint : .white.opacity(0.65))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background((session.playing ? Color.mint.opacity(0.16) : Color.white.opacity(0.08)), in: Capsule())
                        }
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            VStack(spacing: 3) {
                                LiquidGlassBar(
                                    value: session.canSeek ? (seeking ? seekPosition : session.position(at: context.date)) / max(1, session.duration) : 0,
                                    colors: [.pink, .purple],
                                    enabled: session.canSeek
                                ) { fraction in
                                    seekPosition = fraction * max(1, session.duration)
                                    seeking = true
                                } onCommit: { fraction in
                                    seeking = false
                                    media.control("seek", position: fraction * max(1, session.duration))
                                }
                                HStack {
                                    Text(Self.time(session.position(at: context.date)))
                                    Spacer()
                                    Text(Self.time(session.duration))
                                }
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.55))
                                .monospacedDigit()
                            }
                        }
                        HStack(spacing: 18) {
                            transportButton("Previous track", symbol: "backward.fill", action: "previous", primary: false).disabled(!session.canSkipPrevious)
                            transportButton(session.playing ? "Pause" : "Play", symbol: session.playing ? "pause.fill" : "play.fill", action: "playpause", primary: true)
                            transportButton("Next track", symbol: "forward.fill", action: "next", primary: false).disabled(!session.canSkipNext)
                        }.frame(maxWidth: .infinity)
                    }
                }
                if media.sessions.count > 1 {
                    HStack(spacing: 8) {
                        Button { media.advance(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous media app")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(media.sessions) { item in
                                    let isCurrent = item.id == session.id
                                    Button { media.selectedID = item.id } label: {
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(item.playing ? Color.green : Color.white.opacity(0.35))
                                                .frame(width: 5, height: 5)
                                            Text(item.appName)
                                                .font(.system(size: 10.5, weight: isCurrent ? .semibold : .medium))
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(isCurrent ? Color.pink.opacity(0.22) : Color.white.opacity(0.07), in: Capsule())
                                        .overlay(Capsule().strokeBorder(isCurrent ? Color.pink.opacity(0.45) : Color.white.opacity(0.1), lineWidth: 0.6))
                                    }
                                    .accessibilityLabel("\(item.appName): \(item.title)")
                                }
                            }
                        }
                        Button { media.advance(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next media app")
                    }.font(.caption)
                }
            } else {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(colors: [.pink, .purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(.white.opacity(0.28), lineWidth: 0.8)
                        Image(systemName: "music.note")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 52, height: 52)
                    .shadow(color: .pink.opacity(0.32), radius: 10, y: 3)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Media Controls")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("System playback & volume")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.62))
                    }

                    Spacer(minLength: 8)

                    Spacer(minLength: 0)

            HStack(spacing: 10) {
                        transportButton("Previous track", symbol: "backward.fill", action: "previous", primary: false)
                        transportButton("Play or pause", symbol: "playpause.fill", action: "playpause", primary: true)
                        transportButton("Next track", symbol: "forward.fill", action: "next", primary: false)
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Button { system.toggleMute() } label: {
                    Image(systemName: system.muted || system.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(system.muted ? .orange : .white.opacity(0.82))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }.help(system.muted ? "Unmute" : "Mute").accessibilityLabel(system.muted ? "Unmute" : "Mute")

                LiquidGlassBar(
                    value: min(1, max(0, system.volume)),
                    colors: [.pink, .orange],
                    enabled: true
                ) { fraction in
                    system.setVolume(fraction)
                } onCommit: { fraction in
                    system.setVolume(fraction)
                }
                .accessibilityLabel("System volume")

                Text("\(Int(min(1, max(0, system.volume)) * 100))%")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Button { withAnimation(.easeOut(duration: 0.16)) { showSources.toggle() } } label: {
                    Label("Sources", systemImage: showSources ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.07), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 0.6))
                }
                Spacer(minLength: 0)
                if media.enabled {
                    Button(action: media.refresh) {
                        Label("Refresh", systemImage: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.mint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.mint.opacity(0.12), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.mint.opacity(0.25), lineWidth: 0.6))
                    }
                    .help("Read playing media again")
                }
            }

            if showSources {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        Toggle("Music, Spotify & VLC", isOn: $media.enabled)
                        Toggle("Browser tabs", isOn: $media.browserEnabled).disabled(!media.enabled)
                        Spacer(minLength: 0)
                        Button("Automation…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                        }
                        .font(.caption)
                        .foregroundStyle(.mint)
                    }
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.82))

                    if media.enabled && media.browserEnabled {
                        let browsers = media.installedBrowsers
                        if !browsers.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                                ForEach(browsers) { browser in
                                    let active = media.sessions.contains { $0.bundleID == browser.bundleID }
                                    let connectedGecko = browser.engine == .gecko && NotchFirefoxBridge.isConnected
                                    HStack(spacing: 8) {
                                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleID) {
                                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                                .resizable()
                                                .frame(width: 20, height: 20)
                                        }
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(browser.name)
                                                .font(.system(size: 11, weight: .semibold))
                                                .lineLimit(1)
                                            Text((active || connectedGecko) ? "Connected" : "Tap to setup")
                                                .font(.system(size: 9.5))
                                                .foregroundStyle((active || connectedGecko) ? .mint : .white.opacity(0.55))
                                        }
                                        Spacer(minLength: 4)
                                        Button((active || connectedGecko) ? "Check" : "Setup") {
                                            media.connectBrowser(browser)
                                        }
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.white.opacity(0.1), in: Capsule())
                                    }
                                    .padding(8)
                                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.6))
                                }
                            }
                        }

                        if let message = media.browserSetupMessage {
                            Text(message).font(.caption2).foregroundStyle(.white.opacity(0.72)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                        ForEach(media.browserStatus.sorted(by: { $0.key < $1.key }), id: \.key) { _, status in
                            Text(status).font(.caption2).foregroundStyle(.mint.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let error = media.error {
                        Text(error).font(.caption2).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
                .padding(.top, 4)
            }
        }
        .buttonStyle(.plain)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color.pink.opacity(0.14), Color.purple.opacity(0.08), Color.white.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
            }
        )
        .onAppear { media.start(); system.start() }
        .gesture(DragGesture(minimumDistance: 35).onEnded { if abs($0.translation.width) > abs($0.translation.height) { media.advance($0.translation.width < 0 ? 1 : -1) } })
        .background(MediaSwipeReader { media.advance($0) }.allowsHitTesting(false))
    }
    private func transportButton(_ label: String, symbol: String, action: String, primary: Bool) -> some View {
        Button { media.control(action) } label: {
            Image(systemName: symbol)
                .font(.system(size: primary ? 14 : 12, weight: .semibold))
                .foregroundStyle(primary ? .black : .white.opacity(0.9))
                .frame(width: primary ? 36 : 30, height: primary ? 36 : 30)
                .background(
                    LinearGradient(
                        colors: primary ? [.white, Color(white: 0.88)] : [Color.white.opacity(0.14), Color.white.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Circle()
                )
                .overlay(Circle().strokeBorder(.white.opacity(primary ? 0.5 : 0.16), lineWidth: 0.7))
        }
        .accessibilityLabel(label)
        .help(label)
    }
    private static func time(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct LiquidGlassBar: View {
    let value: Double
    let colors: [Color]
    let enabled: Bool
    let onDrag: (Double) -> Void
    let onCommit: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let clamped = min(1, max(0, value))
            let width = max(1, geo.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(8, width * clamped))
                    .shadow(color: colors.first?.opacity(0.4) ?? .clear, radius: 4)
            }
            .frame(height: 7)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard enabled else { return }
                        onDrag(min(1, max(0, drag.location.x / width)))
                    }
                    .onEnded { drag in
                        guard enabled else { return }
                        onCommit(min(1, max(0, drag.location.x / width)))
                    }
            )
        }
        .frame(height: 18)
    }
}

private struct NotchArtwork: View {
    @ObservedObject private var media = NotchMediaService.shared
    let session: NotchMediaSession
    var body: some View {
        GeometryReader { geo in
            Group {
                if let data = media.artwork[session.bundleID], let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                } else if let url = session.artworkURL, url.scheme == "https" {
                    AsyncImage(url: url) { image in
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                    } placeholder: {
                        fallback
                    }
                } else {
                    fallback
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityLabel("\(session.appName) artwork")
    }
    private var fallback: some View {
        ZStack {
            Color.white.opacity(0.1)
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: session.bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit().padding(8)
            } else { Image(systemName: "music.note").resizable().scaledToFit().padding(12).foregroundStyle(.white) }
        }
    }
}

struct NotchMediaCompactView: View {
    @ObservedObject private var media = NotchMediaService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if let session = media.sessions.first(where: { $0.playing }) {
            HStack(spacing: 8) {
                NotchArtwork(session: session).frame(width: 22, height: 22)
                if reduceMotion { Image(systemName: "waveform").foregroundStyle(.green) }
                else {
                    TimelineView(.animation(minimumInterval: 0.15, paused: !session.playing)) { context in
                        HStack(alignment: .center, spacing: 2) {
                            ForEach(0..<4) { i in
                                Capsule().fill(.green).frame(width: 2.5, height: 4 + 12 * abs(sin(context.date.timeIntervalSinceReferenceDate * 4 + Double(i) * 1.7)))
                            }
                        }.frame(height: 20)
                    }
                }
            }.accessibilityElement(children: .ignore).accessibilityLabel("Playing \(session.title) by \(session.artist)")
        }
    }
}

/// Horizontal trackpad gestures are consumed only while the pointer is over media.
private struct MediaSwipeReader: NSViewRepresentable {
    var onSwipe: (Int) -> Void
    func makeNSView(context: Context) -> SwipeView { let view = SwipeView(); view.onSwipe = onSwipe; return view }
    func updateNSView(_ view: SwipeView, context: Context) { view.onSwipe = onSwipe }
    final class SwipeView: NSView {
        var onSwipe: ((Int) -> Void)?
        private var monitor: Any?
        private var distance: CGFloat = 0
        private var fired = false
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .swipe]) { [weak self] event in
                guard let self, let window = self.window, event.window === window, self.bounds.contains(self.convert(event.locationInWindow, from: nil)), abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) || event.type == .swipe else { return event }
                if event.type == .swipe { self.onSwipe?(event.deltaX < 0 ? 1 : -1); return nil }
                if event.phase.contains(.began) { self.distance = 0; self.fired = false }
                self.distance += event.scrollingDeltaX
                if !self.fired, abs(self.distance) > 45 { self.fired = true; self.onSwipe?(self.distance < 0 ? 1 : -1) }
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) { self.distance = 0; self.fired = false }
                return nil
            }
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}
