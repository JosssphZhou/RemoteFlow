//
//  TuneSettings.swift
//  HyperVibe (settings UI)
//
//  UI-managed tuning values (cursor + circular scroll). Persisted in UserDefaults so the
//  Settings window is the source of truth; seeded once from the config file's settings.
//

import Foundation

struct TuneSettings: Codable, Equatable {
    var cursorSpeed: Double
    var cursorDeadzone: Double
    var accelMin: Double
    var accelMax: Double
    var accelLowSpeed: Double
    var accelHighSpeed: Double
    var clickRiseThreshold: Double
    var pressMoveMax: Double
    var holdThreshold: Double
    var holdThreshold2: Double
    var holdThreshold3: Double
    var holdCancelGrace: Double
    var doubleTapWindow: Double
    var spacesModeWindow: Double
    var findCursorEnabled: Bool
    var focusFollowsCursor: Bool
    var morphingPointerEnabled: Bool
    var hideCursorWhenMorphing: Bool
    var pointerStickiness: Double
    var wheelMoveCursor: Bool
    var circularEnabled: Bool
    var circularMinRadius: Double
    var circularStartThreshold: Double
    var circularPixelsPerRadian: Double
    var circularScrollEase: Double
    var circularInvert: Bool
    // Velocity gain for the wheel — see CircularScrollConfig for units (radians per frame).
    var circularAccelMin: Double
    var circularAccelMax: Double
    var circularAccelLowSpeed: Double
    var circularAccelHighSpeed: Double
    var circularAccelCurve: Double

    static let `default` = TuneSettings(
        cursorSpeed: 0.6, cursorDeadzone: 0.006, accelMin: 0.4, accelMax: 2.6,
        accelLowSpeed: 0.008, accelHighSpeed: 0.06, clickRiseThreshold: 0.1, pressMoveMax: 0.025,
        holdThreshold: 0.5, holdThreshold2: 1.0, holdThreshold3: 1.6, holdCancelGrace: 1.0,
        doubleTapWindow: 0.3, spacesModeWindow: 5.0, findCursorEnabled: true,
        focusFollowsCursor: false,
        morphingPointerEnabled: true, hideCursorWhenMorphing: true,
        pointerStickiness: 28.0, wheelMoveCursor: true,
        circularEnabled: true,
        circularMinRadius: 0.35, circularStartThreshold: 0.35, circularPixelsPerRadian: 75,
        circularScrollEase: 0.3, circularInvert: false,
        circularAccelMin: 1.0, circularAccelMax: 2.5,
        circularAccelLowSpeed: 0.010, circularAccelHighSpeed: 0.070,
        circularAccelCurve: 1.0)

    /// Seed from the config file's settings block (used on first run only).
    init(seed s: Config.Settings) {
        cursorSpeed = s.cursorSpeed
        cursorDeadzone = s.cursorDeadzone
        accelMin = s.accelMin
        accelMax = s.accelMax
        accelLowSpeed = s.accelLowSpeed
        accelHighSpeed = s.accelHighSpeed
        clickRiseThreshold = s.clickRiseThreshold
        pressMoveMax = s.pressMoveMax
        holdThreshold = s.holdThreshold
        holdThreshold2 = s.holdThreshold2
        holdThreshold3 = s.holdThreshold3
        holdCancelGrace = s.holdCancelGrace
        doubleTapWindow = s.doubleTapWindow
        spacesModeWindow = s.spacesModeWindow
        findCursorEnabled = s.findCursorEnabled
        focusFollowsCursor = s.focusFollowsCursor
        morphingPointerEnabled = s.morphingPointerEnabled
        hideCursorWhenMorphing = s.hideCursorWhenMorphing
        pointerStickiness = s.pointerStickiness
        wheelMoveCursor = s.wheelMoveCursor
        circularEnabled = s.circularScroll.enabled
        circularMinRadius = s.circularScroll.minRadius
        circularStartThreshold = s.circularScroll.startThreshold
        circularPixelsPerRadian = s.circularScroll.pixelsPerRadian
        circularScrollEase = s.circularScroll.scrollEase
        circularInvert = s.circularScroll.invert
        circularAccelMin = s.circularScroll.accelMin
        circularAccelMax = s.circularScroll.accelMax
        circularAccelLowSpeed = s.circularScroll.accelLowSpeed
        circularAccelHighSpeed = s.circularScroll.accelHighSpeed
        circularAccelCurve = s.circularScroll.accelCurve
    }

    init(cursorSpeed: Double, cursorDeadzone: Double, accelMin: Double, accelMax: Double,
         accelLowSpeed: Double, accelHighSpeed: Double, clickRiseThreshold: Double,
         pressMoveMax: Double, holdThreshold: Double, holdThreshold2: Double, holdThreshold3: Double,
         holdCancelGrace: Double,
         doubleTapWindow: Double,
         spacesModeWindow: Double, findCursorEnabled: Bool, focusFollowsCursor: Bool,
         morphingPointerEnabled: Bool = true, hideCursorWhenMorphing: Bool = true,
         pointerStickiness: Double = 28.0, wheelMoveCursor: Bool = true,
         circularEnabled: Bool,
         circularMinRadius: Double, circularStartThreshold: Double, circularPixelsPerRadian: Double,
         circularScrollEase: Double, circularInvert: Bool,
         circularAccelMin: Double, circularAccelMax: Double,
         circularAccelLowSpeed: Double, circularAccelHighSpeed: Double,
         circularAccelCurve: Double) {
        self.cursorSpeed = cursorSpeed
        self.cursorDeadzone = cursorDeadzone
        self.accelMin = accelMin
        self.accelMax = accelMax
        self.accelLowSpeed = accelLowSpeed
        self.accelHighSpeed = accelHighSpeed
        self.clickRiseThreshold = clickRiseThreshold
        self.pressMoveMax = pressMoveMax
        self.holdThreshold = holdThreshold
        self.holdThreshold2 = holdThreshold2
        self.holdThreshold3 = holdThreshold3
        self.holdCancelGrace = holdCancelGrace
        self.doubleTapWindow = doubleTapWindow
        self.spacesModeWindow = spacesModeWindow
        self.findCursorEnabled = findCursorEnabled
        self.focusFollowsCursor = focusFollowsCursor
        self.morphingPointerEnabled = morphingPointerEnabled
        self.hideCursorWhenMorphing = hideCursorWhenMorphing
        self.pointerStickiness = pointerStickiness
        self.wheelMoveCursor = wheelMoveCursor
        self.circularEnabled = circularEnabled
        self.circularMinRadius = circularMinRadius
        self.circularStartThreshold = circularStartThreshold
        self.circularPixelsPerRadian = circularPixelsPerRadian
        self.circularScrollEase = circularScrollEase
        self.circularInvert = circularInvert
        self.circularAccelMin = circularAccelMin
        self.circularAccelMax = circularAccelMax
        self.circularAccelLowSpeed = circularAccelLowSpeed
        self.circularAccelHighSpeed = circularAccelHighSpeed
        self.circularAccelCurve = circularAccelCurve
    }

    /// The SiriRemoteCore circular-scroll config this maps to.
    var circularConfig: CircularScrollConfig {
        CircularScrollConfig(
            enabled: circularEnabled,
            minRadius: circularMinRadius,
            startThreshold: circularStartThreshold,
            pixelsPerRadian: circularPixelsPerRadian,
            scrollEase: circularScrollEase,
            invert: circularInvert,
            accelMin: circularAccelMin,
            accelMax: circularAccelMax,
            accelLowSpeed: circularAccelLowSpeed,
            accelHighSpeed: circularAccelHighSpeed,
            accelCurve: circularAccelCurve)
    }

    var matchingPointerPreset: PointerPreset? {
        PointerPreset.matching(
            cursorSpeed: cursorSpeed,
            cursorDeadzone: cursorDeadzone,
            accelMin: accelMin,
            accelMax: accelMax,
            accelLowSpeed: accelLowSpeed,
            accelHighSpeed: accelHighSpeed
        )
    }

    mutating func apply(_ preset: PointerPreset) {
        let v = preset.values
        cursorSpeed = v.cursorSpeed
        cursorDeadzone = v.cursorDeadzone
        accelMin = v.accelMin
        accelMax = v.accelMax
        accelLowSpeed = v.accelLowSpeed
        accelHighSpeed = v.accelHighSpeed
    }

    mutating func resetPointer() {
        let d = TuneSettings.default
        cursorSpeed = d.cursorSpeed
        cursorDeadzone = d.cursorDeadzone
        accelMin = d.accelMin
        accelMax = d.accelMax
        accelLowSpeed = d.accelLowSpeed
        accelHighSpeed = d.accelHighSpeed
        clickRiseThreshold = d.clickRiseThreshold
        pressMoveMax = d.pressMoveMax
        findCursorEnabled = d.findCursorEnabled
        focusFollowsCursor = d.focusFollowsCursor
        morphingPointerEnabled = d.morphingPointerEnabled
        hideCursorWhenMorphing = d.hideCursorWhenMorphing
        pointerStickiness = d.pointerStickiness
        wheelMoveCursor = d.wheelMoveCursor
    }

    mutating func resetScroll() {
        let d = TuneSettings.default
        circularEnabled = d.circularEnabled
        circularMinRadius = d.circularMinRadius
        circularStartThreshold = d.circularStartThreshold
        circularPixelsPerRadian = d.circularPixelsPerRadian
        circularScrollEase = d.circularScrollEase
        circularInvert = d.circularInvert
        circularAccelMin = d.circularAccelMin
        circularAccelMax = d.circularAccelMax
        circularAccelLowSpeed = d.circularAccelLowSpeed
        circularAccelHighSpeed = d.circularAccelHighSpeed
        circularAccelCurve = d.circularAccelCurve
    }

    /// Applies only the fields that differ from `baseline` onto `settings`, so concurrent
    /// external edits to unrelated tuning fields (including individual circular-scroll fields)
    /// are preserved instead of overwritten.
    func applyChanges(from baseline: TuneSettings, onto s: inout Config.Settings) {
        if cursorSpeed != baseline.cursorSpeed { s.cursorSpeed = cursorSpeed }
        if cursorDeadzone != baseline.cursorDeadzone { s.cursorDeadzone = cursorDeadzone }
        if accelMin != baseline.accelMin { s.accelMin = accelMin }
        if accelMax != baseline.accelMax { s.accelMax = accelMax }
        if accelLowSpeed != baseline.accelLowSpeed { s.accelLowSpeed = accelLowSpeed }
        if accelHighSpeed != baseline.accelHighSpeed { s.accelHighSpeed = accelHighSpeed }
        if clickRiseThreshold != baseline.clickRiseThreshold { s.clickRiseThreshold = clickRiseThreshold }
        if pressMoveMax != baseline.pressMoveMax { s.pressMoveMax = pressMoveMax }
        if holdThreshold != baseline.holdThreshold { s.holdThreshold = holdThreshold }
        if holdThreshold2 != baseline.holdThreshold2 { s.holdThreshold2 = holdThreshold2 }
        if holdThreshold3 != baseline.holdThreshold3 { s.holdThreshold3 = holdThreshold3 }
        if holdCancelGrace != baseline.holdCancelGrace { s.holdCancelGrace = holdCancelGrace }
        if doubleTapWindow != baseline.doubleTapWindow { s.doubleTapWindow = doubleTapWindow }
        if spacesModeWindow != baseline.spacesModeWindow { s.spacesModeWindow = spacesModeWindow }
        if findCursorEnabled != baseline.findCursorEnabled { s.findCursorEnabled = findCursorEnabled }
        if focusFollowsCursor != baseline.focusFollowsCursor { s.focusFollowsCursor = focusFollowsCursor }
        if morphingPointerEnabled != baseline.morphingPointerEnabled { s.morphingPointerEnabled = morphingPointerEnabled }
        if hideCursorWhenMorphing != baseline.hideCursorWhenMorphing { s.hideCursorWhenMorphing = hideCursorWhenMorphing }
        if pointerStickiness != baseline.pointerStickiness { s.pointerStickiness = pointerStickiness }
        if wheelMoveCursor != baseline.wheelMoveCursor { s.wheelMoveCursor = wheelMoveCursor }
        if circularEnabled != baseline.circularEnabled { s.circularScroll.enabled = circularEnabled }
        if circularMinRadius != baseline.circularMinRadius { s.circularScroll.minRadius = circularMinRadius }
        if circularStartThreshold != baseline.circularStartThreshold { s.circularScroll.startThreshold = circularStartThreshold }
        if circularPixelsPerRadian != baseline.circularPixelsPerRadian { s.circularScroll.pixelsPerRadian = circularPixelsPerRadian }
        if circularScrollEase != baseline.circularScrollEase { s.circularScroll.scrollEase = circularScrollEase }
        if circularInvert != baseline.circularInvert { s.circularScroll.invert = circularInvert }
        if circularAccelMin != baseline.circularAccelMin { s.circularScroll.accelMin = circularAccelMin }
        if circularAccelMax != baseline.circularAccelMax { s.circularScroll.accelMax = circularAccelMax }
        if circularAccelLowSpeed != baseline.circularAccelLowSpeed { s.circularScroll.accelLowSpeed = circularAccelLowSpeed }
        if circularAccelHighSpeed != baseline.circularAccelHighSpeed { s.circularScroll.accelHighSpeed = circularAccelHighSpeed }
        if circularAccelCurve != baseline.circularAccelCurve { s.circularScroll.accelCurve = circularAccelCurve }

        // Reconcile coupled monotonic thresholds after field-level merging so concurrent local
        // and external edits can never produce inverted or equal thresholds.
        let holdChanged = holdThreshold != baseline.holdThreshold
            || holdThreshold2 != baseline.holdThreshold2
            || holdThreshold3 != baseline.holdThreshold3
        if holdChanged {
            if holdThreshold2 != baseline.holdThreshold2 && holdThreshold == baseline.holdThreshold {
                if s.holdThreshold > s.holdThreshold2 - 0.1 {
                    s.holdThreshold = max(0.1, s.holdThreshold2 - 0.1)
                }
            }
            if holdThreshold3 != baseline.holdThreshold3 && holdThreshold2 == baseline.holdThreshold2 {
                if s.holdThreshold2 > s.holdThreshold3 - 0.1 {
                    s.holdThreshold2 = max(0.2, s.holdThreshold3 - 0.1)
                }
                if s.holdThreshold > s.holdThreshold2 - 0.1 {
                    s.holdThreshold = max(0.1, s.holdThreshold2 - 0.1)
                }
            }
            if s.holdThreshold2 < s.holdThreshold + 0.1 {
                s.holdThreshold2 = s.holdThreshold + 0.1
            }
            if s.holdThreshold3 < s.holdThreshold2 + 0.1 {
                s.holdThreshold3 = s.holdThreshold2 + 0.1
            }
        }

        let ptrAccelChanged = accelLowSpeed != baseline.accelLowSpeed
            || accelHighSpeed != baseline.accelHighSpeed
        if ptrAccelChanged {
            if accelHighSpeed != baseline.accelHighSpeed && accelLowSpeed == baseline.accelLowSpeed {
                if s.accelLowSpeed > s.accelHighSpeed - 0.004 {
                    s.accelLowSpeed = max(0.002, s.accelHighSpeed - 0.004)
                }
            }
            if s.accelHighSpeed < s.accelLowSpeed + 0.004 {
                s.accelHighSpeed = s.accelLowSpeed + 0.004
            }
        }

        let scrollAccelChanged = circularAccelLowSpeed != baseline.circularAccelLowSpeed
            || circularAccelHighSpeed != baseline.circularAccelHighSpeed
        if scrollAccelChanged {
            if circularAccelHighSpeed != baseline.circularAccelHighSpeed
                && circularAccelLowSpeed == baseline.circularAccelLowSpeed {
                if s.circularScroll.accelLowSpeed > s.circularScroll.accelHighSpeed - 0.005 {
                    s.circularScroll.accelLowSpeed = max(0.002, s.circularScroll.accelHighSpeed - 0.005)
                }
            }
            if s.circularScroll.accelHighSpeed < s.circularScroll.accelLowSpeed + 0.005 {
                s.circularScroll.accelHighSpeed = s.circularScroll.accelLowSpeed + 0.005
            }
        }
    }

    mutating func resetButtons() {
        let d = TuneSettings.default
        holdThreshold = d.holdThreshold
        holdThreshold2 = d.holdThreshold2
        holdThreshold3 = d.holdThreshold3
        holdCancelGrace = d.holdCancelGrace
        doubleTapWindow = d.doubleTapWindow
        spacesModeWindow = d.spacesModeWindow
    }
}
