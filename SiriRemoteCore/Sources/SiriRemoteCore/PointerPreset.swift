import Foundation

/// Curated pointer feel presets spanning slow fine control to rapid multi-display travel.
public enum PointerPreset: String, CaseIterable, Equatable, Sendable {
    case precise
    case balanced
    case fast

    public struct Values: Equatable, Sendable {
        public let cursorSpeed: Double
        public let cursorDeadzone: Double
        public let accelMin: Double
        public let accelMax: Double
        public let accelLowSpeed: Double
        public let accelHighSpeed: Double

        public init(cursorSpeed: Double, cursorDeadzone: Double,
                    accelMin: Double, accelMax: Double,
                    accelLowSpeed: Double, accelHighSpeed: Double) {
            self.cursorSpeed = cursorSpeed
            self.cursorDeadzone = cursorDeadzone
            self.accelMin = accelMin
            self.accelMax = accelMax
            self.accelLowSpeed = accelLowSpeed
            self.accelHighSpeed = accelHighSpeed
        }
    }

    public var values: Values {
        switch self {
        case .precise:
            return Values(
                cursorSpeed: 0.45,
                cursorDeadzone: 0.008,
                accelMin: 0.30,
                accelMax: 1.90,
                accelLowSpeed: 0.010,
                accelHighSpeed: 0.075
            )
        case .balanced:
            return Values(
                cursorSpeed: 0.60,
                cursorDeadzone: 0.006,
                accelMin: 0.40,
                accelMax: 2.60,
                accelLowSpeed: 0.008,
                accelHighSpeed: 0.060
            )
        case .fast:
            return Values(
                cursorSpeed: 1.05,
                cursorDeadzone: 0.004,
                accelMin: 0.55,
                accelMax: 3.40,
                accelLowSpeed: 0.006,
                accelHighSpeed: 0.048
            )
        }
    }

    public func apply(to settings: inout Config.Settings) {
        let v = values
        settings.cursorSpeed = v.cursorSpeed
        settings.cursorDeadzone = v.cursorDeadzone
        settings.accelMin = v.accelMin
        settings.accelMax = v.accelMax
        settings.accelLowSpeed = v.accelLowSpeed
        settings.accelHighSpeed = v.accelHighSpeed
    }

    public static func matching(cursorSpeed: Double, cursorDeadzone: Double,
                                accelMin: Double, accelMax: Double,
                                accelLowSpeed: Double, accelHighSpeed: Double,
                                tolerance: Double = 1e-4) -> PointerPreset? {
        allCases.first { preset in
            let v = preset.values
            return abs(cursorSpeed - v.cursorSpeed) <= tolerance
                && abs(cursorDeadzone - v.cursorDeadzone) <= tolerance
                && abs(accelMin - v.accelMin) <= tolerance
                && abs(accelMax - v.accelMax) <= tolerance
                && abs(accelLowSpeed - v.accelLowSpeed) <= tolerance
                && abs(accelHighSpeed - v.accelHighSpeed) <= tolerance
        }
    }

    /// Evaluates the smoothstep velocity gain used by both pointer acceleration and circular scroll.
    public static func velocityGain(speed: Double, accelMin: Double, accelMax: Double,
                                    lowSpeed: Double, highSpeed: Double,
                                    curve: Double = 1.0) -> Double {
        guard highSpeed > lowSpeed else { return speed < lowSpeed ? accelMin : accelMax }
        let x = min(max((speed - lowSpeed) / (highSpeed - lowSpeed), 0), 1)
        var t = x * x * (3 - 2 * x)
        if curve != 1, t > 0 { t = pow(t, curve) }
        return accelMin + (accelMax - accelMin) * t
    }
}
