//
//  MorphingPointer.swift
//  RemoteFlow
//
//  iPadOS-style morphing pointer overlay + universal Accessibility hit-testing +
//  sticky magnetic button hold. Renders a click-through frosted dot that snaps and
//  spring-morphs onto buttons, links, tabs, and pressable controls across native,
//  SwiftUI, Catalyst, and Electron/Chromium apps, holds the cursor centered with
//  elastic parallax while you push, and pops cleanly past the edge on breakaway.
//

import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import QuartzCore

final class MorphingPointerController {

    // MARK: - Configuration (updated live via applyTune)

    var enabled: Bool {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return storedEnabled
        }
        set {
            stateLock.lock()
            let changed = newValue != storedEnabled
            storedEnabled = newValue
            let running = isRunning
            if changed {
                generation &+= 1
                if !newValue {
                    remoteSessionActive = false
                    isDraggingActive = false
                    isScrollingActive = false
                    magnet.reset()
                    currentTarget = .free
                    clickPressed = false
                    clearPendingProbe()
                }
            }
            stateLock.unlock()

            guard changed else { return }
            if !newValue {
                dismissOverlayOnMain()
            } else if running {
                onMain { [weak self] in
                    guard let self, self.enabled,
                          let front = NSWorkspace.shared.frontmostApplication else { return }
                    let pid = front.processIdentifier
                    self.axQueue.async { [weak self] in
                        self?.ensureAppAccessibilityEnabled(pid: pid)
                    }
                }
            }
        }
    }

    var hideSystemCursor: Bool = true {
        didSet {
            guard hideSystemCursor != oldValue else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if !self.hideSystemCursor {
                    self.setSystemCursorHidden(false)
                } else if self.isVisible {
                    self.setSystemCursorHidden(true)
                }
            }
        }
    }

    /// Invoked on the main thread when physical pointer input or a remote click/tap should cancel
    /// any pending delayed Wheel cursor movement.
    var onCancelPendingWheel: (() -> Void)?

    /// Accumulated pixel push required to pop free of a locked button (0 = visual morph only).
    var stickiness: Double {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return magnet.stickiness
        }
        set {
            let disabled = newValue <= StickyPointerMagnet.minActiveStickiness
            stateLock.lock()
            magnet.stickiness = newValue
            if disabled {
                generation &+= 1
                magnet.reset()
                clearPendingProbe()
            }
            stateLock.unlock()
        }
    }

    // MARK: - Shared thread-safe state (read by 69Hz TouchHandler + axQueue + main animation loop)

    private let stateLock = NSLock()
    private var storedEnabled: Bool = true
    private var isRunning: Bool = false
    private var physicalMouseTapInstalled: Bool = false
    private var lastTapRetryUptime: TimeInterval = 0
    private var generation: UInt64 = 0
    private var wheelWarpGeneration: UInt64 = 0
    private var remoteSessionActive: Bool = false
    private var isDraggingActive: Bool = false
    private var isScrollingActive: Bool = false
    private var magnet = StickyPointerMagnet()
    private var currentTarget: PointerTargetKind = .free
    private var cursorQuartzPoint: CGPoint = .zero
    private var clickPressed: Bool = false
    private var activeTapClicks: Int = 0
    private var lastRemoteActivityUptime: TimeInterval = 0

    // MARK: - AX Background Probe (coalesced, latest-point-wins, never blocks TouchHandler or main)

    private let axQueue = DispatchQueue(label: "com.remoteflow.axProbe", qos: .userInteractive)
    private let probeLock = NSLock()
    private var probeInFlight = false
    private var trailingProbeScheduled = false
    private var pendingProbe: (point: CGPoint, generation: UInt64)?
    private var lastProbeUptime: TimeInterval = 0
    private let minProbeInterval: TimeInterval = 0.032
    private let systemWideAX = AXUIElementCreateSystemWide()
    /// PIDs for which AXManualAccessibility / AXEnhancedUserInterface reached a terminal result.
    private var axEnabledPIDs = Set<pid_t>()

    // MARK: - Overlay UI & Cursor Management (main thread only)

    private weak var cursorController: CursorController?
    private var window: NSWindow?
    private var overlayView: MorphingPointerView?
    private var renderTimer: Timer?
    private var physicalMouseTap: CFMachPort?
    private var physicalMouseRunLoopSource: CFRunLoopSource?
    private var appSwitchObserver: NSObjectProtocol?
    private var screenChangeObserver: NSObjectProtocol?
    private var isVisible = false
    private var cursorHideCount = 0
    private var loggedHideFailure = false
    private var loggedTapFailure = false
    private var cgsConfigured = false
    private var lastRenderUptime: TimeInterval = 0

    // Interpolated visual state (in Quartz top-left coordinates)
    private var animRect: CGRect = CGRect(x: 0, y: 0, width: 18, height: 18)
    private var animCornerRadius: CGFloat = 9
    private var animAlpha: CGFloat = 0
    private var animScale: CGFloat = 1.0
    private var pulseBoost: CGFloat = 0

    private let idleDismissDelay: TimeInterval = 2.6

    init(cursorController: CursorController) {
        self.cursorController = cursorController
    }

    deinit {
        stop()
    }

    func start() {
        stateLock.lock()
        isRunning = true
        let isEnabled = storedEnabled
        stateLock.unlock()

        onMain { [weak self] in
            guard let self else { return }
            self.enableBackgroundCursorControl()
            self.installPhysicalMouseTap()
            if self.appSwitchObserver == nil {
                self.appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.didActivateApplicationNotification,
                    object: nil, queue: .main
                ) { [weak self] notification in
                    guard let self else { return }
                    self.clearLockOnly()
                    if self.physicalMouseTap == nil {
                        self.installPhysicalMouseTap()
                    }
                    guard self.enabled,
                          let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                        return
                    }
                    let pid = app.processIdentifier
                    self.axQueue.async { [weak self] in
                        self?.ensureAppAccessibilityEnabled(pid: pid)
                    }
                }
            }
            if self.screenChangeObserver == nil {
                self.screenChangeObserver = NotificationCenter.default.addObserver(
                    forName: NSApplication.didChangeScreenParametersNotification,
                    object: nil, queue: .main
                ) { [weak self] _ in
                    self?.handleDisplayConfigurationChanged()
                }
            }
            if isEnabled && self.enabled, let front = NSWorkspace.shared.frontmostApplication {
                let pid = front.processIdentifier
                self.axQueue.async { [weak self] in
                    self?.ensureAppAccessibilityEnabled(pid: pid)
                }
            }
        }
    }

    func stop() {
        stateLock.lock()
        isRunning = false
        remoteSessionActive = false
        isDraggingActive = false
        isScrollingActive = false
        generation &+= 1
        wheelWarpGeneration &+= 1
        magnet.reset()
        currentTarget = .free
        clickPressed = false
        clearPendingProbe()
        stateLock.unlock()

        onMain { [weak self] in
            guard let self else { return }
            self.removePhysicalMouseTap()
            if let observer = self.appSwitchObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(observer)
                self.appSwitchObserver = nil
            }
            if let observer = self.screenChangeObserver {
                NotificationCenter.default.removeObserver(observer)
                self.screenChangeObserver = nil
            }
            self.renderTimer?.invalidate()
            self.renderTimer = nil
            self.isVisible = false
            self.window?.orderOut(nil)
            self.window = nil
            self.overlayView = nil
            self.setSystemCursorHidden(false)
        }
    }

    private func handleDisplayConfigurationChanged() {
        resetAndDismiss()
        onCancelPendingWheel?()
    }

    func resetAndDismiss() {
        stateLock.lock()
        remoteSessionActive = false
        isDraggingActive = false
        isScrollingActive = false
        generation &+= 1
        wheelWarpGeneration &+= 1
        magnet.reset()
        currentTarget = .free
        clickPressed = false
        clearPendingProbe()
        stateLock.unlock()
        dismissOverlayOnMain()
    }

    private func dismissOverlayOnMain() {
        onMain { [weak self] in
            guard let self else { return }
            self.isVisible = false
            self.animAlpha = 0
            self.renderTimer?.invalidate()
            self.renderTimer = nil
            self.window?.orderOut(nil)
            self.setSystemCursorHidden(false)
        }
    }

    func clearLockOnly() {
        stateLock.lock()
        generation &+= 1
        magnet.reset()
        currentTarget = .free
        clearPendingProbe()
        stateLock.unlock()
    }

    // MARK: - TouchHandler & RemoteInputHandler Hooks

    /// Processes a remote pointer movement delta (in screen pixels) on the 69Hz touch thread,
    /// applying sticky magnetic hold and clean edge breakaway when locked onto a button.
    func handleRemoteMoveDelta(deltaX: CGFloat, deltaY: CGFloat) {
        guard let cursor = cursorController else { return }

        let now = ProcessInfo.processInfo.systemUptime
        var probeRequest: (point: CGPoint, generation: UInt64, force: Bool)?
        var shouldShowOverlay = false
        var passthroughDisabled = false
        var shouldRetryTap = false

        stateLock.lock()
        isScrollingActive = false
        wheelWarpGeneration &+= 1
        let draggingNow = isDraggingActive || cursor.isDragging
        if !storedEnabled || !isRunning || !physicalMouseTapInstalled {
            passthroughDisabled = true
            if storedEnabled && isRunning && !physicalMouseTapInstalled && now - lastTapRetryUptime >= 2.0 {
                lastTapRetryUptime = now
                shouldRetryTap = true
            }
        } else if draggingNow {
            remoteSessionActive = true
            lastRemoteActivityUptime = now
            magnet.reset()
            currentTarget = .free
            generation &+= 1
            clearPendingProbe()
            if let pos = cursor.moveCursor(deltaX: deltaX, deltaY: deltaY) {
                cursorQuartzPoint = pos
                shouldShowOverlay = true
            } else if let current = CGEvent(source: nil)?.location {
                cursorQuartzPoint = current
                shouldShowOverlay = true
            }
        } else {
            remoteSessionActive = true
            lastRemoteActivityUptime = now
            let action = magnet.processDelta(deltaX: Double(deltaX), deltaY: Double(deltaY), now: now)
            switch action {
            case .freeMove(let dx, let dy):
                if let newPos = cursor.moveCursor(deltaX: CGFloat(dx), deltaY: CGFloat(dy)) {
                    cursorQuartzPoint = newPos
                    // When unlocked (e.g. stickiness off), drop any stale visual target as soon as
                    // movement leaves its rectangle so an invalidated probe never strands the highlight.
                    if let rect = currentTarget.stickyRect,
                       !rect.contains(x: Double(newPos.x), y: Double(newPos.y)) {
                        currentTarget = .free
                    }
                    generation &+= 1
                    probeRequest = (newPos, generation, false)
                    shouldShowOverlay = true
                }

            case .hold:
                // Stay anchored on the button; renderTick animates the elastic parallax stretch.
                shouldShowOverlay = true

            case .breakawayTo(let x, let y):
                currentTarget = .free
                generation &+= 1
                clearPendingProbe()
                if let exitPt = cursor.moveCursorTo(CGPoint(x: x, y: y)) {
                    cursorQuartzPoint = exitPt
                    probeRequest = (exitPt, generation, true)
                    shouldShowOverlay = true
                } else if let actual = CGEvent(source: nil)?.location {
                    cursorQuartzPoint = actual
                    probeRequest = (actual, generation, true)
                    shouldShowOverlay = true
                }
            }
        }
        stateLock.unlock()

        if passthroughDisabled {
            _ = cursor.moveCursor(deltaX: deltaX, deltaY: deltaY)
            if shouldRetryTap {
                onMain { [weak self] in self?.retryPhysicalMouseTapIfNeeded() }
            }
            return
        }
        if let req = probeRequest {
            scheduleAXProbe(at: req.point, generation: req.generation, force: req.force)
        }
        if shouldShowOverlay {
            onMain { [weak self] in self?.ensureVisible() }
        }
    }

    /// Issues a new thread-safe Wheel cursor warp generation token after ensuring the physical
    /// mouse event tap is installed. Returns `nil` if monitoring is unavailable so the caller
    /// skips scheduling a delayed Wheel warp that physical input could not cancel.
    func beginWheelWarpRequest() -> UInt64? {
        if Thread.isMainThread {
            retryPhysicalMouseTapIfNeeded()
        }
        stateLock.lock()
        guard physicalMouseTapInstalled else {
            let shouldRetry = isRunning
            stateLock.unlock()
            if shouldRetry && !Thread.isMainThread {
                onMain { [weak self] in self?.retryPhysicalMouseTapIfNeeded() }
            }
            return nil
        }
        wheelWarpGeneration &+= 1
        let token = wheelWarpGeneration
        stateLock.unlock()
        return token
    }

    /// Synchronously marks drag start/end so sticky drag invalidates outstanding AX probes before
    /// mouse-down posts and never warps or retains a stale target while the button is held down.
    func setDragging(_ dragging: Bool) {
        stateLock.lock()
        isDraggingActive = dragging
        if dragging {
            generation &+= 1
            wheelWarpGeneration &+= 1
            magnet.reset()
            currentTarget = .free
            clearPendingProbe()
        }
        stateLock.unlock()
    }

    /// Synchronously marks scrolling start/end so circular and two-finger scrolls clear locks,
    /// cancel pending Wheel cursor movement, and block delayed warps/probes while scrolling.
    func setScrolling(_ scrolling: Bool) {
        stateLock.lock()
        isScrollingActive = scrolling
        if scrolling {
            generation &+= 1
            wheelWarpGeneration &+= 1
            magnet.reset()
            currentTarget = .free
            clearPendingProbe()
        }
        stateLock.unlock()
        if scrolling {
            onMain { [weak self] in self?.onCancelPendingWheel?() }
        }
    }

    /// Called when fingers lift off the clickpad: preserves button lock for clean clicks while
    /// letting any elastic stretch settle back to center. Does not clear sticky drag state.
    func noteTouchUp() {
        stateLock.lock()
        isScrollingActive = false
        magnet.noteTouchUp()
        stateLock.unlock()
    }

    /// Atomically warps the cursor to `point` under `stateLock`, invalidates any stale AX probes,
    /// and summons & pulses the morphing dot if enabled and running (e.g. App Wheel switch).
    /// Returns nil without moving the cursor if dragging, clicking, tapping, scrolling, or a
    /// newer pointer/ownership event invalidated `requestGeneration`.
    @discardableResult
    func warpAndSummon(at point: CGPoint, requestGeneration: UInt64? = nil) -> CGPoint? {
        let now = ProcessInfo.processInfo.systemUptime
        var shouldShow = false

        stateLock.lock()
        guard physicalMouseTapInstalled,
              !isDraggingActive && !isScrollingActive && !clickPressed && activeTapClicks == 0 && cursorController?.isDragging != true else {
            let shouldRetry = isRunning && !physicalMouseTapInstalled
            stateLock.unlock()
            if shouldRetry {
                onMain { [weak self] in self?.retryPhysicalMouseTapIfNeeded() }
            }
            return nil
        }
        if let reqGen = requestGeneration, reqGen != wheelWarpGeneration {
            stateLock.unlock()
            return nil
        }
        guard let cursor = cursorController, let landed = cursor.moveCursorTo(point) else {
            stateLock.unlock()
            return nil
        }
        generation &+= 1
        magnet.reset()
        currentTarget = .free
        cursorQuartzPoint = landed
        if storedEnabled && isRunning {
            remoteSessionActive = true
            lastRemoteActivityUptime = now
            shouldShow = true
        }
        // Clear pending probes before releasing stateLock so a post-warp remote movement can
        // never have its newly queued probe discarded by this warp. Suppress automatic magnetic
        // relocation on the initial Wheel warp while keeping the summon pulse animation.
        clearPendingProbe()
        stateLock.unlock()

        if shouldShow {
            onMain { [weak self] in
                guard let self else { return }
                self.stateLock.lock()
                let active = self.storedEnabled && self.isRunning && self.remoteSessionActive
                self.stateLock.unlock()
                guard active else { return }
                self.animRect = CGRect(x: landed.x - 9, y: landed.y - 9, width: 18, height: 18)
                self.animCornerRadius = 9
                self.pulseBoost = 1.0
                self.ensureVisible()
            }
        }
        return landed
    }

    /// Tactile press compression on Select down/up. Pressing Select invalidates pending AX probes
    /// and cancels pending Wheel cursor warps so nothing moves the pointer before release.
    func setClickPressed(_ pressed: Bool) {
        stateLock.lock()
        clickPressed = pressed
        if pressed {
            generation &+= 1
            wheelWarpGeneration &+= 1
            lastRemoteActivityUptime = ProcessInfo.processInfo.systemUptime
            clearPendingProbe()
        }
        stateLock.unlock()
        if pressed {
            onMain { [weak self] in self?.onCancelPendingWheel?() }
        }
    }

    /// Called synchronously on the multitouch thread when a tap-to-click is accepted, invalidating
    /// pending AX probes and blocking AX/Wheel warps until `endTapClick()` runs after the click.
    func beginTapClick() {
        stateLock.lock()
        activeTapClicks += 1
        generation &+= 1
        wheelWarpGeneration &+= 1
        lastRemoteActivityUptime = ProcessInfo.processInfo.systemUptime
        clearPendingProbe()
        stateLock.unlock()
        onMain { [weak self] in self?.onCancelPendingWheel?() }
    }

    func endTapClick() {
        stateLock.lock()
        activeTapClicks = max(0, activeTapClicks - 1)
        stateLock.unlock()
    }

    // MARK: - Physical Mouse/Trackpad Detection (raw passive CGEventTap preserves eventSourceUserData)

    private func retryPhysicalMouseTapIfNeeded() {
        stateLock.lock()
        let running = isRunning
        stateLock.unlock()
        guard running, physicalMouseTap == nil else { return }
        installPhysicalMouseTap()
    }

    private func installPhysicalMouseTap() {
        guard physicalMouseTap == nil else { return }
        let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
            | (1 << CGEventType.leftMouseDragged.rawValue)
            | (1 << CGEventType.rightMouseDragged.rawValue)
            | (1 << CGEventType.otherMouseDragged.rawValue)
            | (1 << CGEventType.scrollWheel.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let controller = Unmanaged<MorphingPointerController>.fromOpaque(userInfo).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    controller.stateLock.lock()
                    controller.wheelWarpGeneration &+= 1
                    controller.stateLock.unlock()
                    controller.onCancelPendingWheel?()
                    if let t = controller.physicalMouseTap { CGEvent.tapEnable(tap: t, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                controller.handleRawMouseEvent(event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            stateLock.lock()
            physicalMouseTapInstalled = false
            stateLock.unlock()
            if !loggedTapFailure {
                loggedTapFailure = true
                rmDebug("⚠️ morphing pointer: physical mouse event tap failed to install; deferring takeover until permission is granted")
            }
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        physicalMouseTap = tap
        physicalMouseRunLoopSource = source
        loggedTapFailure = false
        stateLock.lock()
        if !physicalMouseTapInstalled {
            wheelWarpGeneration &+= 1
        }
        physicalMouseTapInstalled = true
        stateLock.unlock()
    }

    private func removePhysicalMouseTap() {
        stateLock.lock()
        physicalMouseTapInstalled = false
        stateLock.unlock()
        if let tap = physicalMouseTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            physicalMouseTap = nil
        }
        if let source = physicalMouseRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            physicalMouseRunLoopSource = nil
        }
    }

    private func handleRawMouseEvent(_ event: CGEvent) {
        if event.getIntegerValueField(.eventSourceUserData) == CursorController.syntheticEventTag {
            return
        }
        stateLock.lock()
        wheelWarpGeneration &+= 1
        let hasActiveRemoteState = remoteSessionActive
            || magnet.lockedTarget != .free
            || currentTarget != .free
            || isDraggingActive
        stateLock.unlock()
        onCancelPendingWheel?()
        guard isVisible || cursorHideCount > 0 || hasActiveRemoteState else { return }
        dismissForPhysicalMouse()
    }

    private func dismissForPhysicalMouse() {
        stateLock.lock()
        remoteSessionActive = false
        isDraggingActive = false
        isScrollingActive = false
        generation &+= 1
        wheelWarpGeneration &+= 1
        magnet.reset()
        currentTarget = .free
        clearPendingProbe()
        stateLock.unlock()

        isVisible = false
        setSystemCursorHidden(false)
        renderTimer?.invalidate()
        renderTimer = nil
        window?.orderOut(nil)
        animAlpha = 0
    }

    // MARK: - Background AX Hit-Testing & Electron/Chromium Unlock

    private func ensureAppAccessibilityEnabled(pid: pid_t) {
        guard pid > 0, enabled, !axEnabledPIDs.contains(pid) else { return }
        let appAX = AXUIElementCreateApplication(pid)
        // Standard macOS Accessibility flags that tell Electron / Chromium apps to expose full
        // DOM buttons, links, tabs, and inputs to AXUIElementCopyElementAtPosition.
        let manualErr = AXUIElementSetAttributeValue(appAX, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let enhancedErr = AXUIElementSetAttributeValue(appAX, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        let isTerminal: (AXError) -> Bool = { err in
            err == .success || err == .attributeUnsupported || err == .notImplemented
        }
        if isTerminal(manualErr) && isTerminal(enhancedErr) {
            axEnabledPIDs.insert(pid)
        }
    }

    private func clearPendingProbe() {
        probeLock.lock()
        pendingProbe = nil
        probeLock.unlock()
    }

    private func scheduleAXProbe(at point: CGPoint, generation: UInt64, force: Bool = false) {
        probeLock.lock()
        pendingProbe = (point, generation)
        let now = ProcessInfo.processInfo.systemUptime
        if probeInFlight {
            probeLock.unlock()
            return
        }
        let elapsed = now - lastProbeUptime
        if !force && elapsed < minProbeInterval {
            if !trailingProbeScheduled {
                trailingProbeScheduled = true
                let delay = max(0.001, minProbeInterval - elapsed)
                probeLock.unlock()
                axQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.runTrailingProbeIfNeeded()
                }
                return
            }
            probeLock.unlock()
            return
        }
        probeInFlight = true
        pendingProbe = nil
        lastProbeUptime = now
        probeLock.unlock()

        axQueue.async { [weak self] in
            self?.runAXProbe(at: point, generation: generation)
        }
    }

    private func runTrailingProbeIfNeeded() {
        probeLock.lock()
        trailingProbeScheduled = false
        guard !probeInFlight, let next = pendingProbe else {
            probeLock.unlock()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastProbeUptime
        if elapsed < minProbeInterval {
            trailingProbeScheduled = true
            let delay = max(0.001, minProbeInterval - elapsed)
            probeLock.unlock()
            axQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.runTrailingProbeIfNeeded()
            }
            return
        }
        probeInFlight = true
        pendingProbe = nil
        lastProbeUptime = now
        probeLock.unlock()

        runAXProbe(at: next.point, generation: next.generation)
    }

    private func runAXProbe(at point: CGPoint, generation probeGen: UInt64) {
        stateLock.lock()
        let stillValidBeforeIPC = storedEnabled && isRunning && physicalMouseTapInstalled && !isDraggingActive && !isScrollingActive && !clickPressed && activeTapClicks == 0 && generation == probeGen
        stateLock.unlock()

        if stillValidBeforeIPC {
            var resolved = probeTarget(at: point)

            // Proximity capture: when stickiness is enabled and the exact pixel is open space,
            // check 4 small nearby offsets so skimming near small toolbar/icon buttons still
            // catches and snaps onto them. Disabled when stickiness is off so visual highlights
            // never promise a click on an offset button the cursor didn't snap onto.
            if resolved == .free {
                stateLock.lock()
                let allowProximity = magnet.isActive
                stateLock.unlock()
                if allowProximity {
                    let offsets: [(CGFloat, CGFloat)] = [(0, -9), (0, 9), (-9, 0), (9, 0)]
                    for (ox, oy) in offsets {
                        stateLock.lock()
                        let keepGoing = storedEnabled && isRunning && physicalMouseTapInstalled && !isDraggingActive && !isScrollingActive && !clickPressed && activeTapClicks == 0 && generation == probeGen
                        stateLock.unlock()
                        guard keepGoing else { break }

                        let candidate = probeTarget(at: CGPoint(x: point.x + ox, y: point.y + oy))
                        if case .button(let rect) = candidate, rect.width <= 140, rect.height <= 80 {
                            let probeNow = ProcessInfo.processInfo.systemUptime
                            stateLock.lock()
                            let suppressed = magnet.isInCooldown(candidate, now: probeNow)
                            stateLock.unlock()
                            if suppressed { continue }
                            resolved = candidate
                            break
                        }
                    }
                }
            }

            let now = ProcessInfo.processInfo.systemUptime
            stateLock.lock()
            if storedEnabled && isRunning && physicalMouseTapInstalled && !isDraggingActive && !isScrollingActive && !clickPressed && activeTapClicks == 0 && generation == probeGen {
                let displays = (cursorController?.activeDisplayRects ?? []).map {
                    PointerRect(x: Double($0.origin.x), y: Double($0.origin.y),
                                width: Double($0.size.width), height: Double($0.size.height))
                }
                var effectiveResolved = magnet.effectiveTarget(resolved, now: now)
                if let rect = effectiveResolved.stickyRect,
                   rect.visibleSnapPoint(preferred: (rect.midX, rect.midY), displays: displays) == nil {
                    effectiveResolved = .free
                }
                currentTarget = effectiveResolved
                let snapPoint = magnet.offerTarget(effectiveResolved, now: now,
                                                   cursorX: Double(point.x), cursorY: Double(point.y),
                                                   displays: displays)
                if let snap = snapPoint, let rect = effectiveResolved.stickyRect, let cursor = cursorController {
                    // Serialize generation validation with the real cursor warp and verify the
                    // clamped destination stays inside the control even if displays just changed.
                    let expected = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
                    if let clampedSnap = cursor.moveCursorTo(CGPoint(x: snap.x, y: snap.y), keepingInside: expected) {
                        cursorQuartzPoint = clampedSnap
                    } else {
                        magnet.reset()
                        currentTarget = .free
                    }
                }
            }
            stateLock.unlock()
        }

        probeLock.lock()
        if let next = pendingProbe {
            let now = ProcessInfo.processInfo.systemUptime
            let elapsed = now - lastProbeUptime
            if elapsed >= minProbeInterval {
                pendingProbe = nil
                lastProbeUptime = now
                probeLock.unlock()
                axQueue.async { [weak self] in
                    self?.runAXProbe(at: next.point, generation: next.generation)
                }
            } else {
                probeInFlight = false
                if !trailingProbeScheduled {
                    trailingProbeScheduled = true
                    let delay = max(0.001, minProbeInterval - elapsed)
                    probeLock.unlock()
                    axQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
                        self?.runTrailingProbeIfNeeded()
                    }
                } else {
                    probeLock.unlock()
                }
            }
        } else {
            probeInFlight = false
            probeLock.unlock()
        }
    }

    private func probeTarget(at point: CGPoint) -> PointerTargetKind {
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWideAX, Float(point.x), Float(point.y), &element) == .success,
              let leaf = element else {
            return .free
        }

        // Ensure Electron/Chromium AX tree is awake for whichever app sits under the cursor.
        var pid: pid_t = 0
        if AXUIElementGetPid(leaf, &pid) == .success, pid > 0, !axEnabledPIDs.contains(pid) {
            ensureAppAccessibilityEnabled(pid: pid)
        }

        var chain: [PointerAXNode] = []
        chain.reserveCapacity(6)
        var cur: AXUIElement? = leaf
        for _ in 0..<6 {
            guard let el = cur else { break }
            let role = Self.axString(el, kAXRoleAttribute as CFString)
            let subrole = Self.axString(el, kAXSubroleAttribute as CFString)
            let roleDesc = Self.axString(el, kAXRoleDescriptionAttribute as CFString)
            let placeholder = Self.axString(el, "AXPlaceholderValue" as CFString)
            let actions = Self.axActions(el)
            let frame = Self.axRect(el)
            chain.append(PointerAXNode(role: role, subrole: subrole,
                                       roleDescription: roleDesc, placeholder: placeholder,
                                       actions: actions, frame: frame))
            if role == "AXWindow" || role == "AXApplication" { break }
            cur = Self.axParent(el)
        }

        return PointerTargetClassifier.classify(chain: chain)
    }

    private static func axString(_ el: AXUIElement, _ attr: CFString) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr, &ref) == .success else { return nil }
        return ref as? String
    }

    private static func axActions(_ el: AXUIElement) -> Set<String> {
        var names: CFArray?
        guard AXUIElementCopyActionNames(el, &names) == .success,
              let arr = names as? [String] else { return [] }
        return Set(arr)
    }

    private static func axParent(_ el: AXUIElement) -> AXUIElement? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &ref) == .success,
              let raw = ref, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(raw, to: AXUIElement.self)
    }

    private static func axRect(_ el: AXUIElement) -> PointerRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let pRaw = posRef, let sRaw = sizeRef,
              CFGetTypeID(pRaw) == AXValueGetTypeID(), CFGetTypeID(sRaw) == AXValueGetTypeID() else {
            return nil
        }
        var pos = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(pRaw, to: AXValue.self), .cgPoint, &pos),
              AXValueGetValue(unsafeBitCast(sRaw, to: AXValue.self), .cgSize, &size) else {
            return nil
        }
        return PointerRect(x: Double(pos.x), y: Double(pos.y), width: Double(size.width), height: Double(size.height))
    }

    // MARK: - Overlay Window & 60Hz Animation Loop (main thread)

    private func ensureVisible() {
        stateLock.lock()
        let active = storedEnabled && isRunning && physicalMouseTapInstalled && remoteSessionActive
        let pt = cursorQuartzPoint
        stateLock.unlock()
        guard active else { return }
        ensureWindow()
        if !isVisible {
            isVisible = true
            if animAlpha < 0.05 {
                animRect = CGRect(x: pt.x - 9, y: pt.y - 9, width: 18, height: 18)
                animCornerRadius = 9
            }
            window?.orderFrontRegardless()
            if hideSystemCursor {
                setSystemCursorHidden(true)
            }
            lastRenderUptime = ProcessInfo.processInfo.systemUptime
            startRenderTimer()
        }
    }

    private func ensureWindow() {
        guard window == nil else { return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 220, height: 120),
                         styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let view = MorphingPointerView(frame: NSRect(x: 0, y: 0, width: 220, height: 120))
        w.contentView = view
        window = w
        overlayView = view
    }

    private func startRenderTimer() {
        guard renderTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.renderTick()
        }
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
    }

    private func renderTick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.05, max(0.001, now - lastRenderUptime))
        lastRenderUptime = now

        stateLock.lock()
        let isEnabled = storedEnabled && isRunning && physicalMouseTapInstalled && remoteSessionActive
        let dragging = isDraggingActive || (cursorController?.isDragging ?? false)
        let lockedTarget = magnet.lockedTarget
        let parallax = magnet.currentParallax
        let target = currentTarget
        let pt = cursorQuartzPoint
        let pressed = clickPressed
        let lastActive = lastRemoteActivityUptime
        stateLock.unlock()

        let idleTime = now - lastActive
        let wantVisible = isEnabled && idleTime < idleDismissDelay

        // Compute target visual rectangle (Quartz top-left space) and corner radius.
        let desiredRect: CGRect
        let desiredRadius: CGFloat
        let visualStyle: MorphingPointerView.Style
        var caretLocalX: CGFloat? = nil

        let effectiveTarget: PointerTargetKind = dragging ? .free : (lockedTarget != .free ? lockedTarget : target)
        switch effectiveTarget {
        case .button(let r):
            let padX: CGFloat = 5
            let padY: CGFloat = 3
            let w = CGFloat(r.width) + padX * 2
            let h = CGFloat(r.height) + padY * 2
            let px: CGFloat
            let py: CGFloat
            if lockedTarget != .free {
                px = CGFloat(parallax.x)
                py = CGFloat(parallax.y)
            } else {
                let fracX = r.width > 1 ? max(-1, min(1, (Double(pt.x) - r.midX) / (r.width * 0.5))) : 0
                let fracY = r.height > 1 ? max(-1, min(1, (Double(pt.y) - r.midY) / (r.height * 0.5))) : 0
                px = CGFloat(fracX) * 2.5
                py = CGFloat(fracY) * 2.0
            }
            desiredRect = CGRect(x: CGFloat(r.x) - padX + px,
                                 y: CGFloat(r.y) - padY + py,
                                 width: w, height: h)
            desiredRadius = min(11, min(w, h) * 0.5)
            visualStyle = .button

        case .textInput(let r):
            let padX: CGFloat = 4
            let padY: CGFloat = 3
            let w = CGFloat(r.width) + padX * 2
            let h = CGFloat(r.height) + padY * 2
            let px = lockedTarget != .free ? CGFloat(parallax.x) * 0.65 : 0
            let py = lockedTarget != .free ? CGFloat(parallax.y) * 0.65 : 0
            desiredRect = CGRect(x: CGFloat(r.x) - padX + px,
                                 y: CGFloat(r.y) - padY + py,
                                 width: w, height: h)
            desiredRadius = min(10, min(w, h) * 0.45)
            visualStyle = .textInput
            let clampedX = min(max(pt.x, CGFloat(r.x) + 10), CGFloat(r.maxX) - 10)
            caretLocalX = clampedX - desiredRect.origin.x

        case .free:
            let side: CGFloat = 18 + pulseBoost * 10
            desiredRect = CGRect(x: pt.x - side * 0.5, y: pt.y - side * 0.5, width: side, height: side)
            desiredRadius = side * 0.5
            visualStyle = .dot
        }

        // Critically-damped exponential smoothing (60Hz buttery morph).
        let k = CGFloat(1.0 - exp(-dt * 26.0))
        let alphaK = CGFloat(1.0 - exp(-dt * (wantVisible ? 18.0 : 10.0)))
        animRect = CGRect(
            x: lerp(animRect.origin.x, desiredRect.origin.x, k),
            y: lerp(animRect.origin.y, desiredRect.origin.y, k),
            width: lerp(animRect.width, desiredRect.width, k),
            height: lerp(animRect.height, desiredRect.height, k)
        )
        animCornerRadius = lerp(animCornerRadius, desiredRadius, k)
        animAlpha = lerp(animAlpha, wantVisible ? 1.0 : 0.0, alphaK)
        let targetScale: CGFloat = pressed ? 0.90 : 1.0
        animScale = lerp(animScale, targetScale, CGFloat(1.0 - exp(-dt * 28.0)))
        pulseBoost = max(0, pulseBoost - CGFloat(dt * 3.2))

        if !wantVisible && animAlpha < 0.02 {
            stateLock.lock()
            let becameActive = storedEnabled && isRunning && physicalMouseTapInstalled && remoteSessionActive
                && (ProcessInfo.processInfo.systemUptime - lastRemoteActivityUptime) < idleDismissDelay
            if !becameActive {
                remoteSessionActive = false
                isDraggingActive = false
                generation &+= 1
                magnet.reset()
                currentTarget = .free
                clearPendingProbe()
            }
            stateLock.unlock()
            if becameActive { return }
            isVisible = false
            setSystemCursorHidden(false)
            renderTimer?.invalidate()
            renderTimer = nil
            window?.orderOut(nil)
            return
        }

        // Keep system cursor hidden if WindowServer/AppKit surfaced it while the dot is active.
        if wantVisible && hideSystemCursor && isSystemCursorVisible() {
            setSystemCursorHidden(true)
        }

        // Position overlay window around animRect (Quartz -> AppKit coordinate conversion).
        let pad: CGFloat = 28
        let winQuartz = animRect.insetBy(dx: -pad, dy: -pad)
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        let winAppKit = NSRect(
            x: winQuartz.origin.x,
            y: primaryHeight - (winQuartz.origin.y + winQuartz.height),
            width: winQuartz.width,
            height: winQuartz.height
        )
        window?.setFrame(winAppKit, display: false)

        let localRect = NSRect(x: pad, y: pad, width: animRect.width, height: animRect.height)
        overlayView?.update(
            shapeRect: localRect,
            cornerRadius: animCornerRadius,
            alpha: animAlpha,
            scale: animScale,
            caretX: caretLocalX.map { pad + $0 },
            style: visualStyle
        )
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    // MARK: - CoreGraphics Background Cursor Control

    private func enableBackgroundCursorControl() {
        typealias MainConnFn = @convention(c) () -> Int32
        typealias SetPropFn = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let handle = dlopen(nil, RTLD_LAZY)
            ?? dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)
        guard let handle,
              let connSym = dlsym(handle, "CGSMainConnectionID"),
              let setSym = dlsym(handle, "CGSSetConnectionProperty") else {
            if !cgsConfigured { rmDebug("⚠️ morphing pointer: CGS cursor symbols unavailable") }
            return
        }
        let mainConn = unsafeBitCast(connSym, to: MainConnFn.self)
        let setProp = unsafeBitCast(setSym, to: SetPropFn.self)
        let cid = mainConn()
        let rc = setProp(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        if !cgsConfigured {
            cgsConfigured = true
            rmDebug("🫧 morphing pointer: SetsCursorInBackground rc=\(rc)")
        }
    }

    private func isSystemCursorVisible() -> Bool {
        typealias VisibleFn = @convention(c) () -> Int32
        guard let handle = dlopen(nil, RTLD_LAZY)
                ?? dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let sym = dlsym(handle, "CGCursorIsVisible") else {
            return cursorHideCount == 0
        }
        return unsafeBitCast(sym, to: VisibleFn.self)() != 0
    }

    private func setSystemCursorHidden(_ hide: Bool) {
        if hide {
            guard cursorHideCount == 0 || (isSystemCursorVisible() && cursorHideCount < 4) else { return }
            enableBackgroundCursorControl()
            let rc = CGDisplayHideCursor(CGMainDisplayID())
            if rc == .success {
                cursorHideCount += 1
                loggedHideFailure = false
                if cursorHideCount == 1 {
                    rmDebug("🫧 cursor hidden: visible=\(isSystemCursorVisible())")
                }
            } else if !loggedHideFailure {
                loggedHideFailure = true
                rmDebug("⚠️ morphing pointer: CGDisplayHideCursor failed rc=\(rc.rawValue) hideCount=\(cursorHideCount)")
            }
        } else if cursorHideCount > 0 {
            loggedHideFailure = false
            let targetShows = cursorHideCount
            var remaining = targetShows
            for _ in 0..<targetShows {
                let rc = CGDisplayShowCursor(CGMainDisplayID())
                if rc == .success {
                    remaining -= 1
                } else {
                    rmDebug("⚠️ morphing pointer: CGDisplayShowCursor failed rc=\(rc.rawValue) remaining=\(remaining)")
                    break
                }
            }
            cursorHideCount = remaining
        } else {
            loggedHideFailure = false
        }
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}

// MARK: - GPU Layer View

private final class MorphingPointerView: NSView {
    enum Style { case dot, button, textInput }

    private let shapeLayer = CAShapeLayer()
    private let caretLayer = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = CGColor.clear

        shapeLayer.shadowColor = CGColor(red: 0, green: 0, blue: 0, alpha: 0.45)
        shapeLayer.shadowOffset = CGSize(width: 0, height: -1)
        shapeLayer.shadowRadius = 4
        shapeLayer.shadowOpacity = 1
        layer?.addSublayer(shapeLayer)

        caretLayer.fillColor = CGColor(red: 0.62, green: 0.88, blue: 1.0, alpha: 0.95)
        caretLayer.shadowColor = CGColor(red: 0.35, green: 0.72, blue: 1.0, alpha: 0.8)
        caretLayer.shadowOffset = .zero
        caretLayer.shadowRadius = 3
        caretLayer.shadowOpacity = 1
        layer?.addSublayer(caretLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func update(shapeRect: NSRect, cornerRadius: CGFloat, alpha: CGFloat,
                scale: CGFloat, caretX: CGFloat?, style: Style) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let scaledRect: NSRect
        if abs(scale - 1.0) > 0.001 {
            let dw = shapeRect.width * (1 - scale) * 0.5
            let dh = shapeRect.height * (1 - scale) * 0.5
            scaledRect = shapeRect.insetBy(dx: dw, dy: dh)
        } else {
            scaledRect = shapeRect
        }

        let r = min(cornerRadius, min(scaledRect.width, scaledRect.height) * 0.5)
        shapeLayer.path = CGPath(roundedRect: scaledRect, cornerWidth: r, cornerHeight: r, transform: nil)
        shapeLayer.opacity = Float(alpha)

        switch style {
        case .dot:
            shapeLayer.fillColor = CGColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 0.36)
            shapeLayer.strokeColor = CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.72)
            shapeLayer.lineWidth = 1.25

        case .button:
            shapeLayer.fillColor = CGColor(red: 0.65, green: 0.85, blue: 1.0, alpha: 0.18)
            shapeLayer.strokeColor = CGColor(red: 0.49, green: 0.79, blue: 1.0, alpha: 0.85)
            shapeLayer.lineWidth = 1.6

        case .textInput:
            shapeLayer.fillColor = CGColor(red: 0.38, green: 0.78, blue: 1.0, alpha: 0.11)
            shapeLayer.strokeColor = CGColor(red: 0.55, green: 0.86, blue: 1.0, alpha: 0.90)
            shapeLayer.lineWidth = 1.75
        }

        if style == .textInput {
            let cx = caretX ?? scaledRect.midX
            let caretH = min(22, max(12, scaledRect.height - 10))
            let caretW: CGFloat = 2.6
            let caretRect = NSRect(x: cx - caretW * 0.5, y: scaledRect.midY - caretH * 0.5,
                                   width: caretW, height: caretH)
            caretLayer.path = CGPath(roundedRect: caretRect, cornerWidth: 1.3, cornerHeight: 1.3, transform: nil)
            caretLayer.opacity = Float(alpha)
        } else {
            caretLayer.path = nil
            caretLayer.opacity = 0
        }

        CATransaction.commit()
    }
}
