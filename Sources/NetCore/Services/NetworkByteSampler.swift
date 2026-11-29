import Darwin
import Foundation

/// Reads the kernel's 64-bit interface counters, rather than the wrapping 32-bit
/// counters exposed by getifaddrs on macOS.
public struct NetworkByteSampler: Sendable {
    public init() {}

    public func readBytes(forInterface targetName: String? = nil) -> (bytesIn: UInt64, bytesOut: UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var required = 0
        guard sysctl(&mib, u_int(mib.count), nil, &required, nil, 0) == 0, required > 0 else { return nil }
        // Interfaces can appear between sizing and reading (VPN, USB Ethernet).
        for _ in 0..<3 {
            var storage = Data(count: required)
            var actual = required
            let result = storage.withUnsafeMutableBytes { bytes in
                sysctl(&mib, u_int(mib.count), bytes.baseAddress, &actual, nil, 0)
            }
            if result != 0 {
                guard errno == ENOMEM else { return nil }
                required = max(required * 2, actual)
                continue
            }
            return storage.withUnsafeBytes { bytes in
                var offset = 0
                var totalIn: UInt64 = 0
                var totalOut: UInt64 = 0
                var found = false
                while offset + 4 <= actual {
                    let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                    guard length >= 4, offset + length <= actual else { return nil }
                    let kind = bytes.load(fromByteOffset: offset + 3, as: UInt8.self)
                    if kind == RTM_IFINFO2, length >= MemoryLayout<if_msghdr2>.size {
                        let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                        var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                        if if_indextoname(UInt32(header.ifm_index), &nameBuffer) != nil {
                            let name = String(cString: nameBuffer)
                            let eligible = targetName.map { name == $0 }
                                ?? (header.ifm_flags & IFF_UP != 0 && header.ifm_flags & IFF_LOOPBACK == 0)
                            if eligible {
                                found = true
                                totalIn &+= header.ifm_data.ifi_ibytes
                                totalOut &+= header.ifm_data.ifi_obytes
                            }
                        }
                    }
                    offset += length
                }
                return found ? (totalIn, totalOut) : nil
            }
        }
        return nil
    }

    /// Compatibility convenience for CLI callers that display zero when no interface exists.
    public func queryBytes(forInterface targetName: String? = nil) -> (bytesIn: UInt64, bytesOut: UInt64) {
        readBytes(forInterface: targetName) ?? (0, 0)
    }

    /// A falling 64-bit counter means the interface reset. Only legacy 32-bit
    /// counters near the wrap boundary should be interpreted as rollover.
    public static func computeDelta(current: UInt64, previous: UInt64, counterBits: Int = 64) -> UInt64 {
        if current >= previous { return current - previous }
        let max32 = UInt64(UInt32.max)
        if counterBits == 32, previous <= max32, previous > max32 * 3 / 4, current < max32 / 4 {
            return (max32 - previous) + current + 1
        }
        return 0
    }
}

/// A single baseline per selected interface. Time comes from systemUptime, so
/// clock corrections cannot produce false speeds or divide-by-zero spikes.
struct NetworkRateTracker {
    private var baseline: (interface: String, input: UInt64, output: UInt64, uptime: TimeInterval)?
    mutating func reset() { baseline = nil }

    mutating func record(interface: String, bytesIn: UInt64, bytesOut: UInt64, uptime: TimeInterval)
        -> (speed: NetworkSpeed, transferredIn: UInt64, transferredOut: UInt64)? {
        defer { baseline = (interface, bytesIn, bytesOut, uptime) }
        guard uptime.isFinite, let old = baseline, old.interface == interface,
              uptime > old.uptime else { return nil }
        let input = NetworkByteSampler.computeDelta(current: bytesIn, previous: old.input)
        let output = NetworkByteSampler.computeDelta(current: bytesOut, previous: old.output)
        let interval = uptime - old.uptime
        func rate(_ count: UInt64) -> UInt64 {
            let value = Double(count) / interval
            return value >= Double(UInt64.max) ? UInt64.max : UInt64(value)
        }
        return (NetworkSpeed(bytesInPerSec: rate(input), bytesOutPerSec: rate(output)), input, output)
    }
}
