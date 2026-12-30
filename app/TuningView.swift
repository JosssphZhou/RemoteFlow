import AppKit
import ApplicationServices
import IOKit.hid
import SwiftUI

enum TuningSection: String, CaseIterable, Identifiable {
    case pointer
    case scroll
    case buttons
    case device
    case general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pointer: return tr("Pointer")
        case .scroll:  return tr("Scroll")
        case .buttons: return tr("Buttons")
        case .device:  return tr("Device")
        case .general: return tr("General")
        }
    }

    var icon: String {
        switch self {
        case .pointer: return "cursorarrow.motionlines"
        case .scroll:  return "arrow.clockwise"
        case .buttons: return "appletvremote.gen4"
        case .device:  return "dot.radiowaves.left.and.right"
        case .general: return "gearshape"
        }
    }
}

struct TuningView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var device: DeviceInfo
    @Binding var selection: TuningSection

    @State private var launchAtLogin = false
    @State private var launchAtLoginError: String?
    @State private var inputMonitoringGranted = false
    @State private var accessibilityGranted = false
    @AppStorage("autoSend") private var autoSend = false

    init(model: SettingsModel, selection: Binding<TuningSection>) {
        self.model = model
        self.device = model.device
        self._selection = selection
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detail
        }
        .frame(minWidth: 660, minHeight: 500)
        .preferredColorScheme(.dark)
        .onAppear {
            refreshStatus()
            if model.connected { device.start() }
        }
        .onChange(of: selection) { next in
            if next == .device {
                refreshPermissions()
                if model.connected { device.refresh() }
            }
            if next == .general {
                launchAtLogin = LaunchAtLogin.state.isOn
            }
        }
        .onChange(of: model.connected) { connected in
            if connected {
                device.start()
            } else {
                device.stop()
            }
        }
        .onDisappear { device.stop() }
    }

    private func refreshStatus() {
        launchAtLogin = LaunchAtLogin.state.isOn
        refreshPermissions()
    }

    private func refreshPermissions() {
        if #available(macOS 10.15, *) {
            inputMonitoringGranted = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        } else {
            inputMonitoringGranted = true
        }
        accessibilityGranted = AXIsProcessTrusted()
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(model.connected ? Color.green : Color.secondary.opacity(0.45))
                    .frame(width: 8, height: 8)
                Text(model.connected ? tr("Connected") : tr("Waiting"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if model.connected, let pct = device.battery {
                    HStack(spacing: 3) {
                        Image(systemName: batterySymbol(pct)).font(.system(size: 11))
                        Text("\(pct)%").font(.system(size: 11)).monospacedDigit()
                    }
                    .foregroundStyle(batteryTint(pct))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ForEach(TuningSection.allCases) { item in
                let active = selection == item
                Button {
                    selection = item
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: item.icon)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(active ? Color.accentColor : Color.secondary)
                            .frame(width: 18)
                        Text(item.title)
                            .font(.system(size: 13, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? Color.primary : Color.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(active ? Color.white.opacity(0.11) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if model.onOpenTouchMonitor != nil {
                Button {
                    model.onOpenTouchMonitor?()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Text(tr("Touch Monitor"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 12)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 178)
        .background(Color(hex: 0x16181B))
    }

    // MARK: - Detail

    private var detail: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: selection.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.tint)
                Text(selection.title)
                    .font(.title2.bold())
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 10)
            .background(Color(hex: 0x1E1F22))
            Divider()

            Form {
                if !model.configFileExists && (selection == .pointer || selection == .scroll || selection == .buttons) {
                    Section {
                        Label(rf("Config file not found. Restore the file or finish setup in Controls to edit tuning.",
                                 "未找到配置文件。请恢复文件或在“按键”窗口完成初始化后再调整调校设置。"),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                    }
                }
                switch selection {
                case .pointer: pointerContent.disabled(!model.configFileExists)
                case .scroll:  scrollContent.disabled(!model.configFileExists)
                case .buttons: buttonsContent.disabled(!model.configFileExists)
                case .device:  deviceContent
                case .general: generalContent
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .background(Color(hex: 0x1E1F22))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Pointer

    @ViewBuilder
    private var pointerContent: some View {
        Section {
            HStack(spacing: 8) {
                ForEach(PointerPreset.allCases, id: \.self) { preset in
                    let isActive = model.tune.matchingPointerPreset == preset
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            model.tune.apply(preset)
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Text(presetTitle(preset))
                                .font(.system(size: 12, weight: .semibold))
                            Text(presetSubtitle(preset))
                                .font(.system(size: 10))
                                .foregroundStyle(isActive ? Color.white.opacity(0.85) : Color.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isActive ? Color.accentColor.opacity(0.28) : Color.white.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(isActive ? Color.accentColor : Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text(tr("Presets"))
        } footer: {
            Text(rf("Pick a starting feel, then fine-tune any slider below. Changes apply live.", "选择基础手感，再用下方滑块微调；修改立即生效。"))
        }

        Section {
            Toggle(isOn: $model.tune.morphingPointerEnabled) {
                rowLabel(tr("iPad-style morphing pointer"), "circle.dashed.inset.filled")
            }
            if model.tune.morphingPointerEnabled {
                Toggle(isOn: $model.tune.hideCursorWhenMorphing) {
                    rowLabel(tr("Hide macOS arrow while active"), "eye.slash")
                }
                slider(icon: "target", title: tr("Button stickiness"),
                       value: Binding(
                        get: { model.tune.pointerStickiness },
                        set: { model.tune.pointerStickiness = $0 <= StickyPointerMagnet.minActiveStickiness ? 0 : $0 }
                       ),
                       range: 0.0...65.0,
                       minIcon: "xmark.circle", maxIcon: "lock.fill",
                       display: { $0 <= StickyPointerMagnet.minActiveStickiness ? rf("Off", "关闭") : String(format: "%.0f pt", $0) })
            }
            Toggle(isOn: $model.tune.wheelMoveCursor) {
                rowLabel(tr("Move cursor to wheel app"), "arrow.up.right.square")
            }
        } header: {
            Text(tr("Smart Pointer"))
        } footer: {
            Text(rf("The translucent dot snaps onto buttons, links, and controls and holds steady until you push past the breakaway distance. Moving your trackpad restores the macOS arrow immediately.", "半透明圆点会自动吸附并贴合按钮与控件，稳稳停留直到你主动推离。移动触控板会立即恢复系统箭头。"))
        }
        .animation(.easeInOut(duration: 0.2), value: model.tune.morphingPointerEnabled)

        Section {
            slider(icon: "cursorarrow.motionlines", title: tr("Speed"),
                   value: $model.tune.cursorSpeed, range: 0.1...3.0,
                   minIcon: "tortoise.fill", maxIcon: "hare.fill",
                   display: { String(format: "%.2f×", $0) })
            slider(icon: "hand.raised.fill", title: tr("Steadiness"),
                   value: $model.tune.cursorDeadzone, range: 0.0...0.02,
                   minIcon: "scribble.variable", maxIcon: "hand.raised.fill",
                   display: { String(format: "%.0f", $0 * 1000) })
            Toggle(isOn: $model.tune.findCursorEnabled) {
                rowLabel(tr("Find cursor on shake"), "cursorarrow.rays")
            }
            Toggle(isOn: $model.tune.focusFollowsCursor) {
                rowLabel(tr("Focus app under cursor"), "macwindow.on.rectangle")
            }
        } header: {
            Text(tr("Cursor"))
        } footer: {
            Text(rf("Increase steadiness to filter small finger tremor. Focus app under cursor brings a full-screen app to the front when you point at it on another display.", "提高稳定性可减少手指抖动。悬停聚焦适用于占满另一块屏幕的全屏应用。"))
        }

        Section {
            VStack(alignment: .leading, spacing: 10) {
                rowLabel(tr("Acceleration curve"), "chart.xyaxis.line")
                AccelCurveView(accelMin: model.tune.accelMin,
                               accelMax: model.tune.accelMax,
                               lowSpeed: model.tune.accelLowSpeed,
                               highSpeed: model.tune.accelHighSpeed,
                               curve: 1.0,
                               slowLabel: rf("slow move", "慢速移动"),
                               fastLabel: rf("fast flick", "快速滑动"))
            }
            .padding(.vertical, 2)

            slider(icon: "tortoise.fill", title: tr("Slow-move factor"),
                   value: $model.tune.accelMin, range: 0.2...1.0,
                   minIcon: "tortoise.fill", maxIcon: "cursorarrow.motionlines",
                   display: { String(format: "%.2f×", $0) })
            slider(icon: "hare.fill", title: tr("Fast-move factor"),
                   value: $model.tune.accelMax, range: 1.0...4.0,
                   minIcon: "cursorarrow.motionlines", maxIcon: "hare.fill",
                   display: { String(format: "%.2f×", $0) })
            slider(icon: "arrow.down.forward", title: tr("Slow threshold"),
                   value: Binding(
                    get: { model.tune.accelLowSpeed },
                    set: { v in
                        model.tune.accelLowSpeed = v
                        if model.tune.accelHighSpeed < v + 0.004 {
                            model.tune.accelHighSpeed = min(0.12, v + 0.004)
                        }
                    }
                   ),
                   range: 0.002...0.03,
                   minIcon: "tortoise.fill", maxIcon: "hare.fill",
                   display: { String(format: "%.0f", $0 * 1000) })
            slider(icon: "arrow.up.forward", title: tr("Fast threshold"),
                   value: Binding(
                    get: { model.tune.accelHighSpeed },
                    set: { v in
                        model.tune.accelHighSpeed = v
                        if model.tune.accelLowSpeed > v - 0.004 {
                            model.tune.accelLowSpeed = max(0.002, v - 0.004)
                        }
                    }
                   ),
                   range: 0.02...0.12,
                   minIcon: "tortoise.fill", maxIcon: "hare.fill",
                   display: { String(format: "%.0f", $0 * 1000) })
        } header: {
            Text(tr("Pointer Acceleration"))
        } footer: {
            Text(rf("Move slowly for precision or quickly to cover more distance. Gain ramps smoothly between the slow and fast thresholds.", "轻移手指可精确定位，快速滑动可跨越更远距离。增益在慢速与快速阈值之间平滑过渡。"))
        }

        Section {
            slider(icon: "hand.tap.fill", title: tr("Press sensitivity"),
                   value: $model.tune.clickRiseThreshold, range: 0.04...0.25,
                   minIcon: "hare.fill", maxIcon: "tortoise.fill",
                   display: { String(format: "%.2f", $0) })
            slider(icon: "arrow.up.and.down.and.arrow.left.and.right", title: tr("Move tolerance"),
                   value: $model.tune.pressMoveMax, range: 0.01...0.06,
                   minIcon: "smallcircle.filled.circle.fill", maxIcon: "circle",
                   display: { String(format: "%.3f", $0) })
        } header: {
            Text(tr("Click"))
        } footer: {
            Text(rf("Pressing to click freezes the cursor so it doesn't drift. Lower sensitivity freezes more readily; lower move tolerance releases the freeze sooner if it feels stuck.", "按下时暂时固定指针，避免漂移。灵敏度越低越容易锁定，容差越低越容易解除锁定、减少卡顿感。"))
        }

        Section {
            Button {
                withAnimation { model.tune.resetPointer() }
            } label: {
                rowLabel(tr("Reset pointer defaults"), "arrow.counterclockwise")
            }
        }
    }

    // MARK: - Scroll

    @ViewBuilder
    private var scrollContent: some View {
        Section {
            Toggle(isOn: $model.tune.circularEnabled) {
                rowLabel(tr("Circular scroll"), "arrow.clockwise")
            }
            if model.tune.circularEnabled {
                slider(icon: "circle.dashed", title: tr("Outer ring only"),
                       value: $model.tune.circularMinRadius, range: 0.15...0.45,
                       minIcon: "smallcircle.filled.circle.fill", maxIcon: "circle",
                       display: { String(format: "%.0f%%", $0 * 100) })
                slider(icon: "timer", title: tr("Start resistance"),
                       value: $model.tune.circularStartThreshold, range: 0.1...1.5,
                       minIcon: "hare.fill", maxIcon: "tortoise.fill",
                       display: { String(format: "%.0f°", $0 * 180 / .pi) })
                slider(icon: "speedometer", title: tr("Scroll speed"),
                       value: $model.tune.circularPixelsPerRadian, range: 40...400,
                       minIcon: "tortoise.fill", maxIcon: "hare.fill",
                       display: { String(format: "%.0f", $0) })
                slider(icon: "wind", title: tr("Smoothness"),
                       value: $model.tune.circularScrollEase, range: 0.1...0.6,
                       minIcon: "tortoise.fill", maxIcon: "hare.fill",
                       display: { String(format: "%.2f", $0) })
                Toggle(isOn: $model.tune.circularInvert) {
                    rowLabel(tr("Reverse direction"), "arrow.left.arrow.right")
                }
            }
        } header: {
            Text(tr("Circular Scroll"))
        } footer: {
            Text(rf("Slide a thumb around the outer ring to scroll vertically (or horizontally in Layer 1).", "沿触控板外环滑动即可垂直滚动（L1 按键层中为水平滚动）。"))
        }
        .animation(.easeInOut(duration: 0.2), value: model.tune.circularEnabled)

        if model.tune.circularEnabled {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    rowLabel(tr("Speed response"), "chart.xyaxis.line")
                    AccelCurveView(accelMin: model.tune.circularAccelMin,
                                   accelMax: model.tune.circularAccelMax,
                                   lowSpeed: model.tune.circularAccelLowSpeed,
                                   highSpeed: model.tune.circularAccelHighSpeed,
                                   curve: model.tune.circularAccelCurve,
                                   slowLabel: rf("slow circling", "慢速转动"),
                                   fastLabel: rf("fast spin", "快速旋转"))
                }
                .padding(.vertical, 2)

                slider(icon: "tortoise.fill", title: tr("Slow gain"),
                       value: $model.tune.circularAccelMin, range: 0.1...1.5,
                       minIcon: "minus", maxIcon: "plus",
                       display: { String(format: "%.2f×", $0) })
                slider(icon: "hare.fill", title: tr("Fast gain"),
                       value: $model.tune.circularAccelMax, range: 1.0...5.0,
                       minIcon: "minus", maxIcon: "plus",
                       display: { String(format: "%.2f×", $0) })
                slider(icon: "arrow.down.forward", title: tr("Slow threshold"),
                       value: Binding(
                        get: { model.tune.circularAccelLowSpeed },
                        set: { v in
                            model.tune.circularAccelLowSpeed = v
                            if model.tune.circularAccelHighSpeed < v + 0.005 {
                                model.tune.circularAccelHighSpeed = min(0.15, v + 0.005)
                            }
                        }
                       ),
                       range: 0.002...0.04,
                       minIcon: "tortoise.fill", maxIcon: "hare.fill",
                       display: { String(format: "%.0f", $0 * 1000) })
                slider(icon: "arrow.up.forward", title: tr("Fast threshold"),
                       value: Binding(
                        get: { model.tune.circularAccelHighSpeed },
                        set: { v in
                            model.tune.circularAccelHighSpeed = v
                            if model.tune.circularAccelLowSpeed > v - 0.005 {
                                model.tune.circularAccelLowSpeed = max(0.002, v - 0.005)
                            }
                        }
                       ),
                       range: 0.02...0.15,
                       minIcon: "tortoise.fill", maxIcon: "hare.fill",
                       display: { String(format: "%.0f", $0 * 1000) })
                slider(icon: "point.topleft.down.curvedto.point.bottomright.up", title: tr("Curve shape"),
                       value: $model.tune.circularAccelCurve, range: 0.4...4.0,
                       minIcon: "arrow.up.right", maxIcon: "arrow.turn.up.right",
                       display: { String(format: "%.1f", $0) })
            } header: {
                Text(tr("Scroll Acceleration"))
            }
        }

        Section {
            Button {
                withAnimation { model.tune.resetScroll() }
            } label: {
                rowLabel(tr("Reset scroll defaults"), "arrow.counterclockwise")
            }
        }
    }

    // MARK: - Buttons

    @ViewBuilder
    private var buttonsContent: some View {
        Section {
            slider(icon: "clock", title: tr("Long-press (Stage 1)"),
                   value: Binding(
                    get: { model.tune.holdThreshold },
                    set: { v in
                        model.tune.holdThreshold = v
                        if model.tune.holdThreshold2 < v + 0.1 {
                            model.tune.holdThreshold2 = min(2.5, v + 0.1)
                        }
                        if model.tune.holdThreshold3 < model.tune.holdThreshold2 + 0.1 {
                            model.tune.holdThreshold3 = min(4.0, model.tune.holdThreshold2 + 0.1)
                        }
                    }
                   ),
                   range: 0.2...1.2,
                   minIcon: "hare.fill", maxIcon: "tortoise.fill",
                   display: { String(format: "%.2fs", $0) })
            slider(icon: "clock.badge", title: tr("Deep hold (Stage 2)"),
                   value: Binding(
                    get: { model.tune.holdThreshold2 },
                    set: { v in
                        model.tune.holdThreshold2 = v
                        if model.tune.holdThreshold > v - 0.1 {
                            model.tune.holdThreshold = max(0.2, v - 0.1)
                        }
                        if model.tune.holdThreshold3 < v + 0.1 {
                            model.tune.holdThreshold3 = min(4.0, v + 0.1)
                        }
                    }
                   ),
                   range: 0.4...2.5,
                   minIcon: "hare.fill", maxIcon: "tortoise.fill",
                   display: { String(format: "%.2fs", $0) })
            slider(icon: "clock.badge.exclamationmark", title: tr("Deepest hold (Stage 3)"),
                   value: Binding(
                    get: { model.tune.holdThreshold3 },
                    set: { v in
                        model.tune.holdThreshold3 = v
                        if model.tune.holdThreshold2 > v - 0.1 {
                            model.tune.holdThreshold2 = max(0.4, v - 0.1)
                        }
                        if model.tune.holdThreshold > model.tune.holdThreshold2 - 0.1 {
                            model.tune.holdThreshold = max(0.2, model.tune.holdThreshold2 - 0.1)
                        }
                    }
                   ),
                   range: 0.8...4.0,
                   minIcon: "hare.fill", maxIcon: "tortoise.fill",
                   display: { String(format: "%.2fs", $0) })
            slider(icon: "arrow.uturn.backward.circle", title: tr("Hold cancel grace"),
                   value: Binding(
                    get: { model.tune.holdCancelGrace },
                    set: { model.tune.holdCancelGrace = $0 < 0.05 ? 0 : $0 }
                   ),
                   range: 0.0...3.0,
                   minIcon: "xmark.circle", maxIcon: "hourglass",
                   display: { $0 <= 0 ? rf("Off", "关闭") : ($0 < 0.1 ? String(format: "%.2fs", $0) : String(format: "%.1fs", $0)) })
        } header: {
            Text(tr("Press & Hold"))
        } footer: {
            Text(rf("Release-to-select fires the deepest stage reached (.hold, .hold2, .hold3). Holding past cancel grace after the final stage cancels the hold without firing.", "松手触发达到的最深长按阶段（.hold / .hold2 / .hold3）。超过最后阶段后的取消宽限时间可放弃本次长按。"))
        }

        Section {
            slider(icon: "hand.tap.fill", title: tr("Double-tap speed"),
                   value: $model.tune.doubleTapWindow, range: 0.15...0.6,
                   minIcon: "hare.fill", maxIcon: "tortoise.fill",
                   display: { String(format: "%.2fs", $0) })
            slider(icon: "rectangle.on.rectangle", title: tr("Spaces Mode timeout"),
                   value: $model.tune.spacesModeWindow, range: 2.0...15.0,
                   minIcon: "hare.fill", maxIcon: "tortoise.fill",
                   display: { String(format: "%.0fs", $0) })
        } header: {
            Text(tr("Multi-Tap & Modes"))
        } footer: {
            Text(rf("Double-tap speed controls the window for .double and .triple bindings. Spaces Mode timeout controls how long desktop switching stays armed after holding ring-up.", "双击速度控制 .double 与 .triple 识别窗口；桌面切换超时控制长按上方向键后的保持时间。"))
        }

        Section {
            Button {
                withAnimation { model.tune.resetButtons() }
            } label: {
                rowLabel(tr("Reset button defaults"), "arrow.counterclockwise")
            }
        }
    }

    // MARK: - Device

    @ViewBuilder
    private var deviceContent: some View {
        Section {
            if model.connected {
                let noDetails = device.battery == nil && device.firmware == nil && device.address == nil
                    && device.name == nil && device.interfaces.isEmpty
                if noDetails {
                    if device.refreshing || device.updatedAt == nil {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(rf("Reading device information…", "正在读取设备信息…"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(rf("Device details unavailable", "无法读取设备信息"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                if let pct = device.battery {
                    LabeledContent {
                        HStack(spacing: 6) {
                            Image(systemName: batterySymbol(pct)).foregroundStyle(batteryTint(pct))
                            Text("\(pct)%").monospacedDigit()
                        }
                    } label: { rowLabel(tr("Battery"), "bolt.fill") }
                }
                if let fw = device.firmware {
                    LabeledContent {
                        Text(fw).monospacedDigit().foregroundStyle(.secondary)
                    } label: { rowLabel(tr("Firmware"), "cpu") }
                }
                if let addr = device.address {
                    LabeledContent {
                        Text(addr)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    } label: { rowLabel(tr("Bluetooth address"), "dot.radiowaves.left.and.right") }
                }
                if let name = device.name {
                    LabeledContent {
                        Text(name)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    } label: { rowLabel(tr("Serial"), "number") }
                }
                if let vid = device.vendorID, let pid = device.productID {
                    LabeledContent {
                        Text("\(vid) / \(pid)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    } label: { rowLabel(tr("Vendor / Product"), "tag") }
                }
                if !device.interfaces.isEmpty {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(device.interfaces) { i in
                                HStack(spacing: 8) {
                                    Text(i.usageDescription)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 92, alignment: .leading)
                                    Text(i.label).font(.system(size: 11))
                                    Spacer()
                                    Text(rf("in \(i.maxInput) / feat \(i.maxFeature)",
                                            "输入 \(i.maxInput) / 特性 \(i.maxFeature)"))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        rowLabel(rf("HID interfaces (\(device.interfaces.count))",
                                    "HID 接口（\(device.interfaces.count)）"), "list.bullet.indent")
                    }
                }
            } else {
                Text(tr("Remote not connected"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                Text(tr("Hardware"))
                Spacer()
                Button {
                    device.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10))
                }
                .buttonStyle(.borderless)
                .disabled(device.refreshing)
                .help(rf("Refresh device information", "刷新设备信息"))
            }
        }

        Section {
            permissionRow(title: tr("Input Monitoring"), icon: "keyboard",
                          granted: inputMonitoringGranted,
                          settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
            permissionRow(title: tr("Accessibility / Control"), icon: "hand.raised.circle",
                          granted: accessibilityGranted,
                          settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        } header: {
            HStack {
                Text(tr("Permissions"))
                Spacer()
                Button {
                    refreshPermissions()
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10))
                }
                .buttonStyle(.borderless)
                .help(rf("Re-check permissions", "重新检查权限"))
            }
        } footer: {
            Text(rf("On newer macOS versions, control permissions may appear under Privacy & Security > System & App Protection Overrides.", "在较新的 macOS 中，控制权限可能位于「隐私与安全性」的系统与应用保护覆盖中。"))
        }

        if model.onOpenTouchMonitor != nil {
            Section {
                Button {
                    model.onOpenTouchMonitor?()
                } label: {
                    rowLabel(tr("Open Touch Monitor"), "waveform.path.ecg")
                }
            } header: {
                Text(tr("Diagnostics"))
            } footer: {
                Text(rf("Inspect live clickpad contact coordinates, contact ellipse, and Z-force hover curve.", "实时查看触控板坐标、接触椭圆与 Z 轴压力/悬停曲线。"))
            }
        }
    }

    // MARK: - General

    @ViewBuilder
    private var generalContent: some View {
        Section {
            Toggle(isOn: Binding(
                get: { launchAtLogin },
                set: { wanted in
                    do {
                        try LaunchAtLogin.setEnabled(wanted)
                        launchAtLoginError = nil
                    } catch {
                        launchAtLoginError = error.localizedDescription
                    }
                    launchAtLogin = LaunchAtLogin.state.isOn
                }
            )) {
                rowLabel(tr("Start at login"), "arrow.up.forward.app")
            }
            .disabled(LaunchAtLogin.state == .unavailable)
        } header: {
            Text(tr("Startup"))
        } footer: {
            Text(launchAtLoginError.map { rf("Couldn't change it: \($0)", "无法更改：\($0)") }
                 ?? LaunchAtLogin.note
                 ?? rf("Start RemoteFlow when you log in.", "登录 Mac 后自动启动 RemoteFlow。"))
                .font(.system(size: 11))
                .foregroundStyle(launchAtLoginError == nil ? Color.secondary : Color.red)
        }

        Section {
            Toggle(rf("Send after Typeless dictation", "Typeless 听写后自动发送"), isOn: $autoSend)
        } header: {
            Text(tr("Dictation"))
        } footer: {
            Text(rf("Presses Return in a recognized Codex input after a remote dictation paste.", "遥控听写内容粘贴到已识别的 Codex 输入框后，自动按回车。"))
        }

        Section {
            LabeledContent {
                Text(ConfigStore.path.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            } label: {
                rowLabel(tr("Config file"), "doc.text")
            }
            HStack(spacing: 10) {
                Button {
                    NSWorkspace.shared.open(ConfigStore.path)
                } label: {
                    Label(tr("Open in Editor"), systemImage: "square.and.pencil")
                }
                .disabled(!model.configFileExists)
                Button {
                    if FileManager.default.fileExists(atPath: ConfigStore.path.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([ConfigStore.path])
                    } else {
                        NSWorkspace.shared.open(ConfigStore.path.deletingLastPathComponent())
                    }
                } label: {
                    Label(tr("Reveal in Finder"), systemImage: "folder")
                }
                Spacer()
            }
        } header: {
            Text(tr("Configuration"))
        } footer: {
            Text(rf("Edits to config.jsonc hot-reload automatically.", "修改 config.jsonc 后会自动热重载。"))
        }

        Section {
            Button(role: .destructive) {
                withAnimation { model.resetToDefaults() }
            } label: {
                rowLabel(tr("Reset all tuning to defaults"), "arrow.counterclockwise")
            }
            .disabled(!model.configFileExists)
        }
    }

    // MARK: - Helpers

    private func presetTitle(_ preset: PointerPreset) -> String {
        switch preset {
        case .precise:  return rf("Precise", "精准")
        case .balanced: return rf("Balanced", "均衡")
        case .fast:     return rf("Fast", "快速")
        }
    }

    private func presetSubtitle(_ preset: PointerPreset) -> String {
        switch preset {
        case .precise:  return rf("Fine control", "细节定位")
        case .balanced: return rf("Default feel", "默认手感")
        case .fast:     return rf("Wide reach", "快速跨越")
        }
    }

    private func batterySymbol(_ pct: Int) -> String {
        switch pct {
        case ..<13:  return "battery.0"
        case ..<38:  return "battery.25"
        case ..<63:  return "battery.50"
        case ..<88:  return "battery.75"
        default:     return "battery.100"
        }
    }

    private func batteryTint(_ pct: Int) -> Color {
        pct < 20 ? .red : (pct < 40 ? .orange : .secondary)
    }

    private func permissionRow(title: String, icon: String, granted: Bool, settingsURL: String) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(granted ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(granted ? rf("Granted", "已授权") : rf("Not granted", "未授权"))
                        .font(.system(size: 12))
                        .foregroundStyle(granted ? Color.secondary : Color.orange)
                }
                if !granted {
                    Button(rf("Open Settings", "打开设置")) {
                        if let url = URL(string: settingsURL) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
            }
        } label: {
            rowLabel(title, icon)
        }
    }

    private func rowLabel(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(.tint).frame(width: 18)
            Text(tr(title)).font(.system(size: 13))
        }
    }

    private func slider(icon: String, title: String, value: Binding<Double>,
                        range: ClosedRange<Double>, minIcon: String, maxIcon: String,
                        display: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                rowLabel(title, icon)
                Spacer()
                Text(display(value.wrappedValue))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 9) {
                Image(systemName: minIcon).font(.system(size: 11)).foregroundStyle(.tertiary)
                Slider(value: value, in: range)
                    .labelsHidden()
                Image(systemName: maxIcon).font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 3)
    }
}
