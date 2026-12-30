import Foundation

/// Platform-independent screen rectangle (top-left origin, matching CGEvent / Accessibility coords).
public struct PointerRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var midX: Double { x + width * 0.5 }
    public var midY: Double { y + height * 0.5 }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func contains(x px: Double, y py: Double, padding: Double = 0) -> Bool {
        px >= x - padding && px < maxX + padding && py >= y - padding && py < maxY + padding
    }

    public func intersection(_ other: PointerRect) -> PointerRect? {
        let ix = max(x, other.x)
        let iy = max(y, other.y)
        let imaxX = min(maxX, other.maxX)
        let imaxY = min(maxY, other.maxY)
        guard imaxX > ix && imaxY > iy else { return nil }
        return PointerRect(x: ix, y: iy, width: imaxX - ix, height: imaxY - iy)
    }

    /// Resolves an on-display snap point inside `self` given active display bounds (half-open
    /// `[x, maxX) x [y, maxY)` matching CoreGraphics). Uses `preferred` only when it lies inside
    /// both `self` and an active display; otherwise aims at the center of the largest visible
    /// display intersection, returning `nil` if no valid visible point exists.
    public func visibleSnapPoint(preferred: (x: Double, y: Double),
                                 displays: [PointerRect]) -> (x: Double, y: Double)? {
        let insideControl = contains(x: preferred.x, y: preferred.y)
        guard !displays.isEmpty else { return insideControl ? preferred : (midX, midY) }
        if insideControl && displays.contains(where: { $0.contains(x: preferred.x, y: preferred.y) }) {
            return preferred
        }
        var best: PointerRect?
        var bestArea: Double = 0
        for d in displays {
            guard let inter = intersection(d), inter.width >= 1, inter.height >= 1 else { continue }
            let area = inter.width * inter.height
            if area > bestArea {
                bestArea = area
                best = inter
            }
        }
        guard let visible = best else { return nil }
        return (visible.midX, visible.midY)
    }

    /// True if two rects represent essentially the same control (tolerating minor layout jitter).
    public func approximatelyMatches(_ other: PointerRect, tolerance: Double = 6.0) -> Bool {
        abs(x - other.x) <= tolerance
            && abs(y - other.y) <= tolerance
            && abs(width - other.width) <= tolerance
            && abs(height - other.height) <= tolerance
    }

    /// Computes a point just outside this rectangle along a unit direction vector `(ux, uy)`
    /// starting from an interior anchor `(ax, ay)` (defaults to the rectangle center).
    public func exitPoint(fromX ax: Double? = nil, fromY ay: Double? = nil,
                          dirX ux: Double, dirY uy: Double,
                          margin: Double = 8.0) -> (x: Double, y: Double) {
        let startX = ax ?? midX
        let startY = ay ?? midY
        let tx: Double
        if ux > 1e-6 {
            tx = max(0, (maxX + margin) - startX) / ux
        } else if ux < -1e-6 {
            tx = max(0, startX - (x - margin)) / (-ux)
        } else {
            tx = Double.greatestFiniteMagnitude
        }
        let ty: Double
        if uy > 1e-6 {
            ty = max(0, (maxY + margin) - startY) / uy
        } else if uy < -1e-6 {
            ty = max(0, startY - (y - margin)) / (-uy)
        } else {
            ty = Double.greatestFiniteMagnitude
        }
        let t = min(tx, ty)
        return (startX + ux * t, startY + uy * t)
    }
}

/// One node in an Accessibility ancestor chain, from the hit-tested leaf upward.
public struct PointerAXNode: Equatable, Sendable {
    public let role: String?
    public let subrole: String?
    public let roleDescription: String?
    public let placeholder: String?
    public let actions: Set<String>
    public let frame: PointerRect?

    public init(role: String?, subrole: String? = nil,
                roleDescription: String? = nil, placeholder: String? = nil,
                actions: Set<String> = [], frame: PointerRect? = nil) {
        self.role = role
        self.subrole = subrole
        self.roleDescription = roleDescription
        self.placeholder = placeholder
        self.actions = actions
        self.frame = frame
    }
}

/// Semantic target under the remote pointer, resolved from Accessibility hit-testing.
public enum PointerTargetKind: Equatable, Sendable {
    case free
    case button(PointerRect)
    case textInput(PointerRect)

    public var buttonRect: PointerRect? {
        if case .button(let r) = self { return r }
        return nil
    }

    public var textInputRect: PointerRect? {
        if case .textInput(let r) = self { return r }
        return nil
    }

    public var stickyRect: PointerRect? {
        switch self {
        case .button(let r), .textInput(let r): return r
        case .free: return nil
        }
    }
}

/// Classifies an Accessibility ancestor chain (leaf first) into an interactive target.
public enum PointerTargetClassifier {
    private static let explicitButtonRoles: Set<String> = [
        "AXButton", "AXPopUpButton", "AXMenuButton", "AXCheckBox", "AXRadioButton",
        "AXTab", "AXLink", "AXMenuBarItem", "AXMenuItem", "AXDisclosureTriangle",
        "AXIncrementor", "AXSegmentedControl", "AXToolbarButton", "AXColorWell",
        "AXSwitch"
    ]

    private static let interactiveSubroles: Set<String> = [
        "AXCloseButton", "AXMinimizeButton", "AXFullScreenButton", "AXZoomButton",
        "AXTabButton", "AXToolbarButton", "AXToggle", "AXSwitch", "AXSortButton"
    ]

    private static let textRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"
    ]

    private static let textSubroles: Set<String> = [
        "AXSearchField", "AXSecureTextField", "AXTextField", "AXTextArea"
    ]

    private static let textRoleDescriptions: Set<String> = [
        "text entry area", "text field", "search text field", "secure text field",
        "combo box", "text box"
    ]

    /// Structural roles where we stop climbing and never classify as a clickable button.
    private static let stopContainerRoles: Set<String> = [
        "AXWindow", "AXApplication", "AXScrollArea", "AXWebArea",
        "AXSplitGroup", "AXSplitter", "AXToolbar", "AXMenuBar"
    ]

    /// Continuous controls where center-snapping interferes with direct value positioning.
    private static let excludedInteractiveRoles: Set<String> = [
        "AXSlider"
    ]

    private static let pressActions: Set<String> = [
        "AXPress", "AXConfirm", "AXPick"
    ]

    public static let maxButtonWidth: Double = 520
    public static let maxButtonHeight: Double = 160
    public static let maxTextWidth: Double = 1400
    public static let maxTextHeight: Double = 420
    public static let minControlSize: Double = 6

    /// Classify an ancestor chain `[leaf, parent, grandparent, ...]`.
    /// Strict priority: explicit buttons and closer pressable controls always win over any
    /// enclosing text box or container, and only genuine text inputs (explicit text role,
    /// subrole, ARIA text roleDescription, or non-empty placeholder) classify as `.textInput`.
    public static func classify(chain: [PointerAXNode]) -> PointerTargetKind {
        var pressableFallback: PointerRect?

        for node in chain {
            guard let role = node.role else { continue }

            if stopContainerRoles.contains(role) {
                break
            }

            if excludedInteractiveRoles.contains(role) {
                return .free
            }

            let isExplicitButton = explicitButtonRoles.contains(role)
                || (node.subrole.map { interactiveSubroles.contains($0) } ?? false)
            if isExplicitButton, let f = node.frame, isButtonSized(f) {
                return .button(f)
            }

            // If we already hit a closer pressable button (e.g. AXGroup[AXPress] inside a card),
            // never let an outer ancestor override it as a text box.
            if pressableFallback == nil, isExplicitTextInput(node),
               let f = node.frame, isTextBoxSized(f) {
                return .textInput(f)
            }

            let isPressable = !node.actions.isDisjoint(with: pressActions)
            if isPressable, pressableFallback == nil, let f = node.frame, isButtonSized(f) {
                pressableFallback = f
            }
        }

        if let fallback = pressableFallback {
            return .button(fallback)
        }
        return .free
    }

    private static func isExplicitTextInput(_ node: PointerAXNode) -> Bool {
        if let role = node.role, textRoles.contains(role) { return true }
        if let sub = node.subrole, textSubroles.contains(sub) { return true }
        if let rd = node.roleDescription?.lowercased(), textRoleDescriptions.contains(rd) {
            return true
        }
        if let ph = node.placeholder, !ph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           node.role != "AXStaticText" {
            return true
        }
        return false
    }

    private static func isUsableRect(_ r: PointerRect) -> Bool {
        r.width.isFinite && r.height.isFinite && r.width >= minControlSize && r.height >= minControlSize
    }

    private static func isButtonSized(_ r: PointerRect) -> Bool {
        isUsableRect(r) && r.width <= maxButtonWidth && r.height <= maxButtonHeight
    }

    private static func isTextBoxSized(_ r: PointerRect) -> Bool {
        r.width.isFinite && r.height.isFinite
            && r.width >= 16 && r.height >= 14
            && r.width <= maxTextWidth && r.height <= maxTextHeight
    }
}

/// Output of feeding a remote pointer delta through the sticky magnetic lock.
public enum MagnetMoveAction: Equatable, Sendable {
    /// Not locked: move the real cursor freely by `(dx, dy)`.
    case freeMove(dx: Double, dy: Double)
    /// Locked onto a button: hold the real cursor on the button and apply visual parallax `(px, py)`.
    case hold(parallaxX: Double, parallaxY: Double)
    /// Escaped the sticky hold: pop the real cursor cleanly outside the button to `(x, y)`.
    case breakawayTo(x: Double, y: Double)
}

/// Pure magnetic stickiness state machine.
/// Captures onto buttons when entered, holds the real cursor centered on the button while
/// accumulating thumb travel into an escape vector (with visual parallax stretch), and cleanly
/// pops free past the button edge once the user pushes past `stickiness` (with a brief cooldown
/// on that button so it never re-grabs immediately).
public struct StickyPointerMagnet: Equatable, Sendable {
    public private(set) var lockedTarget: PointerTargetKind = .free
    public var lockedRect: PointerRect? { lockedTarget.stickyRect }
    public private(set) var lockedAnchorX: Double?
    public private(set) var lockedAnchorY: Double?
    public private(set) var escapeX: Double = 0
    public private(set) var escapeY: Double = 0

    private var cooldownRect: PointerRect?
    private var cooldownUntil: Double = 0

    /// Minimum stickiness (pt) at which magnetic hold and proximity capture activate.
    /// Shared across core logic, runtime probing, and the Settings slider UI.
    public static let minActiveStickiness: Double = 0.5

    /// True when stickiness is above the activation threshold.
    public var isActive: Bool { stickiness > Self.minActiveStickiness }

    /// Accumulated pixel push required to pop free of a locked button (0 = no sticky hold).
    public var stickiness: Double
    /// Seconds after breaking away during which the same button cannot immediately re-capture.
    public var releaseCooldown: Double
    /// Maximum visual parallax nudge (pt) while stretching against the magnetic hold.
    public var maxParallax: Double

    public init(stickiness: Double = 28.0,
                releaseCooldown: Double = 0.30,
                maxParallax: Double = 6.0) {
        self.stickiness = stickiness
        self.releaseCooldown = releaseCooldown
        self.maxParallax = maxParallax
    }

    public mutating func reset() {
        lockedTarget = .free
        lockedAnchorX = nil
        lockedAnchorY = nil
        escapeX = 0
        escapeY = 0
        cooldownRect = nil
        cooldownUntil = 0
    }

    /// Called when fingers lift off the pad: keeps the lock on the current button so clicking
    /// stays dead-center, while zeroing any partial escape push so the pill settles cleanly.
    public mutating func noteTouchUp() {
        escapeX = 0
        escapeY = 0
    }

    /// True when `target` matches the control currently in post-breakaway cooldown.
    public func isInCooldown(_ target: PointerTargetKind, now: Double) -> Bool {
        guard let rect = target.stickyRect, let cd = cooldownRect, now < cooldownUntil else {
            return false
        }
        return cd.approximatelyMatches(rect)
    }

    /// Returns `.free` if `candidate` is currently suppressed by post-breakaway cooldown,
    /// otherwise returns `candidate` unchanged.
    public func effectiveTarget(_ candidate: PointerTargetKind, now: Double) -> PointerTargetKind {
        isInCooldown(candidate, now: now) ? .free : candidate
    }

    /// Offer a newly detected button or text-input target from AX hit-testing.
    /// Returns the snap point `(x, y)` if the magnet just locked onto a new control.
    /// For buttons, snaps dead-center (or the largest visible display intersection on offset
    /// displays); for wide text boxes, clamps cleanly inside the box near `cursorX`.
    /// Rejects capture when `displays` is non-empty and the control has no visible point.
    @discardableResult
    public mutating func offerTarget(_ target: PointerTargetKind, now: Double,
                                     cursorX: Double? = nil, cursorY: Double? = nil,
                                     displays: [PointerRect] = []) -> (x: Double, y: Double)? {
        guard isActive else {
            lockedTarget = .free
            lockedAnchorX = nil
            lockedAnchorY = nil
            escapeX = 0
            escapeY = 0
            return nil
        }

        guard let rect = target.stickyRect else {
            return nil
        }

        // Ignore the control we just broke away from while its cooldown is active.
        if isInCooldown(target, now: now) {
            return nil
        }

        let preferred: (x: Double, y: Double)
        if case .textInput = target, let cx = cursorX, let cy = cursorY, rect.width > 220 {
            let padX = min(20.0, rect.width * 0.25)
            let padY = min(14.0, rect.height * 0.35)
            let clampedX = min(max(cx, rect.x + padX), rect.maxX - padX)
            let clampedY = min(max(cy, rect.y + padY), rect.maxY - padY)
            preferred = (clampedX, clampedY)
        } else {
            preferred = (rect.midX, rect.midY)
        }

        // Resolve against active display bounds before committing any lock so offset displays
        // never clamp the real cursor outside the highlighted control.
        guard let snap = rect.visibleSnapPoint(preferred: preferred, displays: displays) else {
            return nil
        }

        // Already locked on this same control (allow tiny frame updates without resetting escape).
        if let current = lockedRect, current.approximatelyMatches(rect) {
            lockedTarget = target
            return nil
        }

        // Capture new control!
        lockedTarget = target
        escapeX = 0
        escapeY = 0
        lockedAnchorX = snap.x
        lockedAnchorY = snap.y
        return snap
    }

    /// Process a single-frame pointer movement delta `(deltaX, deltaY)` in screen pixels.
    public mutating func processDelta(deltaX: Double, deltaY: Double, now: Double) -> MagnetMoveAction {
        guard isActive, let rect = lockedRect else {
            return .freeMove(dx: deltaX, dy: deltaY)
        }

        escapeX += deltaX
        escapeY += deltaY
        let dist = hypot(escapeX, escapeY)
        let frameSpeed = hypot(deltaX, deltaY)
        let fastFlick = frameSpeed >= max(18.0, stickiness * 0.85)

        // Break away if accumulated push exceeds stickiness OR a deliberate brisk flick exceeds 85% of it.
        if dist >= stickiness || fastFlick {
            // When a fast reversal flick triggers escape while accumulated travel is still below
            // stickiness (e.g. +13, +13, -24), escape along the flick's own direction rather than
            // the stale opposite-pointing or zero sum.
            let rawDirX: Double
            let rawDirY: Double
            if fastFlick && dist < stickiness {
                rawDirX = deltaX
                rawDirY = deltaY
            } else {
                rawDirX = escapeX
                rawDirY = escapeY
            }
            var mag = hypot(rawDirX, rawDirY)
            let ux: Double
            let uy: Double
            if mag > 1e-6 {
                ux = rawDirX / mag
                uy = rawDirY / mag
            } else {
                mag = hypot(deltaX, deltaY)
                ux = mag > 1e-6 ? deltaX / mag : 1.0
                uy = mag > 1e-6 ? deltaY / mag : 0.0
            }
            let overshoot = max(8.0, min(22.0, frameSpeed * 0.6))
            let exit = rect.exitPoint(fromX: lockedAnchorX, fromY: lockedAnchorY,
                                      dirX: ux, dirY: uy, margin: overshoot)

            cooldownRect = rect
            cooldownUntil = now + releaseCooldown
            lockedTarget = .free
            lockedAnchorX = nil
            lockedAnchorY = nil
            escapeX = 0
            escapeY = 0
            return .breakawayTo(x: exit.x, y: exit.y)
        }

        // Smooth nonlinear stretch (ease-out) so resistance is felt visually.
        let frac = min(1.0, dist / stickiness)
        let stretch = (1.0 - pow(1.0 - frac, 1.6)) * maxParallax
        let px = dist > 1e-6 ? (escapeX / dist) * stretch : 0
        let py = dist > 1e-6 ? (escapeY / dist) * stretch : 0
        return .hold(parallaxX: px, parallaxY: py)
    }

    /// Visual parallax offset (in pt) for the currently held pill.
    public var currentParallax: (x: Double, y: Double) {
        guard isActive, lockedRect != nil else { return (0, 0) }
        let dist = hypot(escapeX, escapeY)
        guard dist > 1e-6 else { return (0, 0) }
        let frac = min(1.0, dist / stickiness)
        let stretch = (1.0 - pow(1.0 - frac, 1.6)) * maxParallax
        return ((escapeX / dist) * stretch, (escapeY / dist) * stretch)
    }
}
