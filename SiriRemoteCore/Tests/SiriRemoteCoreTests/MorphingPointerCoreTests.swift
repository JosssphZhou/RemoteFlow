import XCTest
@testable import SiriRemoteCore

final class MorphingPointerCoreTests: XCTestCase {
    func testClassifierDetectsExplicitButtonsAndNestedChildren() {
        let btn = PointerRect(x: 100, y: 50, width: 88, height: 32)
        let label = PointerRect(x: 112, y: 58, width: 60, height: 16)
        // Deep web/Electron nesting: StaticText -> Group -> Button
        let chain = [
            PointerAXNode(role: "AXStaticText", frame: label),
            PointerAXNode(role: "AXGroup", frame: btn),
            PointerAXNode(role: "AXButton", actions: ["AXPress"], frame: btn),
            PointerAXNode(role: "AXWindow", frame: PointerRect(x: 0, y: 0, width: 1400, height: 900))
        ]
        XCTAssertEqual(PointerTargetClassifier.classify(chain: chain), .button(btn))
    }

    func testClassifierDetectsSwiftUIAndCatalystPressableGroupsAndLabels() {
        let row = PointerRect(x: 20, y: 120, width: 240, height: 44)
        // Bloodline / SwiftUI pattern: AXGroup with AXPress
        let groupChain = [
            PointerAXNode(role: "AXGroup", actions: ["AXPress", "AXShowMenu"], frame: row),
            PointerAXNode(role: "AXScrollArea", frame: PointerRect(x: 0, y: 0, width: 300, height: 800))
        ]
        XCTAssertEqual(PointerTargetClassifier.classify(chain: groupChain), .button(row))

        // Messages Catalyst pattern: AXStaticText with AXPress
        let labelChain = [
            PointerAXNode(role: "AXStaticText", actions: ["AXPress"], frame: row)
        ]
        XCTAssertEqual(PointerTargetClassifier.classify(chain: labelChain), .button(row))

        // Context-menu-only AXGroup[AXShowMenu] (no AXPress) must NOT be treated as a button
        let menuOnly = [
            PointerAXNode(role: "AXGroup", actions: ["AXShowMenu"], frame: row)
        ]
        XCTAssertEqual(PointerTargetClassifier.classify(chain: menuOnly), .free)
    }

    func testClassifierIgnoresOversizedContainersAndDetectsTextInputs() {
        let huge = PointerRect(x: 0, y: 0, width: 1200, height: 800)
        XCTAssertEqual(
            PointerTargetClassifier.classify(chain: [
                PointerAXNode(role: "AXGroup", actions: ["AXPress"], frame: huge)
            ]),
            .free
        )

        let field = PointerRect(x: 40, y: 200, width: 400, height: 32)
        XCTAssertEqual(
            PointerTargetClassifier.classify(chain: [
                PointerAXNode(role: "AXTextField", actions: ["AXPress"], frame: field)
            ]),
            .textInput(field)
        )

        // Rich contenteditable composer with explicit text roleDescription or non-empty placeholder
        let composer = PointerRect(x: 100, y: 700, width: 735, height: 93)
        XCTAssertEqual(
            PointerTargetClassifier.classify(chain: [
                PointerAXNode(role: "AXGroup", roleDescription: "group", frame: PointerRect(x: 110, y: 710, width: 700, height: 24)),
                PointerAXNode(role: "AXGroup", roleDescription: "text entry area", frame: composer)
            ]),
            .textInput(composer)
        )

        // Plain AXGroup (like Chromium non-editable divs) must stay .free and never mimic a text box
        XCTAssertEqual(
            PointerTargetClassifier.classify(chain: [
                PointerAXNode(role: "AXGroup", roleDescription: "group", placeholder: "", frame: composer)
            ]),
            .free
        )

        // Button or pressable AXGroup nested inside a text box still wins as a button!
        let sendBtn = PointerRect(x: 780, y: 750, width: 32, height: 32)
        XCTAssertEqual(
            PointerTargetClassifier.classify(chain: [
                PointerAXNode(role: "AXGroup", actions: ["AXPress"], frame: sendBtn),
                PointerAXNode(role: "AXTextArea", frame: composer)
            ]),
            .button(sendBtn)
        )
    }

    func testStickyMagnetCapturesWideTextBoxNearEntryPointAndExitsVerticallyWithoutHorizontalJump() {
        var magnet = StickyPointerMagnet(stickiness: 28.0)
        let composer = PointerRect(x: 100, y: 700, width: 735, height: 93)
        let snap = magnet.offerTarget(.textInput(composer), now: 1.0, cursorX: 250, cursorY: 740)
        XCTAssertEqual(magnet.lockedTarget, .textInput(composer))
        XCTAssertEqual(snap?.x ?? 0, 250, accuracy: 1e-6)
        XCTAssertEqual(snap?.y ?? 0, 740, accuracy: 1e-6)

        // Pushing straight up past stickiness must exit directly above x=250 (not composer.midX=467.5).
        _ = magnet.processDelta(deltaX: 0, deltaY: -16, now: 1.05)
        if case .breakawayTo(let x, let y) = magnet.processDelta(deltaX: 0, deltaY: -16, now: 1.08) {
            XCTAssertEqual(x, 250, accuracy: 1e-6)
            XCTAssertLessThan(y, composer.y)
        } else {
            XCTFail("Expected vertical breakaway from wide composer")
        }
    }

    func testSlidersAreNotCenterSnappedAsButtons() {
        let slider = PointerRect(x: 40, y: 120, width: 220, height: 22)
        XCTAssertEqual(
            PointerTargetClassifier.classify(chain: [
                PointerAXNode(role: "AXSlider", frame: slider)
            ]),
            .free
        )
        // A slider advertising AXPress (or a pressable thumb inside AXSlider) must still stay .free.
        XCTAssertEqual(
            PointerTargetClassifier.classify(chain: [
                PointerAXNode(role: "AXSlider", actions: ["AXPress"], frame: slider)
            ]),
            .free
        )
        let thumb = PointerRect(x: 100, y: 121, width: 18, height: 20)
        XCTAssertEqual(
            PointerTargetClassifier.classify(chain: [
                PointerAXNode(role: "AXValueIndicator", actions: ["AXPress"], frame: thumb),
                PointerAXNode(role: "AXSlider", frame: slider)
            ]),
            .free
        )
    }

    func testCooldownSuppressesReverseProximityProbeAfterEightPointExit() {
        var magnet = StickyPointerMagnet(stickiness: 28.0, releaseCooldown: 0.30)
        let btn = PointerRect(x: 100, y: 100, width: 80, height: 32)
        XCTAssertNotNil(magnet.offerTarget(.button(btn), now: 1.0))

        // Slow breakaway (frameSpeed = 10 -> overshoot = 8pt -> exits at maxX + 8 = 188)
        _ = magnet.processDelta(deltaX: 10, deltaY: 0, now: 1.02)
        _ = magnet.processDelta(deltaX: 10, deltaY: 0, now: 1.04)
        guard case .breakawayTo(let exitX, let exitY) = magnet.processDelta(deltaX: 10, deltaY: 0, now: 1.06) else {
            return XCTFail("Expected slow breakaway")
        }
        XCTAssertEqual(exitX, btn.maxX + 8.0, accuracy: 1e-6)
        XCTAssertEqual(exitY, btn.midY, accuracy: 1e-6)

        // A 9pt reverse proximity probe from exitX lands back inside the escaped button (179 <= 180),
        // but cooldown must suppress both visual highlighting (`effectiveTarget`) and recapture (`offerTarget`).
        let reverseProbeX = exitX - 9.0
        XCTAssertTrue(btn.contains(x: reverseProbeX, y: exitY))
        XCTAssertTrue(magnet.isInCooldown(.button(btn), now: 1.10))
        XCTAssertEqual(magnet.effectiveTarget(.button(btn), now: 1.10), .free)
        XCTAssertNil(magnet.offerTarget(.button(btn), now: 1.10))

        // A different adjacent button during cooldown is NOT suppressed.
        let neighbor = PointerRect(x: 196, y: 100, width: 80, height: 32)
        XCTAssertEqual(magnet.effectiveTarget(.button(neighbor), now: 1.10), .button(neighbor))
        XCTAssertNotNil(magnet.offerTarget(.button(neighbor), now: 1.10))
    }

    func testFastReversalFlickExitsInFlickDirection() {
        let btn = PointerRect(x: 100, y: 100, width: 80, height: 32)

        // 13, 13, -24 leaves accumulated travel at +2, yet -24 triggers fast breakaway -> must exit LEFT.
        var magnetA = StickyPointerMagnet(stickiness: 28.0)
        XCTAssertNotNil(magnetA.offerTarget(.button(btn), now: 1.0))
        _ = magnetA.processDelta(deltaX: 13, deltaY: 0, now: 1.02)
        _ = magnetA.processDelta(deltaX: 13, deltaY: 0, now: 1.04)
        if case .breakawayTo(let x, let y) = magnetA.processDelta(deltaX: -24, deltaY: 0, now: 1.06) {
            XCTAssertLessThan(x, btn.x)
            XCTAssertEqual(y, btn.midY, accuracy: 1e-6)
        } else {
            XCTFail("Expected fast reversal breakaway to exit left")
        }

        // 12, 12, -24 leaves accumulated travel at 0 -> must still exit LEFT cleanly.
        var magnetB = StickyPointerMagnet(stickiness: 28.0)
        XCTAssertNotNil(magnetB.offerTarget(.button(btn), now: 1.0))
        _ = magnetB.processDelta(deltaX: 12, deltaY: 0, now: 1.02)
        _ = magnetB.processDelta(deltaX: 12, deltaY: 0, now: 1.04)
        if case .breakawayTo(let x, let y) = magnetB.processDelta(deltaX: -24, deltaY: 0, now: 1.06) {
            XCTAssertLessThan(x, btn.x)
            XCTAssertEqual(y, btn.midY, accuracy: 1e-6)
        } else {
            XCTFail("Expected zero-sum fast reversal breakaway to exit left")
        }
    }

    func testStickyMagnetCapturesHoldsAndBreaksAwayCleanly() {
        var magnet = StickyPointerMagnet(stickiness: 30.0, releaseCooldown: 0.30, maxParallax: 6.0)
        let btn = PointerRect(x: 100, y: 100, width: 80, height: 32)

        // Offer button -> snaps to center (140, 116)
        let snap = magnet.offerTarget(.button(btn), now: 1.0)
        XCTAssertEqual(snap?.x ?? 0, 140, accuracy: 1e-6)
        XCTAssertEqual(snap?.y ?? 0, 116, accuracy: 1e-6)
        XCTAssertEqual(magnet.lockedRect, btn)

        // Small thumb moves stay locked and produce parallax stretch
        if case .hold(let px, let py) = magnet.processDelta(deltaX: 8, deltaY: 0, now: 1.02) {
            XCTAssertGreaterThan(px, 0)
            XCTAssertEqual(py, 0, accuracy: 1e-6)
        } else {
            XCTFail("Expected magnetic hold on small move")
        }
        XCTAssertEqual(magnet.lockedRect, btn)

        // Lifting thumb clears escape stretch while keeping lock on the button
        magnet.noteTouchUp()
        XCTAssertEqual(magnet.lockedRect, btn)
        XCTAssertEqual(magnet.escapeX, 0, accuracy: 1e-6)

        // Pushing right past stickiness (30pt) pops free past the right edge (maxX = 180)
        _ = magnet.processDelta(deltaX: 16, deltaY: 0, now: 1.10)
        if case .breakawayTo(let x, let y) = magnet.processDelta(deltaX: 16, deltaY: 0, now: 1.12) {
            XCTAssertGreaterThan(x, btn.maxX)
            XCTAssertEqual(y, btn.midY, accuracy: 1e-6)
        } else {
            XCTFail("Expected breakaway once accumulated push crosses stickiness")
        }
        XCTAssertNil(magnet.lockedRect)

        // Same button cannot re-grab during cooldown
        XCTAssertNil(magnet.offerTarget(.button(btn), now: 1.25))

        // After cooldown expires, button can capture again
        XCTAssertNotNil(magnet.offerTarget(.button(btn), now: 1.50))
    }

    func testOffsetDisplaysSnapPartiallyVisibleControlInsideVisibleIntersection() {
        let primary = PointerRect(x: 0, y: 0, width: 1920, height: 1080)
        let secondary = PointerRect(x: 1920, y: 500, width: 1920, height: 1080)
        let displays = [primary, secondary]

        // Partially visible button whose raw center (1950, 216) lies in the dead zone above
        // the offset secondary display: must snap to the center of its primary intersection (1910, 216).
        let partialBtn = PointerRect(x: 1900, y: 200, width: 100, height: 32)
        var magnet = StickyPointerMagnet(stickiness: 28.0)
        let snap = magnet.offerTarget(.button(partialBtn), now: 1.0, displays: displays)
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.x ?? 0, 1910, accuracy: 1e-6)
        XCTAssertEqual(snap?.y ?? 0, 216, accuracy: 1e-6)
        XCTAssertTrue(partialBtn.contains(x: snap!.x, y: snap!.y))
        XCTAssertEqual(magnet.lockedRect, partialBtn)
        XCTAssertEqual(magnet.lockedAnchorX ?? 0, 1910, accuracy: 1e-6)

        // Completely off-display control in the dead zone must be rejected without locking.
        let offDisplayBtn = PointerRect(x: 1950, y: 200, width: 100, height: 32)
        var magnetOff = StickyPointerMagnet(stickiness: 28.0)
        XCTAssertNil(magnetOff.offerTarget(.button(offDisplayBtn), now: 1.0, displays: displays))
        XCTAssertNil(magnetOff.lockedRect)

        // Direct visibleSnapPoint call with an external preferred point on a display must not be
        // accepted for an off-display control, and must fall back to the visible intersection for a partial control.
        XCTAssertNil(offDisplayBtn.visibleSnapPoint(preferred: (1910, 216), displays: displays))
        let fallbackSnap = partialBtn.visibleSnapPoint(preferred: (100, 100), displays: displays)
        XCTAssertEqual(fallbackSnap?.x ?? 0, 1910, accuracy: 1e-6)
        XCTAssertEqual(fallbackSnap?.y ?? 0, 216, accuracy: 1e-6)

        // Half-open maxX / maxY boundaries touching display edge with zero visible intersection must return nil.
        let leftEdgeBtn = PointerRect(x: -80, y: 200, width: 80, height: 32)
        XCTAssertNil(leftEdgeBtn.visibleSnapPoint(preferred: (0, 216), displays: displays))
        let topEdgeBtn = PointerRect(x: 200, y: -32, width: 80, height: 32)
        XCTAssertNil(topEdgeBtn.visibleSnapPoint(preferred: (240, 0), displays: displays))

        // Direct PointerRect.contains uses CoreGraphics half-open [x, maxX) x [y, maxY) semantics.
        let box = PointerRect(x: 100, y: 200, width: 80, height: 32)
        XCTAssertTrue(box.contains(x: 100, y: 200))
        XCTAssertFalse(box.contains(x: box.maxX, y: box.midY))
        XCTAssertFalse(box.contains(x: box.midX, y: box.maxY))
    }

    func testZeroStickinessDisablesHold() {
        var magnet = StickyPointerMagnet(stickiness: 0)
        let btn = PointerRect(x: 100, y: 100, width: 80, height: 32)
        XCTAssertNil(magnet.offerTarget(.button(btn), now: 1.0))
        XCTAssertEqual(magnet.processDelta(deltaX: 5, deltaY: -3, now: 1.02), .freeMove(dx: 5, dy: -3))
    }

    func testNewPointerSettingsRoundTripThroughConfigWriter() throws {
        let base = try ConfigLoader.load(#"{ "settings": { "defaultMode": "global" }, "modes": { "global": {} } }"#)
        XCTAssertTrue(base.settings.morphingPointerEnabled)
        XCTAssertTrue(base.settings.hideCursorWhenMorphing)
        XCTAssertEqual(base.settings.pointerStickiness, 28.0, accuracy: 1e-6)
        XCTAssertTrue(base.settings.wheelMoveCursor)

        let updated = base.withSettingsUpdated { s in
            s.morphingPointerEnabled = false
            s.hideCursorWhenMorphing = false
            s.pointerStickiness = 42.0
            s.wheelMoveCursor = false
        }
        let reloaded = try ConfigLoader.load(try ConfigWriter.serialize(updated))
        XCTAssertFalse(reloaded.settings.morphingPointerEnabled)
        XCTAssertFalse(reloaded.settings.hideCursorWhenMorphing)
        XCTAssertEqual(reloaded.settings.pointerStickiness, 42.0, accuracy: 1e-6)
        XCTAssertFalse(reloaded.settings.wheelMoveCursor)
    }
}
