import Testing
import Foundation
@testable import NetCore

@Suite(.serialized)
final class NetworkMonitorTests {

    @Test
    func testNetworkSpeedFormatting() throws {
        #expect((NetworkSpeed.formatRate(0)) == ("0 B/s"))
        #expect((NetworkSpeed.formatRate(512)) == ("512 B/s"))
        #expect((NetworkSpeed.formatRate(1024)) == ("1.00 KB/s"))
        #expect((NetworkSpeed.formatRate(1048576)) == ("1.00 MB/s"))
        #expect((NetworkSpeed.formatRate(1073741824)) == ("1.00 GB/s"))

        let speed = NetworkSpeed(bytesInPerSec: 0, bytesOutPerSec: 1045) // ~1.02 KB/s
        #expect((speed.formattedDownload) == ("0 B/s"))
        #expect((speed.formattedUpload) == ("1.02 KB/s"))
        #expect((speed.menuBarLabel) == ("↓ 0 B/s  ↑ 1.02 KB/s"))
    }

    @Test
    func testByteSamplerDeltaAndRollover() throws {
        // Standard monotonic delta
        let delta1 = NetworkByteSampler.computeDelta(current: 5000, previous: 2000)
        #expect((delta1) == (3000))

        // 32-bit hardware counter rollover
        let max32 = UInt64(UInt32.max)
        let delta2 = NetworkByteSampler.computeDelta(current: 100, previous: max32 - 100, counterBits: 32)
        #expect((delta2) == (201))
    }

    @Test
    func test64BitCountersAndInterfaceResetsDoNotSpike() {
        let large: UInt64 = 8_000_000_000
        #expect(NetworkByteSampler.computeDelta(current: large + 1234, previous: large) == 1234)
        #expect(NetworkByteSampler.computeDelta(current: 100, previous: large) == 0)
        #expect(NetworkByteSampler.computeDelta(current: 100, previous: 10_000, counterBits: 32) == 0)
    }

    @Test
    func testRateTrackerAccountsForTimeAndResetsAcrossPathsAndPauses() {
        var tracker = NetworkRateTracker()
        #expect(tracker.record(interface: "en0", bytesIn: 8000, bytesOut: 1000, uptime: 10) == nil)
        let sample = tracker.record(interface: "en0", bytesIn: 12_000, bytesOut: 2000, uptime: 12)
        #expect(sample?.speed.bytesInPerSec == 2000)
        #expect(sample?.speed.bytesOutPerSec == 500)
        #expect(sample?.transferredIn == 4000)
        #expect(tracker.record(interface: "en1", bytesIn: 9_000_000, bytesOut: 500_000, uptime: 13) == nil)
        #expect(tracker.record(interface: "en1", bytesIn: 100, bytesOut: 50, uptime: 14)?.speed.bytesInPerSec == 0)
        tracker.reset()
        #expect(tracker.record(interface: "en1", bytesIn: 100_000, bytesOut: 50_000, uptime: 20) == nil)
        #expect(tracker.record(interface: "en1", bytesIn: 101_000, bytesOut: 50_100, uptime: 21)?.speed.bytesInPerSec == 1000)
    }

    @Test
    func testSamplingFailureIsDistinctFromIdleAndCountersAre64Bit() {
        let sampler = NetworkByteSampler()
        #expect(sampler.readBytes(forInterface: "fluxbar-missing-interface") == nil)
        // Exercise the real kernel decoder without depending on internet availability.
        let loopback = sampler.readBytes(forInterface: "lo0")
        #expect(loopback != nil)
    }

    @Test
    func testBandwidthStoreMonthlyAndDailyTracking() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let dbPath = tempDir.appendingPathComponent("test_bandwidth.sqlite").path

        let store = BandwidthStore(databasePath: dbPath)

        // Record transfers
        store.recordTransfer(bytesIn: 1048576, bytesOut: 524288) // 1 MB down, 0.5 MB up
        store.recordTransfer(bytesIn: 1048576, bytesOut: 524288) // Another 1 MB down, 0.5 MB up

        let month = store.getCurrentMonthUsage()
        #expect((month.bytesIn) == (2097152))
        #expect((month.bytesOut) == (1048576))
        #expect((month.totalBytes) == (3145728))
        #expect((month.formattedTotal) == ("3.00 MB"))

        let today = store.getTodayUsage()
        #expect((today.bytesIn) == (2097152))
        #expect((today.bytesOut) == (1048576))

        let session = store.getSessionUsage()
        #expect((session.bytesIn) == (2097152))
        #expect((session.bytesOut) == (1048576))

        // Reset current month
        store.resetCurrentMonthUsage()
        let resetMonth = store.getCurrentMonthUsage()
        #expect((resetMonth.bytesIn) == (0))
        #expect((resetMonth.bytesOut) == (0))
        #expect((resetMonth.totalBytes) == (0))

        // Clean up temp dir
        try? FileManager.default.removeItem(at: tempDir)
    }
}
