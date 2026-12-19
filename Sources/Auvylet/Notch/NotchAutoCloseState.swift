import Foundation

/// Repeated motion outside the panel must not extend the close deadline.
struct NotchAutoCloseState {
    var delay: TimeInterval = 0.35
    private var exitedAt: TimeInterval?
    private var hasEntered = false

    mutating func reset() { exitedAt = nil; hasEntered = false }

    mutating func shouldClose(inside: Bool, blocked: Bool, uptime: TimeInterval) -> Bool {
        if inside { hasEntered = true; exitedAt = nil; return false }
        if blocked { exitedAt = nil; return false }
        guard hasEntered else { return false }
        guard let exitedAt else { self.exitedAt = uptime; return false }
        return uptime - exitedAt >= delay
    }
}
