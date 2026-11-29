import Foundation
import Combine
import IOKit.pwr_mgt
import ClipCore
import PowerCore

/// Keeps the display awake while active, using a `PreventUserIdleDisplaySleep` power assertion.
///
/// The assertion is owned by this process: it is released on `deactivate()`, on app quit
/// (`AppDelegate.applicationWillTerminate`), and by the kernel automatically if FluxBar crashes,
/// so the Mac can never be left stuck awake.
@MainActor
public final class CaffeineManager: ObservableObject {
    public static let shared = CaffeineManager()

    /// Bind to this from SwiftUI. Setting it creates / releases the assertion.
    @Published public var isActive: Bool = false {
        didSet {
            guard isActive != oldValue else { return }
            isActive ? activate() : deactivate()
        }
    }

    /// When the current assertion was taken (nil while inactive).
    @Published public private(set) var activeSince: Date?

    @Published public private(set) var endsAt: Date?
    private var expiryTimer: Timer?
    private var batterySubscription: AnyCancellable?
    private var settingsSubscription: AnyCancellable?
    private var assertionID: IOPMAssertionID = IOPMAssertionID(kIOPMNullAssertionID)

    private init() {
        batterySubscription = BatteryMonitor.shared.telemetryPublisher.receive(on: RunLoop.main).sink { [weak self] telemetry in
            Task { @MainActor in
                let threshold = ClipBarViewModel.shared.settings.caffeineLowBattery
                if threshold > 0 && !telemetry.isPluggedIn && telemetry.percentage <= threshold { self?.releaseAssertion() }
            }
        }
        settingsSubscription = ClipBarViewModel.shared.$settings.sink { [weak self] settings in
            if !settings.isCaffeineEnabled { self?.releaseAssertion() }
        }
    }

    public func toggle() {
        isActive.toggle()
    }

    private func activate() {
        let settings = ClipBarViewModel.shared.settings
        guard settings.isCaffeineEnabled else { isActive = false; return }
        let telemetry = BatteryMonitor.shared.currentTelemetry
        guard settings.caffeineLowBattery == 0 || telemetry.isPluggedIn || telemetry.percentage > settings.caffeineLowBattery else { isActive = false; return }
        guard assertionID == IOPMAssertionID(kIOPMNullAssertionID) else { return }

        var newID = IOPMAssertionID(kIOPMNullAssertionID)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "FluxBar Caffeine is keeping the display awake" as CFString,
            &newID
        )

        if result == kIOReturnSuccess {
            assertionID = newID
            activeSince = Date()
            if settings.caffeineMinutes > 0 {
                endsAt = Date().addingTimeInterval(Double(settings.caffeineMinutes) * 60)
                let timer = Timer(timeInterval: Double(settings.caffeineMinutes) * 60, repeats: false) { [weak self] _ in
                    Task { @MainActor in self?.releaseAssertion() }
                }
                RunLoop.main.add(timer, forMode: .common)
                expiryTimer = timer
            }
        } else {
            print("Caffeine: failed to create power assertion (IOReturn \(result))")
            assertionID = IOPMAssertionID(kIOPMNullAssertionID)
            activeSince = nil
            // Reflect the failure back to the UI without re-entering activate().
            DispatchQueue.main.async { [weak self] in self?.isActive = false }
        }
    }

    private func deactivate() {
        releaseAssertion()
    }

    /// Releases the assertion if one is held. Safe to call any number of times.
    public func releaseAssertion() {
        if assertionID != IOPMAssertionID(kIOPMNullAssertionID) {
            IOPMAssertionRelease(assertionID)
            assertionID = IOPMAssertionID(kIOPMNullAssertionID)
        }
        expiryTimer?.invalidate(); expiryTimer = nil; endsAt = nil
        activeSince = nil
        if isActive { isActive = false }
    }
}
