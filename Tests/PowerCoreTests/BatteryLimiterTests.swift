import Foundation
import Testing
@testable import PowerCore

@Suite(.serialized)
public final class BatteryLimiterTests {

    @Test
    public func testBatteryTelemetryCalculations() throws {
        let telemetry = BatteryTelemetry(
            percentage: 80,
            maxCapacity: 100,
            isCharging: true,
            isPluggedIn: true,
            isFullyCharged: false,
            amperage: 1800,
            voltage: 13000,
            wattage: 23.4,
            cycleCount: 221,
            designCapacity: 4629,
            fullChargeCapacity: 3917,
            healthPercentage: 84.6,
            temperature: 31.0,
            timeRemainingMinutes: 45,
            powerSource: "Power Adapter",
            adapterWatts: 100,
            adapterName: "pd charger",
            chargingState: .charging,
            isBypassed: false
        )

        #expect((telemetry.percentage) == (80))
        #expect(telemetry.isCharging)
        #expect(telemetry.isPluggedIn)
        #expect((telemetry.cycleCount) == (221))
        #expect((telemetry.adapterWatts) == (100))
        #expect((telemetry.healthPercentage) == (84.6))
        #expect((telemetry.formattedRemainingTime) == ("45m until full"))
        #expect((telemetry.menuBarTitle) == ("⚡️ 80%"))
    }

    @Test
    public func testBypassStateAndFormatting() throws {
        let bypassed = BatteryTelemetry(
            percentage: 80,
            isCharging: false,
            isPluggedIn: true,
            chargingState: .bypassed,
            isBypassed: true
        )

        #expect((bypassed.chargingState) == (.bypassed))
        #expect(bypassed.isBypassed)
        #expect((bypassed.menuBarTitle) == ("⚡️ 80% [AC]"))
        #expect((bypassed.menuBarSymbol) == ("bolt.shield.fill"))
        #expect((bypassed.formattedRemainingTime) == ("AC Power (Bypass Active)"))

        // Discharging on battery
        let discharging = BatteryTelemetry(
            percentage: 65,
            isCharging: false,
            isPluggedIn: false,
            timeRemainingMinutes: 195,
            chargingState: .discharging,
            isBypassed: false
        )
        #expect((discharging.menuBarTitle) == ("65%"))
        #expect((discharging.formattedRemainingTime) == ("3h 15m remaining"))
        #expect((discharging.menuBarSymbol) == ("battery.50"))
    }

    @Test
    public func testSMCFourCCEncoding() throws {
        let keyStr = "B0CT"
        let code = SMCService.fourCharCode(keyStr)
        let decoded = SMCService.codeToString(code)
        #expect((decoded) == (keyStr))

        let bcmStr = "B0CM"
        let bcmCode = SMCService.fourCharCode(bcmStr)
        #expect((SMCService.codeToString(bcmCode)) == (bcmStr))
    }

    @Test
    public func testChargeLimiterHysteresisLogic() throws {
        let limiter = ChargeLimiter(
            isLimiterEnabled: true,
            chargeLimit: 80,
            hysteresis: 2
        )

        // 1. Below limit (75% and charging on AC) -> Bypass must NOT be active
        let t1 = BatteryTelemetry(
            percentage: 75,
            isCharging: true,
            isPluggedIn: true,
            chargingState: .charging,
            isBypassed: false
        )
        limiter.evaluateCurrentState(telemetry: t1)
        #expect(!(limiter.isAdapterBypassActive))

        // 2. Reached limit (80% and on AC) -> Bypass MUST ENGAGE
        let t2 = BatteryTelemetry(
            percentage: 80,
            isCharging: true,
            isPluggedIn: true,
            chargingState: .charging,
            isBypassed: false
        )
        limiter.evaluateCurrentState(telemetry: t2)
        #expect(limiter.isAdapterBypassActive)

        // 3. Fluctuation within hysteresis (79% on AC) -> Bypass must REMAIN ACTIVE
        let t3 = BatteryTelemetry(
            percentage: 79,
            isCharging: false,
            isPluggedIn: true,
            chargingState: .bypassed,
            isBypassed: true
        )
        limiter.evaluateCurrentState(telemetry: t3)
        #expect(limiter.isAdapterBypassActive)

        // 4. Dips below hysteresis threshold (78% <= 80 - 2) -> Bypass must DISENGAGE to resume charging
        let t4 = BatteryTelemetry(
            percentage: 78,
            isCharging: false,
            isPluggedIn: true,
            chargingState: .bypassed,
            isBypassed: true
        )
        limiter.evaluateCurrentState(telemetry: t4)
        #expect(!(limiter.isAdapterBypassActive))

        // 5. Unplugged from AC -> Bypass must be disengaged
        let t5 = BatteryTelemetry(
            percentage: 85,
            isCharging: false,
            isPluggedIn: false,
            chargingState: .discharging,
            isBypassed: false
        )
        limiter.evaluateCurrentState(telemetry: t5)
        #expect(!(limiter.isAdapterBypassActive))
    }

    @Test
    public func testPowerSettingsPresets() throws {
        let presets = PowerSettings.availablePresets
        #expect(presets.contains(70))
        #expect(presets.contains(80))
        #expect(presets.contains(100))
        #expect((PowerSettings.default.chargeLimit) == (80))
        #expect(PowerSettings.default.isLimiterEnabled)
    }

    @Test
    public func testThermalCutoutGuard() throws {
        let limiter = ChargeLimiter(
            isLimiterEnabled: true,
            chargeLimit: 80,
            hysteresis: 3
        )

        // Normal temperature (32.0°C) below charge limit -> charging normally, bypass inactive
        let normalTelemetry = BatteryTelemetry(
            percentage: 60,
            isCharging: true,
            isPluggedIn: true,
            temperature: 32.0,
            chargingState: .charging,
            isBypassed: false
        )
        limiter.evaluateCurrentState(telemetry: normalTelemetry)
        #expect(!(limiter.isAdapterBypassActive))

        // Thermal surge (41.5°C > 40.0°C) -> Cutout must immediately engage bypass to stop charging
        let hotTelemetry = BatteryTelemetry(
            percentage: 60,
            isCharging: true,
            isPluggedIn: true,
            temperature: 41.5,
            chargingState: .charging,
            isBypassed: false
        )
        limiter.evaluateCurrentState(telemetry: hotTelemetry)
        #expect(limiter.isAdapterBypassActive, Comment(rawValue: "Thermal cutout guard must engage bypass when temperature > 40.0°C"))
    }

    @Test
    public func testSMCHardwareGenerationMatrix() throws {
        let m2Key = SMCService.fourCharCode("CHTE")
        #expect((SMCService.codeToString(m2Key)) == ("CHTE"))

        let m1Key = SMCService.fourCharCode("CH0B")
        #expect((SMCService.codeToString(m1Key)) == ("CH0B"))

        let intelKey = SMCService.fourCharCode("BCLM")
        #expect((SMCService.codeToString(intelKey)) == ("BCLM"))

        let magSafeKey = SMCService.fourCharCode("ACLC")
        #expect((SMCService.codeToString(magSafeKey)) == ("ACLC"))
    }

    @Test
    public func testActuatorCalledOnlyOnChangeAndRetriedOnFailure() throws {
        var calls: [Bool] = []
        var accept = false
        let limiter = ChargeLimiter(isLimiterEnabled: true, chargeLimit: 80, hysteresis: 3) { inhibit, _ in
            calls.append(inhibit)
            return accept
        }
        let atLimit = BatteryTelemetry(percentage: 80, isCharging: true, isPluggedIn: true, chargingState: .charging, isBypassed: false)

        // Write refused (not root): state must not flip, so the next event retries.
        limiter.evaluateCurrentState(telemetry: atLimit)
        #expect(!(limiter.isAdapterBypassActive))
        accept = true
        limiter.evaluateCurrentState(telemetry: atLimit)
        #expect(limiter.isAdapterBypassActive)
        // Same decision again: no extra hardware write.
        limiter.evaluateCurrentState(telemetry: atLimit)
        #expect((calls) == ([true, true]))
        // Reassert (after wake) writes even without a change.
        limiter.evaluateCurrentState(telemetry: atLimit, reassert: true)
        #expect((calls) == ([true, true, true]))
    }

    @Test
    public func testBelowLimitNeverPausesCharging() throws {
        let limiter = ChargeLimiter(isLimiterEnabled: true, chargeLimit: 80, hysteresis: 3)
        let low = BatteryTelemetry(percentage: 30, isCharging: true, isPluggedIn: true, chargingState: .charging, isBypassed: false)
        limiter.evaluateCurrentState(telemetry: low, reassert: true)
        #expect(!(limiter.isAdapterBypassActive), Comment(rawValue: "A limit of 80% must not stop charging at 30%"))
    }

    @Test
    public func testThermalPauseResumesWhenCool() throws {
        let limiter = ChargeLimiter(isLimiterEnabled: true, chargeLimit: 80, hysteresis: 3)
        func t(_ temp: Double) -> BatteryTelemetry {
            BatteryTelemetry(percentage: 60, isCharging: true, isPluggedIn: true, temperature: temp, chargingState: .charging, isBypassed: false)
        }
        limiter.evaluateCurrentState(telemetry: t(41))
        #expect(limiter.isAdapterBypassActive)
        limiter.evaluateCurrentState(telemetry: t(38.5))
        #expect(limiter.isAdapterBypassActive, Comment(rawValue: "Stays paused until it cools below the resume point"))
        limiter.evaluateCurrentState(telemetry: t(36))
        #expect(!(limiter.isAdapterBypassActive))
    }

    @Test
    public func testChargeLimitConfigRoundTripAndClamping() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fluxbar-config-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try ChargeLimitConfig(isEnabled: true, limit: 85, hysteresis: 4).save(to: url)
        #expect((ChargeLimitConfig.load(from: url)) == (ChargeLimitConfig(isEnabled: true, limit: 85, hysteresis: 4)))

        try Data(#"{"isEnabled":true,"limit":12,"hysteresis":99}"#.utf8).write(to: url)
        let clamped = ChargeLimitConfig.load(from: url)
        #expect((clamped?.limit) == (50))
        #expect((clamped?.hysteresis) == (10))
    }

    @Test
    public func testNativeLimitRoundsToSupportedValues() throws {
        let limits = [80, 85, 90, 95, 100]
        #expect((NativeChargeLimit.nearestSupported(50, in: limits)) == (80))
        #expect((NativeChargeLimit.nearestSupported(77, in: limits)) == (80))
        #expect((NativeChargeLimit.nearestSupported(82, in: limits)) == (80))
        #expect((NativeChargeLimit.nearestSupported(83, in: limits)) == (85))
        #expect((NativeChargeLimit.nearestSupported(90, in: limits)) == (90))
        #expect((NativeChargeLimit.nearestSupported(100, in: limits)) == (100))
        #expect((ChargeLimitMethod.macOS.minimumLimit) == (80))
        #expect((ChargeLimitMethod.helper.minimumLimit) == (50))
    }
}
