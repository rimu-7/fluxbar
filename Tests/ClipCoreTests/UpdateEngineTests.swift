import Foundation
import Testing
@testable import ClipCore

@Suite(.serialized)
final class UpdateEngineTests {

    // MARK: - Versions

    @Test
    public func testVersionComparison() throws {
        #expect(AppVersion.isNewer("v1.2.1", than: "1.2.0"))
        #expect(AppVersion.isNewer("1.10.0", than: "1.9.9"))
        #expect(AppVersion.isNewer("2.0", than: "1.99.99"))
        #expect(AppVersion.isNewer("V1.3.0", than: "v1.2.9"))
        #expect(!(AppVersion.isNewer("v1.2.0", than: "1.2.0")))
        #expect(!(AppVersion.isNewer("1.2", than: "1.2.0")))
        #expect(!(AppVersion.isNewer("1.1.9", than: "1.2.0")))
        #expect(!(AppVersion.isNewer("1.2.0-beta", than: "1.2.0")))
        #expect((AppVersion.normalized(" v1.2.0 ")) == ("1.2.0"))
    }

    // MARK: - GitHub response

    private func releaseJSON(tag: String, prerelease: Bool = false, assets: [String] = ["FluxBar.zip", "FluxBar.zip.sha256", "FluxBar.dmg"]) -> Data {
        let assetJSON = assets.map {
            #"{"name":"\#($0)","size":5000000,"browser_download_url":"https://github.com/rimu-7/fluxbar/releases/download/\#(tag)/\#($0)"}"#
        }.joined(separator: ",")
        let json = #"""
        {"tag_name":"\#(tag)","name":"FluxBar","body":"## What's Changed\n* Fix battery limit","html_url":"https://github.com/rimu-7/fluxbar/releases/tag/\#(tag)",
         "published_at":"2026-10-28T14:27:26Z","draft":false,"prerelease":\#(prerelease),"assets":[\#(assetJSON)],"extra_field":123}
        """#
        return Data(json.utf8)
    }

    @Test
    public func testDecodesReleaseAndFindsAssets() throws {
        let release = try UpdateEngine.decodeRelease(releaseJSON(tag: "v1.2.1"))
        #expect((release.version) == ("1.2.1"))
        #expect((release.asset(named: "FluxBar.zip")?.size) == (5_000_000))
        #expect((release.publishedAt) != nil)

        let update = try UpdateEngine.update(from: release, currentVersion: "1.2.0")
        #expect((update?.version) == ("1.2.1"))
        #expect((update?.currentVersion) == ("1.2.0"))
        #expect((update?.checksum?.name) == ("FluxBar.zip.sha256"))
        #expect((update?.notes) == ("## What's Changed\n* Fix battery limit"))
    }

    @Test
    public func testNoUpdateWhenCurrentOrPrerelease() throws {
        let same = try UpdateEngine.decodeRelease(releaseJSON(tag: "v1.2.0"))
        #expect((try UpdateEngine.update(from: same, currentVersion: "1.2.0")) == nil)
        #expect((try UpdateEngine.update(from: same, currentVersion: "1.3.0")) == nil)

        let beta = try UpdateEngine.decodeRelease(releaseJSON(tag: "v2.0.0", prerelease: true))
        #expect((try UpdateEngine.update(from: beta, currentVersion: "1.2.0")) == nil)
    }

    @Test
    public func testMissingZipIsAnError() throws {
        let release = try UpdateEngine.decodeRelease(releaseJSON(tag: "v9.0.0", assets: ["unrelated.zip"]))
        do {
            _ = try UpdateEngine.update(from: release, currentVersion: "1.2.0")
            Issue.record("Expected missingAsset")
        } catch {
            #expect((error as? UpdateError) == (.missingAsset("Auvylet.zip or Auvylet.dmg (legacy FluxBar assets are also supported)")))
        }
    }

    @Test
    public func testChecksumParsingAndHashing() throws {
        let hash = String(repeating: "aB", count: 32)
        #expect((UpdateEngine.parseChecksum("\(hash)  FluxBar.zip\n")) == (hash.lowercased()))
        #expect((UpdateEngine.parseChecksum("not-a-hash  FluxBar.zip")) == nil)
        #expect((UpdateEngine.parseChecksum("")) == nil)

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fluxbar-hash-\(UUID().uuidString)")
        try Data("hello".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect((try UpdateEngine.sha256(of: file)) == ("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"))
    }

    @Test func rebrandedAssetsTakePriorityWithLegacyFallback() throws {
        let both = try UpdateEngine.decodeRelease(releaseJSON(tag: "v2.0.0", assets: ["FluxBar.zip", "Auvylet.zip", "Auvylet.zip.sha256"]))
        let available = try UpdateEngine.update(from: both, currentVersion: "1.4.0")
        let update = try #require(available)
        #expect(update.zip.name == "Auvylet.zip")
        #expect(update.checksum?.name == "Auvylet.zip.sha256")
        let legacy = try UpdateEngine.decodeRelease(releaseJSON(tag: "v2.0.0"))
        #expect(try UpdateEngine.update(from: legacy, currentVersion: "1.4.0")?.zip.name == "FluxBar.zip")
        let dmg = try UpdateEngine.decodeRelease(releaseJSON(tag: "v2.0.0", assets: ["Auvylet.dmg"]))
        #expect(try UpdateEngine.update(from: dmg, currentVersion: "1.4.0")?.zip.name == "Auvylet.dmg")
    }

    @Test func unpackedBundleAcceptsOnlyNewAndLegacyNames() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Other.app"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        do { _ = try UpdateEngine.unpackedApp(in: directory); Issue.record("Unrelated app should not be selected") }
        catch { #expect(error is UpdateError) }
        let legacy = directory.appendingPathComponent("FluxBar.app")
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        #expect(try UpdateEngine.unpackedApp(in: directory).path == legacy.path)
        let current = directory.appendingPathComponent("Auvylet.app")
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        #expect(try UpdateEngine.unpackedApp(in: directory).path == current.path)
    }

    // MARK: - Swap script

    /// Runs the real swap script on dummy bundles: waits for a process, swaps, trashes the old app.
    @Test
    public func testSwapScriptReplacesAppAfterProcessExits() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fluxbar-swap-\(UUID().uuidString)", isDirectory: true)
        let home = root.appendingPathComponent("home", isDirectory: true)
        let apps = root.appendingPathComponent("Apps With Spaces", isDirectory: true)
        let work = root.appendingPathComponent("work", isDirectory: true)
        try fm.createDirectory(at: home.appendingPathComponent(".Trash"), withIntermediateDirectories: true)
        try fm.createDirectory(at: apps, withIntermediateDirectories: true)
        try fm.createDirectory(at: work.appendingPathComponent("New/FluxBar.app"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let dest = apps.appendingPathComponent("FluxBar.app")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: dest.appendingPathComponent("marker"))
        let newApp = work.appendingPathComponent("New/FluxBar.app")
        try Data("new".utf8).write(to: newApp.appendingPathComponent("marker"))

        let script = work.appendingPathComponent("swap.sh")
        try UpdateEngine.swapScript.write(to: script, atomically: true, encoding: .utf8)

        // Stand-in for the running app: exits after ~0.5 s.
        let waiter = Process()
        waiter.executableURL = URL(fileURLWithPath: "/bin/sleep")
        waiter.arguments = ["0.5"]
        try waiter.run()

        let swap = Process()
        swap.executableURL = URL(fileURLWithPath: "/bin/bash")
        swap.arguments = [script.path, String(waiter.processIdentifier), newApp.path, dest.path, "0", work.path]
        swap.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        try swap.run()
        swap.waitUntilExit()
        waiter.waitUntilExit()

        #expect((swap.terminationStatus) == (0))
        #expect((try String(contentsOf: dest.appendingPathComponent("marker"), encoding: .utf8)) == ("new"))
        #expect(!(fm.fileExists(atPath: newApp.path)))
        #expect(!(fm.fileExists(atPath: work.path)), Comment(rawValue: "work folder is cleaned up on success"))
        let trashed = try fm.contentsOfDirectory(atPath: home.appendingPathComponent(".Trash").path)
        #expect((trashed.count) == (1))
        #expect(trashed.first?.hasPrefix("Auvylet ") ?? false)
        let leftovers = try fm.contentsOfDirectory(atPath: apps.path)
        #expect((leftovers) == (["FluxBar.app"]))
    }

    @Test
    public func testSwapScriptRestoresOldAppWhenNewOneIsMissing() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fluxbar-swap-\(UUID().uuidString)", isDirectory: true)
        let work = root.appendingPathComponent("work", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let dest = root.appendingPathComponent("FluxBar.app")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: dest.appendingPathComponent("marker"))

        let script = work.appendingPathComponent("swap.sh")
        try UpdateEngine.swapScript.write(to: script, atomically: true, encoding: .utf8)

        let swap = Process()
        swap.executableURL = URL(fileURLWithPath: "/bin/bash")
        swap.arguments = [script.path, "0", work.appendingPathComponent("missing.app").path, dest.path, "0", work.path]
        try swap.run()
        swap.waitUntilExit()

        #expect(swap.terminationStatus != 0)
        #expect((try String(contentsOf: dest.appendingPathComponent("marker"), encoding: .utf8)) == ("old"))
        #expect((try fm.contentsOfDirectory(atPath: root.path).sorted()) == (["FluxBar.app", "work"]))
    }

    @Test
    func testDMGFallbackAndArchivePreference() throws {
        let dmg = try UpdateEngine.decodeRelease(releaseJSON(tag: "v9.0.0", assets: ["FluxBar.dmg", "FluxBar.dmg.sha256"]))
        let update = try UpdateEngine.update(from: dmg, currentVersion: "1.0.0")
        #expect((update?.zip.name) == ("FluxBar.dmg"))
        #expect((update?.checksum?.name) == ("FluxBar.dmg.sha256"))
        let both = try UpdateEngine.decodeRelease(releaseJSON(tag: "v9.0.0"))
        #expect((try UpdateEngine.update(from: both, currentVersion: "1.0.0")?.zip.name) == ("FluxBar.zip"))
    }
    @Test
    func testSemanticPrereleaseAndMalformedVersions() {
        #expect(AppVersion.isNewer("1.2.0", than: "1.2.0-rc.1"))
        #expect(AppVersion.isNewer("1.2.0-rc.10", than: "1.2.0-rc.2"))
        #expect(!(AppVersion.isNewer("1.2.0-beta.2", than: "1.2.0-rc.1")))
        #expect(!(AppVersion.isNewer("9.invalid.0", than: "1.0.0")))
        #expect(!(AppVersion.isNewer("1.2.3+build.99", than: "1.2.3+build.1")))
    }

    @Test
    public func testInstallBlockers() throws {
        #expect((UpdateEngine.installBlocker(for: nil)) != nil)
        #expect((UpdateEngine.installBlocker(for: URL(fileURLWithPath: "/System/Applications/FluxBar.app"))) != nil)
        let writable = FileManager.default.temporaryDirectory.appendingPathComponent("FluxBar.app")
        #expect((UpdateEngine.installBlocker(for: writable)) == nil)
    }
}
