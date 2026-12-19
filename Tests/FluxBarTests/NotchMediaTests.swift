import Foundation
import Testing
import JavaScriptCore
@testable import FluxBar

struct NotchMediaTests {
    @Test func spotifyMillisecondsAndMusicSecondsAreNormalized() throws {
        let separator = "\u{1f}"
        let spotify = try #require(NotchMediaService.parsePlayer(["Track", "Artist", "235000", "42", "playing", "https://example.com/art.jpg"].joined(separator: separator), id: "com.spotify.client", name: "Spotify"))
        #expect(spotify.duration == 235)
        #expect(spotify.position == 42)
        #expect(spotify.playing)
        let music = try #require(NotchMediaService.parsePlayer(["Track", "Artist", "235", "42", "paused", ""].joined(separator: separator), id: "com.apple.Music", name: "Music"))
        #expect(music.duration == 235)
        #expect(!music.playing)
        #expect(NotchMediaService.parsePlayer("malformed", id: "x", name: "X") == nil)
    }
    @Test func browserSessionsKeepIndependentControlTargets() throws {
        let payload = #"{"url":"https://example.com/video","title":"Video","artist":"Channel","duration":120,"position":10,"playing":true}"#
        let sessions = NotchMediaService.parseBrowser("42\u{1f}1\u{1f}\(payload)\u{1e}42\u{1f}2\u{1f}\(payload)\u{1e}", id: "com.google.Chrome", name: "Chrome")
        #expect(sessions.count == 2)
        #expect(sessions[0].id != sessions[1].id)
        #expect(sessions[1].browserWindow == 42)
        #expect(sessions[1].browserTab == 2)
        #expect(sessions[1].browserURL == "https://example.com/video")
    }
    @Test func firefoxBridgeUsesFreshExplicitExtensionSnapshotsAndIndependentFrames() throws {
        let now = Date()
        let item: [String: Any] = ["window": 1, "tab": 2, "frame": 3, "url": "https://example.com/player", "title": "Browser track", "artist": "", "duration": 180, "position": 42, "playing": true]
        var state: [String: Any] = ["updatedAt": now.timeIntervalSince1970, "sessions": [item]]
        let session = try #require(NotchFirefoxBridge.parse(state, now: now).first)
        #expect(session.firefoxBridge)
        #expect(session.browserFrame == 3)
        #expect(session.artist == "example.com")
        #expect(session.playing && session.canSeek)
        #expect(session.position == 42)
        #expect(NotchFirefoxBridge.parse(state, now: now.addingTimeInterval(10)).isEmpty)
        state["sessions"] = [["window": 1, "tab": 2, "url": "file:///private/file", "title": "Rejected"]]
        #expect(NotchFirefoxBridge.parse(state, now: now).isEmpty)
    }
    @Test func browserFindsPlayingMediaInsteadOfFirstPausedElement() throws {
        let context = try #require(JSContext())
        context.evaluateScript("const paused={currentSrc:'ad',readyState:4,paused:true,ended:false,duration:30};const playing={currentSrc:'track',readyState:4,paused:false,ended:false,duration:180};const document={querySelectorAll:s=>s==='iframe'?[]:[paused,playing]};")
        let result = try #require(context.evaluateScript("(" + NotchMediaService.browserMediaSelection + ")===playing"))
        #expect(result.toBool())
        #expect(context.exception == nil)
    }
    @Test func interpolatedPlaybackClampsToTrackBounds() {
        let start = Date()
        let session = NotchMediaSession(id: "test", bundleID: "test", appName: "Test", title: "Track", artist: "Artist", duration: 100, position: 95, playing: true, sampledAt: start)
        #expect(session.position(at: start.addingTimeInterval(20)) == 100)
        #expect(session.position(at: start.addingTimeInterval(-200)) == 0)
    }
}
