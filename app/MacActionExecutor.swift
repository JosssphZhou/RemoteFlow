//
//  MacActionExecutor.swift
//  HyperVibe (config engine integration)
//
//  Bridges SiriRemoteCore `Action`s to real macOS effects (CGEvent, media keys,
//  app launch, shell, AppleScript). `Action`, `EventPayload`, `ActionExecutor`
//  come from SiriRemoteCore, compiled into this target by build.sh.
//

import Foundation
import AppKit
import ApplicationServices
import CoreGraphics

final class MacActionExecutor: ActionExecutor {
    /// Summon the radial launcher. A closure rather than a reference, so the executor stays free of
    /// anything that owns a window.
    var onAppWheel: (() -> Void)?
    /// Whether selecting an app from the wheel automatically moves the cursor into its window.
    var wheelMoveCursorEnabled: Bool = true {
        didSet {
            if !wheelMoveCursorEnabled {
                if Thread.isMainThread {
                    wheelCursor.cancel()
                } else {
                    DispatchQueue.main.async { [weak self] in self?.wheelCursor.cancel() }
                }
            }
        }
    }
    /// Invoked on main when a Wheel cursor follow begins, returning a thread-safe generation token
    /// validated atomically before any delayed warp can execute, or `nil` if monitoring is unavailable.
    var beginWheelCursorRequest: (() -> UInt64?)?
    /// Invoked on main with the target window center (Quartz top-left coordinates) and request
    /// generation once the app chosen from the wheel is active and its window frame is resolved.
    var onWheelCursorTarget: ((CGPoint, UInt64?) -> Void)?
    /// Wraps mapped mouse clicks (`click`, `rightclick`) so pending AX probes and delayed Wheel
    /// cursor warps are invalidated and suppressed through completion of the click.
    var runProtectedClick: ((() -> Void) -> Void)?

    private let media = MediaController()
    private let workflowExecutor: WorkflowIntentExecuting
    private let wheelFocus = WheelComposerFocus()
    private let wheelCursor = WheelCursorFollower()

    init(workflowExecutor: WorkflowIntentExecuting) {
        self.workflowExecutor = workflowExecutor
    }

    func cancelWheelFocus() {
        wheelFocus.cancel()
        wheelCursor.cancel()
    }

    /// Cancels only pending Wheel cursor auto-move without interrupting background app activation
    /// or composer focus for the chosen Wheel app.
    func cancelWheelCursor() {
        wheelCursor.cancel()
    }

    func executeFromWheel(_ action: Action) {
        wheelFocus.cancel()
        wheelCursor.cancel()
        guard case .launch(let app?, let url) = action else {
            execute(action, payload: nil)
            return
        }
        let location = ActionVisual.applicationURL(named: app)
        let bundle = location.flatMap { Bundle(url: $0)?.bundleIdentifier }

        if let location, let bundle,
           bundle == "org.example.team" || bundle == "com.openai.codex" {
            wheelFocus.open(location, bundle: bundle)
            if let url, let target = URL(string: url) { NSWorkspace.shared.open(target) }
        } else {
            execute(action, payload: nil)
        }

        if wheelMoveCursorEnabled {
            let reqGen: UInt64?
            if let beginRequest = beginWheelCursorRequest {
                guard let token = beginRequest() else { return }
                reqGen = token
            } else {
                reqGen = nil
            }
            wheelCursor.follow(appName: app, appURL: location, bundleID: bundle) { [weak self] point in
                guard let self, self.wheelMoveCursorEnabled else { return }
                self.onWheelCursorTarget?(point, reqGen)
            }
        }
    }

    func execute(_ action: Action, payload: EventPayload?) {
        rmDebug("⚙️ action: \(action)")
        switch action {
        case .keystroke(let keys):
            Keys.synthesize(keys)
        case .workflow(let intent):
            let context = FrontmostAppContext(
                bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            )
            _ = workflowExecutor.execute(intent, phase: .tapped, context: context)
        case .media(let key):
            postMedia(key)
        case .mouse(let op):
            if (op == "click" || op == "rightclick"), let protect = runProtectedClick {
                protect { Mouse.perform(op, payload: payload) }
            } else {
                Mouse.perform(op, payload: payload)
            }
        case .launch(let app, let url):
            if let app = app {
                if let location = ActionVisual.applicationURL(named: app) {
                    NSWorkspace.shared.openApplication(at: location, configuration: NSWorkspace.OpenConfiguration())
                } else {
                    Shell.run("open -a \(shellQuote(app))")
                }
            }
            if let url = url, let u = URL(string: url) { NSWorkspace.shared.open(u) }
        case .shell(let command) where command.hasPrefix("# RemoteFlow keys: "):
            let keys = command.dropFirst("# RemoteFlow keys: ".count).split(separator:",").map(String.init)
            for key in keys { Keys.synthesize(key) }
        case .shell(let command):
            Shell.run(command)
        case .applescript(let script):
            AppleScriptRunner.run(script)
        case .space(let direction):
            Spaces.switchSpace(direction)
        case .fullscreen:
            WindowControl.toggle()
        case .minimize:
            WindowControl.minimize()
        case .closeWindow:
            WindowControl.close()
        case .appWheel:
            onAppWheel?()
        case .pushToTalk(let keys):
            // The press/release edge dispatch lives in RemoteInputHandler (both edges fire the
            // combo there and never reach the executor). This handles a stray dispatch — e.g. the
            // action bound to a swipe/tap, which has no release edge — as a single keystroke.
            Keys.synthesize(keys)
        case .repeatKey(let keys, _, _):
            // The auto-repeat cadence is driven by RemoteInputHandler (press starts the repeat,
            // release stops it). Here we just synthesize a single keystroke — this handles the
            // first fire and any stray dispatch (e.g. bound to a swipe/tap that has no hold state).
            Keys.synthesize(keys)
        case .brightness(let value):
            // Synthesize the hardware brightness keys so ALL displays move (DisplayServices misses
            // some externals). Low value → dim to minimum, high → restore to maximum.
            if value < 0.5 { Brightness.dimToMin() } else { Brightness.restoreToMax() }
        case .mode, .layer:
            break // handled inside Controller / RemoteInputHandler; never reaches the executor
        }
    }

    private func postMedia(_ key: String) {
        let type: MediaKeyInterceptor.MediaKeyType
        switch key {
        case "playpause":            type = .playPause
        case "next":                 type = .next
        case "previous":             type = .previous
        case "volup", "volumeup":    type = .volumeUp
        case "voldown", "volumedown":type = .volumeDown
        case "mute":                 type = .mute
        default:
            NSLog("[siriRemote] unknown media key '\(key)'"); return
        }
        media.sendMediaKey(type)
    }
}

/// Moves the pointer into the frontmost window of an app switched/opened via the App Wheel.
/// Runs AX/CGWindow inspection off the main thread and cancels cleanly if the user switches again.
private final class WheelCursorFollower {
    private var token: UUID?
    private var activationObserver: NSObjectProtocol?
    private let queue = DispatchQueue(label: "com.remoteflow.wheelCursor", qos: .userInteractive)

    deinit { cancel() }

    func cancel() {
        token = nil
        if let observer = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            activationObserver = nil
        }
    }

    func follow(appName: String, appURL: URL?, bundleID: String?,
                onTarget: @escaping (CGPoint) -> Void) {
        cancel()
        let id = UUID()
        token = id
        let deadline = ProcessInfo.processInfo.systemUptime + 1.8
        let targetName = appURL?.deletingPathExtension().lastPathComponent.lowercased()
            ?? URL(fileURLWithPath: appName).deletingPathExtension().lastPathComponent.lowercased()

        func matches(_ app: NSRunningApplication?) -> Bool {
            guard let app else { return false }
            if let bundleID {
                return app.bundleIdentifier == bundleID
            }
            if let appURL {
                return app.bundleURL?.standardizedFileURL == appURL.standardizedFileURL
            }
            if let loc = app.localizedName?.lowercased(), loc == targetName {
                return true
            }
            return false
        }

        // Cancel immediately if the user activates a different application while we are resolving.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let self, self.token == id else { return }
            let activated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if !matches(activated) { self.cancel() }
        }

        func poll() {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.token == id else { return }
                guard ProcessInfo.processInfo.systemUptime < deadline else { self.cancel(); return }
                let front = NSWorkspace.shared.frontmostApplication
                if matches(front), let pid = front?.processIdentifier {
                    self.queue.async { [weak self] in
                        let target = Self.frontmostWindowTarget(for: pid)
                        DispatchQueue.main.async {
                            guard let self, self.token == id else { return }
                            guard ProcessInfo.processInfo.systemUptime < deadline,
                                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                                self.cancel()
                                return
                            }
                            if let target {
                                self.cancel()
                                rmDebug(String(format: "🎯 wheel cursor -> (%.0f, %.0f) in pid %d", target.x, target.y, pid))
                                onTarget(target)
                            } else {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { poll() }
                            }
                        }
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { poll() }
                }
            }
        }

        // First check after a brief tick so NSWorkspace activation can settle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() }
    }

    private static func activeDisplayRects() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }

    private static func visibleTargetPoint(for rect: CGRect, displays: [CGRect]) -> CGPoint? {
        guard rect.width >= 80, rect.height >= 60 else { return nil }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if displays.isEmpty || displays.contains(where: { $0.contains(center) }) {
            return center
        }
        // Partially off-screen window whose center falls outside every active display: aim at the
        // center of its largest visible intersection so clamping never lands outside the window.
        var bestRect: CGRect?
        var bestArea: CGFloat = 0
        for display in displays {
            let intersection = rect.intersection(display)
            guard !intersection.isNull, intersection.width >= 1, intersection.height >= 1 else { continue }
            let area = intersection.width * intersection.height
            if area > bestArea {
                bestArea = area
                bestRect = intersection
            }
        }
        guard let visible = bestRect else { return nil }
        return CGPoint(x: visible.midX, y: visible.midY)
    }

    private static func visibleWindowTarget(of win: AXUIElement, displays: [CGRect]) -> CGPoint? {
        var minRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &minRef) == .success,
           let minimized = minRef as? Bool, minimized {
            return nil
        }
        var hidRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, "AXHidden" as CFString, &hidRef) == .success,
           let hidden = hidRef as? Bool, hidden {
            return nil
        }
        guard let rect = axRect(of: win) else { return nil }
        return visibleTargetPoint(for: rect, displays: displays)
    }

    private static func frontmostWindowTarget(for pid: pid_t) -> CGPoint? {
        let displays = activeDisplayRects()
        let app = AXUIElementCreateApplication(pid)
        for attr in [kAXFocusedWindowAttribute as CFString, kAXMainWindowAttribute as CFString] {
            var ref: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, attr, &ref) == .success,
               let raw = ref, CFGetTypeID(raw) == AXUIElementGetTypeID() {
                let win = unsafeBitCast(raw, to: AXUIElement.self)
                if let pt = visibleWindowTarget(of: win, displays: displays) {
                    return pt
                }
            }
        }
        var listRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &listRef) == .success,
           let wins = listRef as? [AXUIElement] {
            for win in wins {
                if let pt = visibleWindowTarget(of: win, displays: displays) {
                    return pt
                }
            }
        }
        // Fallback: CGWindowList for apps whose AX window list is slow or minimal.
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in infoList {
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int ?? -1) == 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict),
                  let pt = visibleTargetPoint(for: rect, displays: displays) else { continue }
            return pt
        }
        return nil
    }

    private static func axRect(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let pRaw = posRef, let sRaw = sizeRef,
              CFGetTypeID(pRaw) == AXValueGetTypeID(), CFGetTypeID(sRaw) == AXValueGetTypeID() else {
            return nil
        }
        var pos = CGPoint.zero
        var size = CGSize.zero
        let pVal = unsafeBitCast(pRaw, to: AXValue.self)
        let sVal = unsafeBitCast(sRaw, to: AXValue.self)
        guard AXValueGetValue(pVal, .cgPoint, &pos), AXValueGetValue(sVal, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: pos, size: size)
    }
}

/// Wheel-only focus. Activation and request lifetime stay on the main queue; AX discovery
/// runs off the input queue. A cancelled discovery can never activate or focus an application.
private final class WheelComposerFocus {
    private var request: UUID?
    private var activationObserver: NSObjectProtocol?
    private var targetBundle: String?
    private var readyWindow: AXUIElement?
    private var readySince: TimeInterval = 0

    func cancel() { finish("cancelled") }

    private func finish(_ status: String) {
        if let bundle = targetBundle {
            NSLog("[siriRemote] wheel composer %@: %@", bundle, status)
        }
        request = nil
        targetBundle = nil
        readyWindow = nil
        if let observer = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            activationObserver = nil
        }
    }

    func open(_ url: URL, bundle: String) {
        let id = UUID()
        request = id
        targetBundle = bundle
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        let initialPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let self, self.request == id else { return }
            let activated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if activated?.bundleIdentifier != bundle { self.finish("foreground_changed") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            if self?.request == id { self?.finish("timed_out") }
        }
        let configuration = NSWorkspace.OpenConfiguration()
        // Opening in the background prevents a slow launch from stealing focus after cancellation.
        // Activate exactly once, after the real open callback and the foreground guard below.
        configuration.activates = false
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] application, error in
            DispatchQueue.main.async {
                guard let self, self.request == id else { return }
                guard ProcessInfo.processInfo.systemUptime < deadline,
                      error == nil, let application, !application.isTerminated,
                      application.bundleIdentifier == bundle else {
                    self.finish("open_failed")
                    return
                }
                let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
                guard front == initialPID || front == application.processIdentifier else {
                    self.finish("foreground_changed")
                    return
                }
                guard application.activate(options: [.activateIgnoringOtherApps]) else {
                    self.finish("activation_failed")
                    return
                }
                guard AXIsProcessTrusted() else {
                    self.finish("accessibility_unavailable")
                    return
                }
                self.poll(application, bundle: bundle, id: id, deadline: deadline)
            }
        }
    }

    private func poll(_ application: NSRunningApplication, bundle: String, id: UUID,
                      deadline: TimeInterval) {
        guard request == id else { return }
        guard !application.isTerminated, ProcessInfo.processInfo.systemUptime < deadline else {
            finish("unavailable_or_timed_out")
            return
        }
        // Activation may finish after activate() returns. The observer cancels any user switch.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier,
              application.isFinishedLaunching else {
            retry(application, bundle: bundle, id: id, deadline: deadline)
            return
        }
        let screens = NSScreen.screens
        let primaryHeight = screens.first?.frame.height ?? 0
        let displayRects = screens.map {
            CGRect(x: $0.frame.minX, y: primaryHeight - $0.frame.maxY,
                   width: $0.frame.width, height: $0.frame.height)
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scan = ComposerScan(pid: application.processIdentifier, bundle: bundle,
                                    displays: displayRects, deadline: deadline)
            let result = scan.find()
            DispatchQueue.main.async {
                guard let self, self.request == id else { return }
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier,
                      !application.isTerminated else {
                    self.finish("foreground_changed")
                    return
                }
                switch result {
                case .blocked:
                    self.finish("modal_or_ambiguous")
                case .waiting:
                    self.readyWindow = nil
                    self.retry(application, bundle: bundle, id: id, deadline: deadline)
                case .ready(let window, let composer):
                    let now = ProcessInfo.processInfo.systemUptime
                    if self.readyWindow.map({ CFEqual($0, window) }) != true {
                        self.readyWindow = window
                        self.readySince = now
                    }
                    guard now - self.readySince >= 0.2 else {
                        self.retry(application, bundle: bundle, id: id, deadline: deadline)
                        return
                    }
                    // Recheck the current window immediately before the only focus write.
                    guard let current = scan.element(scan.app, kAXFocusedWindowAttribute),
                          CFEqual(current, window),
                          scan.get(window, kAXMinimizedAttribute) as? Bool == false,
                          scan.get(window, kAXModalAttribute) as? Bool != true,
                          (scan.get(window, "AXSheets") as? [AXUIElement] ?? []).isEmpty,
                          scan.get(composer, kAXEnabledAttribute) as? Bool == true,
                          scan.get(composer, "AXHidden") as? Bool != true,
                          scan.complete, scan.prepare(composer),
                          NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier else {
                        self.retry(application, bundle: bundle, id: id, deadline: deadline)
                        return
                    }
                    let changed = AXUIElementSetAttributeValue(composer, kAXFocusedAttribute as CFString,
                                                              kCFBooleanTrue)
                    let confirmed = changed == .success
                        && scan.get(composer, kAXFocusedAttribute) as? Bool == true
                    if confirmed {
                        self.finish("focused_confirmed")
                    } else {
                        self.retry(application, bundle: bundle, id: id, deadline: deadline)
                    }
                }
            }
        }
    }

    private func retry(_ application: NSRunningApplication, bundle: String, id: UUID,
                       deadline: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.poll(application, bundle: bundle, id: id, deadline: deadline)
        }
    }
}

/// Reuses the installed team-focus helper's unique, visible composer and modal checks.
/// Codex's label and direct group-parent contract come from RemoteDictationAutoSend.matches.
/// Deliberately reads no AXValue, emits no tree text, and never writes text or key events.
private final class ComposerScan {
    enum Result {
        case waiting, blocked
        case ready(AXUIElement, AXUIElement)
    }
    let app: AXUIElement
    private let bundle: String
    private let displays: [CGRect]
    private let deadline: TimeInterval
    private(set) var complete = true

    init(pid: pid_t, bundle: String, displays: [CGRect], deadline: TimeInterval) {
        app = AXUIElementCreateApplication(pid)
        self.bundle = bundle
        self.displays = displays
        self.deadline = deadline
    }

    func prepare(_ item: AXUIElement) -> Bool {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { complete = false; return false }
        AXUIElementSetMessagingTimeout(item, Float(min(0.1, remaining)))
        return true
    }

    func get(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        guard prepare(item) else { return nil }
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(item, key as CFString, &value)
        if result != .success && result != .attributeUnsupported && result != .noValue {
            complete = false
        }
        return result == .success ? value : nil
    }

    func element(_ item: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = get(item, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func rect(_ item: AXUIElement) -> CGRect? {
        guard let position = get(item, kAXPositionAttribute), let size = get(item, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        return CGRect(origin: point, size: dimensions)
    }

    func find() -> Result {
        guard let window = element(app, kAXFocusedWindowAttribute),
              get(window, kAXMinimizedAttribute) as? Bool == false,
              let windowRect = rect(window), windowRect.width > 0, windowRect.height > 0,
              displays.contains(where: { $0.intersects(windowRect) }) else { return .waiting }
        var candidates: [AXUIElement] = []
        var visited = Set<AXUIElement>()
        var blocked = false
        func walk(_ item: AXUIElement, inTeamComposer: Bool, parentIsGroup: Bool, depth: Int) {
            guard complete, !blocked else { return }
            guard depth < 80, visited.count < 20000, prepare(item) else { complete = false; return }
            guard visited.insert(item).inserted else { return }
            guard let role = get(item, kAXRoleAttribute) as? String else { complete = false; return }
            let subrole = get(item, kAXSubroleAttribute) as? String
            if role == kAXSheetRole || role == "AXDialog" || role == "AXPopover" || role == kAXMenuRole
                || subrole == kAXDialogSubrole || subrole == kAXSystemDialogSubrole
                || get(item, kAXModalAttribute) as? Bool == true
                || !(get(item, "AXSheets") as? [AXUIElement] ?? []).isEmpty {
                blocked = true
                return
            }
            if get(item, "AXHidden") as? Bool == true { return }
            var inGroup = inTeamComposer
            if role == kAXGroupRole && bundle == "org.example.team" {
                inGroup = inGroup || get(item, kAXTitleAttribute) as? String == "消息输入框"
                    || get(item, kAXDescriptionAttribute) as? String == "消息输入框"
            }
            if role == kAXTextAreaRole {
                let title = get(item, kAXTitleAttribute) as? String
                let description = get(item, kAXDescriptionAttribute) as? String
                let matches = bundle == "org.example.team"
                    ? inGroup && (title == "消息" || description == "消息")
                    : parentIsGroup && title == "和 Codex 一起工作" && description == "和 Codex 一起工作"
                if matches, get(item, kAXEnabledAttribute) as? Bool == true,
                   let bounds = rect(item), bounds.width > 0, bounds.height > 0,
                   bounds.intersects(windowRect),
                   displays.contains(where: { $0.intersects(bounds.intersection(windowRect)) }) {
                    candidates.append(item)
                }
            }
            for child in get(item, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                walk(child, inTeamComposer: inGroup, parentIsGroup: role == kAXGroupRole, depth: depth + 1)
                if !complete || blocked { return }
            }
        }
        walk(window, inTeamComposer: false, parentIsGroup: false, depth: 0)
        if blocked || candidates.count > 1 { return .blocked }
        guard complete, candidates.count == 1, let target = candidates.first else { return .waiting }
        var settable = DarwinBoolean(false)
        guard prepare(target),
              AXUIElementIsAttributeSettable(target, kAXFocusedAttribute as CFString, &settable) == .success,
              settable.boolValue else { return .waiting }
        return .ready(window, target)
    }
}

/// Production implementation of the workflow effect boundary.
final class MacWorkflowEffectSink: WorkflowEffectSinking {
    private var heldFunctionKey: KeyMap.Combo?

    func tapKey(_ keys: String) {
        Keys.synthesize(keys)
    }

    @discardableResult
    func focusBottomTextArea(bundleIdentifier: String) -> Bool {
        guard let application = NSRunningApplication.runningApplications(
            withBundleIdentifier: bundleIdentifier
        ).first else {
            NSLog("[siriRemote] cannot focus composer: app '\(bundleIdentifier)' is not running")
            return false
        }

        let applicationElement = AXUIElementCreateApplication(application.processIdentifier)
        let searchRoot = Self.elementAttribute(
            applicationElement,
            kAXFocusedWindowAttribute
        ) ?? applicationElement

        var visited = Set<CFHashCode>()
        var candidates: [(element: AXUIElement, frame: CGRect)] = []
        Self.collectBottomTextAreas(
            from: searchRoot,
            visited: &visited,
            candidates: &candidates
        )

        guard let target = candidates.max(by: { $0.frame.minY < $1.frame.minY }) else {
            NSLog("[siriRemote] cannot focus composer: no editable text area in front window")
            return false
        }

        let result = AXUIElementSetAttributeValue(
            target.element,
            kAXFocusedAttribute as CFString,
            kCFBooleanTrue
        )
        guard result == .success,
              Self.boolAttribute(target.element, kAXFocusedAttribute) == true else {
            NSLog("[siriRemote] cannot focus composer: AX focus failed (\(result.rawValue))")
            return false
        }

        rmDebug(
            "🎯 focused bottom text area for \(bundleIdentifier) "
                + "at y=\(Int(target.frame.minY))"
        )
        return true
    }

    func cancelPendingDictation() {
        RemoteDictationAutoSend.shared.cancel()
    }

    func beginFunctionHold() -> Bool {
        guard heldFunctionKey == nil else { return true }
        if UserDefaults.standard.bool(forKey: "autoSend") { RemoteDictationAutoSend.shared.remoteBegan() }
        heldFunctionKey = Keys.holdBegin("fn")
        if heldFunctionKey != nil {
            rmDebug("🎙️ Fn down")
        }
        if heldFunctionKey == nil { RemoteDictationAutoSend.shared.cancel() }
        return heldFunctionKey != nil
    }

    func endFunctionHold() {
        guard let held = heldFunctionKey else { return }
        heldFunctionKey = nil
        Keys.holdEnd(held)
        rmDebug("🎙️ Fn up")
    }

    func schedule(after delay: TimeInterval, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
    }

    @discardableResult
    func activateApplication(bundleIdentifier: String) -> Bool {
        if let running = NSRunningApplication.runningApplications(
            withBundleIdentifier: bundleIdentifier
        ).first {
            let activated = running.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            if !activated {
                NSLog("[siriRemote] failed to activate running app '\(bundleIdentifier)'")
            }
            return activated
        }

        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: bundleIdentifier
        ) else {
            NSLog("[siriRemote] app not found for bundle id '\(bundleIdentifier)'")
            return false
        }

        NSWorkspace.shared.openApplication(
            at: url,
            configuration: NSWorkspace.OpenConfiguration()
        ) { _, error in
            if let error = error {
                NSLog("[siriRemote] failed to open '\(bundleIdentifier)': \(error)")
            }
        }
        return true
    }

    private static func collectBottomTextAreas(
        from element: AXUIElement,
        visited: inout Set<CFHashCode>,
        candidates: inout [(element: AXUIElement, frame: CGRect)]
    ) {
        guard visited.insert(CFHash(element)).inserted else { return }

        if stringAttribute(element, kAXRoleAttribute) == kAXTextAreaRole,
           boolAttribute(element, kAXEnabledAttribute) != false,
           isAttributeSettable(element, kAXFocusedAttribute),
           let frame = frameAttribute(element),
           frame.width > 200,
           frame.height > 20 {
            candidates.append((element, frame))
        }

        for child in elementArrayAttribute(element, kAXChildrenAttribute) {
            collectBottomTextAreas(
                from: child,
                visited: &visited,
                candidates: &candidates
            )
        }
    }

    private static func elementAttribute(
        _ element: AXUIElement,
        _ attribute: String
    ) -> AXUIElement? {
        guard let value = attributeValue(element, attribute) else { return nil }
        return (value as! AXUIElement)
    }

    private static func elementArrayAttribute(
        _ element: AXUIElement,
        _ attribute: String
    ) -> [AXUIElement] {
        attributeValue(element, attribute) as? [AXUIElement] ?? []
    }

    private static func stringAttribute(
        _ element: AXUIElement,
        _ attribute: String
    ) -> String? {
        attributeValue(element, attribute) as? String
    }

    private static func boolAttribute(
        _ element: AXUIElement,
        _ attribute: String
    ) -> Bool? {
        attributeValue(element, attribute) as? Bool
    }

    private static func frameAttribute(_ element: AXUIElement) -> CGRect? {
        guard let position = attributeValue(element, kAXPositionAttribute),
              let size = attributeValue(element, kAXSizeAttribute) else {
            return nil
        }

        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else {
            return nil
        }
        return CGRect(origin: point, size: dimensions)
    }

    private static func isAttributeSettable(
        _ element: AXUIElement,
        _ attribute: String
    ) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(
            element,
            attribute as CFString,
            &settable
        ) == .success && settable.boolValue
    }

    private static func attributeValue(
        _ element: AXUIElement,
        _ attribute: String
    ) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            attribute as CFString,
            &value
        ) == .success else {
            return nil
        }
        return value
    }
}

// MARK: - Effect helpers (self-contained CGEvent / Process wrappers)

enum Keys {
    /// One reused event source for the ~66/s hold-repeat ticks — allocating a fresh `CGEventSource`
    /// every tick is avoidable churn on a cadence meant to match the keyboard. Used by `holdRepeat`.
    private static let sharedSource = CGEventSource(stateID: .combinedSessionState)

    static func synthesize(_ combo: String) {
        guard let parsed = KeyMap.parse(combo) else {
            NSLog("[siriRemote] unknown keystroke '\(combo)'"); return
        }
        let src = CGEventSource(stateID: .combinedSessionState)
        var f: CGEventFlags = []

        // Press modifiers as REAL key events (not just flags) so system-level shortcuts like
        // Spaces / Mission Control — which read whether the modifier is actually held — respond.
        for m in parsed.mods {
            f.insert(m.flag)
            let e = CGEvent(keyboardEventSource: src, virtualKey: m.keyCode, keyDown: true)
            e?.flags = f
            e?.post(tap: .cghidEventTap)
        }

        if let mainKey = parsed.mainKey {
            let down = CGEvent(keyboardEventSource: src, virtualKey: mainKey, keyDown: true)
            down?.flags = f
            let up = CGEvent(keyboardEventSource: src, virtualKey: mainKey, keyDown: false)
            up?.flags = f
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        } else {
            // Modifier-only chord (e.g. "rctrl+rcmd+ropt"): hold briefly so a hyperkey tool sees it.
            usleep(30000)
        }

        // Release modifiers in reverse order.
        for m in parsed.mods.reversed() {
            f.remove(m.flag)
            let e = CGEvent(keyboardEventSource: src, virtualKey: m.keyCode, keyDown: false)
            e?.flags = f
            e?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Held keys (true auto-repeat, not rapid re-tapping)
    //
    // `synthesize` above posts a full down+up per call, so repeating it flaps the key up and down —
    // rapid re-tapping, not a held key. These three drive a GENUINELY held key instead: press it
    // down and leave it down (`holdBegin`), re-fire it with the OS auto-repeat flag while it stays
    // down (`holdRepeat`), then lift it (`holdEnd`). This is what a real keyboard does, so held-key
    // semantics (selection extension, games, apps that inspect the autorepeat flag) behave right.

    /// Press a combo DOWN and leave it held — modifiers and the main key stay down. Returns the
    /// parsed combo so the caller drives `holdRepeat`/`holdEnd` without re-parsing. Pair EVERY
    /// `holdBegin` with exactly one `holdEnd`, or the key sticks down.
    static func holdBegin(_ combo: String) -> KeyMap.Combo? {
        guard let parsed = KeyMap.parse(combo) else {
            NSLog("[siriRemote] unknown keystroke '\(combo)'"); return nil
        }
        let src = CGEventSource(stateID: .combinedSessionState)
        var f: CGEventFlags = []
        for m in parsed.mods {
            f.insert(m.flag)
            let e = CGEvent(keyboardEventSource: src, virtualKey: m.keyCode, keyDown: true)
            e?.flags = f
            e?.post(tap: .cghidEventTap)
        }
        if let mainKey = parsed.mainKey {
            let down = CGEvent(keyboardEventSource: src, virtualKey: mainKey, keyDown: true)
            down?.flags = f
            down?.post(tap: .cghidEventTap)
        }
        return parsed
    }

    /// Re-fire the held main key as a genuine OS-style auto-repeat: the key stays DOWN and the event
    /// carries `kCGKeyboardEventAutorepeat = 1`, exactly like a real keyboard holding a key. The
    /// modifiers are NOT re-pressed — they are already held from `holdBegin`.
    static func holdRepeat(_ parsed: KeyMap.Combo) {
        guard let mainKey = parsed.mainKey else { return }  // modifier-only chord: nothing to repeat
        let e = CGEvent(keyboardEventSource: sharedSource, virtualKey: mainKey, keyDown: true)
        e?.flags = parsed.flags
        e?.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        e?.post(tap: .cghidEventTap)
    }

    /// Release a held combo: main key up, then modifiers up in reverse order. This is the ONLY thing
    /// that lifts a held key, so it must run on every teardown path.
    static func holdEnd(_ parsed: KeyMap.Combo) {
        let src = CGEventSource(stateID: .combinedSessionState)
        var f = parsed.flags
        if let mainKey = parsed.mainKey {
            let up = CGEvent(keyboardEventSource: src, virtualKey: mainKey, keyDown: false)
            up?.flags = f
            up?.post(tap: .cghidEventTap)
        }
        for m in parsed.mods.reversed() {
            f.remove(m.flag)
            let e = CGEvent(keyboardEventSource: src, virtualKey: m.keyCode, keyDown: false)
            e?.flags = f
            e?.post(tap: .cghidEventTap)
        }
    }
}

enum Mouse {
    static func perform(_ op: String, payload: EventPayload?) {
        switch op {
        case "click":      click(.left)
        case "rightclick": click(.right)
        case "move":
            guard case let .delta(dx, dy)? = payload else { return }
            let cur = NSEvent.mouseLocation
            let to = CGPoint(x: cur.x + dx, y: cur.y - dy) // AppKit y-up → CG y-down
            if let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                   mouseCursorPosition: to, mouseButton: .left) {
                event.setIntegerValueField(.eventSourceUserData, value: CursorController.syntheticEventTag)
                event.post(tap: .cghidEventTap)
            }
        case "scroll":
            guard case let .delta(dx, dy)? = payload else { return }
            if let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                   wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) {
                event.setIntegerValueField(.eventSourceUserData, value: CursorController.syntheticEventTag)
                event.post(tap: .cghidEventTap)
            }
        default:
            NSLog("[siriRemote] unknown mouse op '\(op)'")
        }
    }

    private static func click(_ button: CGMouseButton) {
        let pos = CGEvent(source: nil)?.location ?? .zero
        let down: CGEventType = button == .left ? .leftMouseDown : .rightMouseDown
        let up: CGEventType   = button == .left ? .leftMouseUp   : .rightMouseUp
        if let downEvent = CGEvent(mouseEventSource: nil, mouseType: down, mouseCursorPosition: pos, mouseButton: button) {
            downEvent.setIntegerValueField(.eventSourceUserData, value: CursorController.syntheticEventTag)
            downEvent.post(tap: .cghidEventTap)
        }
        if let upEvent = CGEvent(mouseEventSource: nil, mouseType: up, mouseCursorPosition: pos, mouseButton: button) {
            upEvent.setIntegerValueField(.eventSourceUserData, value: CursorController.syntheticEventTag)
            upEvent.post(tap: .cghidEventTap)
        }
    }
}

/// Single-quote a string for safe interpolation into a /bin/zsh -c command.
func shellQuote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

enum Shell {
    static func run(_ command: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", command]
        do { try p.run() } catch { NSLog("[siriRemote] shell failed: \(error)") }
    }
}

enum AppleScriptRunner {
    /// Spawns `osascript` instead of running `NSAppleScript` in-process, and does not wait for it.
    ///
    /// Actions execute on the main thread, which is also where the CGEventTap's run-loop source and
    /// every HID callback are serviced. `NSAppleScript.executeAndReturnError` is synchronous, and an
    /// Apple event to a busy or slow app can block for seconds — long enough for macOS to disable
    /// the tap with `tapDisabledByTimeout`. While it is disabled the remote's Power button reaches
    /// loginwindow and sleeps the Mac, which is the exact failure this app suppresses. Spawning is
    /// a little slower per call but never blocks the thread that must stay responsive.
    /// (`NSAppleScript` is not thread-safe, so moving it to a background queue is not the fix.)
    static func run(_ source: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source]
        let errPipe = Pipe()
        p.standardError = errPipe
        p.terminationHandler = { proc in
            guard proc.terminationStatus != 0 else { return }
            let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(),
                             encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            NSLog("[siriRemote] applescript failed (exit \(proc.terminationStatus)): \(msg)")
        }
        do { try p.run() } catch { NSLog("[siriRemote] applescript spawn failed: \(error)") }
    }
}
