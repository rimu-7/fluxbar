import Foundation
import Darwin
import ClipCore

@MainActor
enum TransientUIResources {
    private static var cleanup: Task<Void, Never>?

    static func cancelCleanup() {
        cleanup?.cancel()
        cleanup = nil
    }

    static func scheduleCleanup() {
        cancelCleanup()
        cleanup = Task {
            // Let AppKit drain its autorelease pool and finish detaching render layers.
            do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            guard !ControlCenterController.shared.isVisible, !StatusBarManager.shared.isPopoverShown else { return }
            await Task.detached(priority: .utility) {
                autoreleasepool {
                    DatabaseManager.shared.shrinkMemory()
                    // Return unused allocator pages after UI teardown, rather than
                    // retaining the window's allocation high-water mark while idle.
                    _ = malloc_zone_pressure_relief(nil, 0)
                }
            }.value
        }
    }
}
