import XCTest
@testable import SiriRemoteCore

final class PointerPresetTests: XCTestCase {
    func testPresetsHaveValidMonotonicOrdering() {
        for preset in PointerPreset.allCases {
            let v = preset.values
            XCTAssertGreaterThan(v.cursorSpeed, 0)
            XCTAssertGreaterThanOrEqual(v.cursorDeadzone, 0)
            XCTAssertLessThan(v.accelMin, v.accelMax, "\(preset) accelMin must be < accelMax")
            XCTAssertLessThan(v.accelLowSpeed, v.accelHighSpeed, "\(preset) lowSpeed must be < highSpeed")
        }
        XCTAssertLessThan(PointerPreset.precise.values.cursorSpeed, PointerPreset.balanced.values.cursorSpeed)
        XCTAssertLessThan(PointerPreset.balanced.values.cursorSpeed, PointerPreset.fast.values.cursorSpeed)
    }

    func testBalancedMatchesConfigDefaults() throws {
        let cfg = try ConfigLoader.load(#"{ "settings": { "defaultMode": "global" }, "modes": { "global": {} } }"#)
        let s = cfg.settings
        let matched = PointerPreset.matching(
            cursorSpeed: s.cursorSpeed,
            cursorDeadzone: s.cursorDeadzone,
            accelMin: s.accelMin,
            accelMax: s.accelMax,
            accelLowSpeed: s.accelLowSpeed,
            accelHighSpeed: s.accelHighSpeed
        )
        XCTAssertEqual(matched, .balanced)
    }

    func testApplyAndMatchRoundTripThroughConfigWriter() throws {
        let base = try ConfigLoader.load(#"{ "settings": { "defaultMode": "global" }, "modes": { "global": {} } }"#)
        for preset in PointerPreset.allCases {
            let updated = base.withSettingsUpdated { preset.apply(to: &$0) }
            let reloaded = try ConfigLoader.load(try ConfigWriter.serialize(updated))
            let s = reloaded.settings
            let matched = PointerPreset.matching(
                cursorSpeed: s.cursorSpeed,
                cursorDeadzone: s.cursorDeadzone,
                accelMin: s.accelMin,
                accelMax: s.accelMax,
                accelLowSpeed: s.accelLowSpeed,
                accelHighSpeed: s.accelHighSpeed
            )
            XCTAssertEqual(matched, preset)
        }
    }

    func testCustomValuesMatchNil() {
        let v = PointerPreset.balanced.values
        let matched = PointerPreset.matching(
            cursorSpeed: v.cursorSpeed + 0.15,
            cursorDeadzone: v.cursorDeadzone,
            accelMin: v.accelMin,
            accelMax: v.accelMax,
            accelLowSpeed: v.accelLowSpeed,
            accelHighSpeed: v.accelHighSpeed
        )
        XCTAssertNil(matched)
    }

    func testVelocityGainBoundsAndMidpoint() {
        let lo = PointerPreset.velocityGain(speed: 0.0, accelMin: 0.4, accelMax: 2.6, lowSpeed: 0.008, highSpeed: 0.06)
        let hi = PointerPreset.velocityGain(speed: 0.1, accelMin: 0.4, accelMax: 2.6, lowSpeed: 0.008, highSpeed: 0.06)
        let mid = PointerPreset.velocityGain(speed: 0.034, accelMin: 0.4, accelMax: 2.6, lowSpeed: 0.008, highSpeed: 0.06)
        XCTAssertEqual(lo, 0.4, accuracy: 1e-6)
        XCTAssertEqual(hi, 2.6, accuracy: 1e-6)
        XCTAssertEqual(mid, 1.5, accuracy: 1e-6)
    }
}
