import AppKit
import SwiftUI

struct NotchMediaView: View {
    @ObservedObject private var media = NotchMediaService.shared
    @ObservedObject private var system = NotchSystemMonitor.shared
    @State private var seeking = false
    @State private var seekPosition = 0.0
    @State private var showSources = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let session = media.selected {
                HStack(spacing: 16) {
                    NotchArtwork(session: session).frame(width: 88, height: 88)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(session.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        Text("\(session.artist) · \(session.appName)").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            VStack(spacing: 2) {
                                Slider(value: Binding(get: { seeking ? seekPosition : session.position(at: context.date) }, set: { seekPosition = $0 }), in: 0...max(1, session.duration), onEditingChanged: { editing in if editing { seekPosition = session.position(at: .now) }; seeking = editing; if !editing { media.control("seek", position: seekPosition) } }).tint(.white).disabled(!session.canSeek).accessibilityLabel("Playback position")
                                HStack { Text(Self.time(session.position(at: context.date))); Spacer(); Text(Self.time(session.duration)) }.font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)).monospacedDigit()
                            }
                        }
                        HStack(spacing: 22) {
                            control("Previous track", symbol: "backward.end.fill", action: "previous").disabled(!session.canSkipPrevious)
                            control(session.playing ? "Pause" : "Play", symbol: session.playing ? "pause.fill" : "play.fill", action: "playpause")
                            control("Next track", symbol: "forward.end.fill", action: "next").disabled(!session.canSkipNext)
                        }.font(.system(size: 16)).frame(maxWidth: .infinity)
                    }
                }
                if media.sessions.count > 1 {
                    HStack {
                        Button { media.advance(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous media app")
                        Spacer()
                        ForEach(media.sessions) { item in
                            Button { media.selectedID = item.id } label: { Circle().fill(item.id == session.id ? Color.white : Color.white.opacity(0.3)).frame(width: 6, height: 6) }.accessibilityLabel(item.appName + ": " + item.title)
                        }
                        Spacer()
                        Button { media.advance(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next media app")
                    }.font(.caption)
                }
            } else {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08))
                        Image(systemName: "music.note").font(.system(size: 22)).foregroundStyle(.white.opacity(0.75))
                    }.frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Media controls").font(.system(size: 14, weight: .semibold))
                        Text("Play, pause, skip tracks, and adjust volume across macOS.").font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 12) {
                        control("Previous track", symbol: "backward.end.fill", action: "previous")
                        control("Play or pause", symbol: "playpause.fill", action: "playpause")
                        control("Next track", symbol: "forward.end.fill", action: "next")
                    }.font(.system(size: 15))
                }
            }

            HStack(spacing: 10) {
                Button { system.toggleMute() } label: {
                    Image(systemName: system.muted || system.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 20)
                }.help(system.muted ? "Unmute" : "Mute").accessibilityLabel(system.muted ? "Unmute" : "Mute")
                Slider(
                    value: Binding(get: { min(1, max(0, system.volume)) }, set: { system.setVolume($0) }),
                    in: 0...1
                ).tint(.white).accessibilityLabel("System volume")
                Text("\(Int(min(1, max(0, system.volume)) * 100))%")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .monospacedDigit()
                    .frame(width: 34, alignment: .trailing)
            }

            HStack(spacing: 12) {
                Button { withAnimation(.easeOut(duration: 0.16)) { showSources.toggle() } } label: {
                    Label("Track info sources", systemImage: showSources ? "chevron.down" : "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }
                Spacer(minLength: 0)
                if media.enabled {
                    Button("Refresh", action: media.refresh)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .help("Read playing media again")
                }
            }

            if showSources {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 14) {
                        Toggle("Music, Spotify & VLC", isOn: $media.enabled)
                        Toggle("Browsers", isOn: $media.browserEnabled).disabled(!media.enabled)
                    }.toggleStyle(.checkbox).font(.caption).foregroundStyle(.white.opacity(0.75))
                    if media.enabled && media.browserEnabled {
                        HStack(spacing: 12) {
                            Button("Set up Firefox…", action: media.setupFirefox)
                            Button("Automation settings…") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                            }
                        }.font(.caption).foregroundStyle(.mint)
                        if let message = media.browserSetupMessage {
                            Text(message).font(.caption2).foregroundStyle(.white.opacity(0.7)).textSelection(.enabled)
                        }
                    }
                    if let error = media.error {
                        Text(error).font(.caption2).foregroundStyle(.orange).textSelection(.enabled)
                    }
                }
                .padding(.top, 2)
            }
        }
        .buttonStyle(.plain)
        .padding(16)
        .foregroundStyle(.white)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        .onAppear { media.start(); system.start() }
        .gesture(DragGesture(minimumDistance: 35).onEnded { if abs($0.translation.width) > abs($0.translation.height) { media.advance($0.translation.width < 0 ? 1 : -1) } })
        .background(MediaSwipeReader { media.advance($0) }.allowsHitTesting(false))
    }
    private func control(_ label: String, symbol: String, action: String) -> some View {
        Button { media.control(action) } label: { Image(systemName: symbol).frame(width: 30, height: 28).contentShape(Rectangle()) }.accessibilityLabel(label).help(label)
    }
    private static func time(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct NotchArtwork: View {
    @ObservedObject private var media = NotchMediaService.shared
    let session: NotchMediaSession
    var body: some View {
        Group {
            if let data = media.artwork[session.bundleID], let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let url = session.artworkURL, url.scheme == "https" {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { fallback }
            } else { fallback }
        }.clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityLabel("\(session.appName) artwork")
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
