import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    init(model: SettingsModel) {
        self.model = model
    }

    private enum Panel: String, Identifiable {
        case wheel
        var id: String { rawValue }
    }
    @State private var panel: Panel?
    @State private var learning = false
    @State private var problem: String?
    private var setup: Bool { !model.configFileExists }
    private var legacy: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/siriremote/config.jsonc")
    }
    private func start(_ source: URL?) {
        do {
            let text = try source.map { try String(contentsOf: $0, encoding: .utf8) } ?? ConfigStore.minimalFallback
            let config = try ConfigLoader.load(text)
            try Data(text.utf8).write(to: ConfigStore.path, options: .withoutOverwriting)
            if let onCreated = model.onProfileCreated {
                onCreated(config)
            } else {
                model.config = config
                model.configFileExists = true
                model.applyReloadedTune(TuneSettings(seed: config.settings))
            }
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    var body: some View {
        GeometryReader { bounds in
            let scale = min(1, (bounds.size.height - 68) / 628)
            ZStack {
                RadialGradient(colors: [Color(hex: 0x34393E), Color(hex: 0x1E2125), Color(hex: 0x0B0C0E)],
                               center: UnitPoint(x: 0.45, y: 0.54), startRadius: 0, endRadius: 300)
                if setup {
                    RemoteView(highlightedKey: .constant(nil))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .disabled(true)
                        .scaleEffect(scale)
                    welcome
                } else if let config = model.config {
                    LayoutView(config: config, onSave: save, learning: $learning, openWheel: { present(.wheel) })
                        .frame(width: 184, height: 628)
                        .scaleEffect(scale)
                    moreMenu
                        .frame(width: 32, height: 30)
                        .padding(.top, 7).padding(.trailing, 9)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    if learning {
                        Button(rf("Press a button or click to cancel", "按下实体键，点此取消")) { learning = false }
                            .buttonStyle(.plain)
                            .padding(.vertical, 6).padding(.horizontal, 12)
                            .background(.regularMaterial, in: Capsule())
                            .keyboardShortcut(.cancelAction)
                            .padding(.bottom, 9)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                } else {
                    ProgressView(tr("Loading config…"))
                }
            }
            .frame(width: bounds.size.width, height: bounds.size.height)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear { syncSetupState(); consumePendingWheel() }
        .onChange(of: model.configFileExists) { exists in
            if !exists {
                panel = nil
                learning = false
            } else {
                consumePendingWheel()
            }
        }
        .onChange(of: model.pendingOpenWheel) { _ in syncSetupState(); consumePendingWheel() }
        .sheet(item: $panel) { page in
            switch page {
            case .wheel:
                if let config = model.config {
                    AppWheelSettingsView(items: config.settings.appWheel) { items in
                        try model.onFlushPendingTune?()
                        model.config = try ConfigStore.saveAppWheel(items)
                    }
                }
            }
        }
        .alert(rf("Couldn’t save settings", "无法保存设置"),
               isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button(rf("OK", "好")) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private func syncSetupState() {
        let exists = FileManager.default.fileExists(atPath: ConfigStore.path.path)
        if model.configFileExists != exists {
            model.configFileExists = exists
        }
    }

    private func consumePendingWheel() {
        guard model.pendingOpenWheel else { return }
        syncSetupState()
        model.pendingOpenWheel = false
        if !setup {
            present(.wheel)
        }
    }

    private func save(_ newConfig: Config) {
        do {
            let saved: Config
            if let onSave = model.onSaveConfig {
                saved = try onSave(newConfig)
            } else {
                try ConfigStore.save(newConfig)
                saved = newConfig
            }
            model.config = saved
        } catch {
            problem = error.localizedDescription
        }
    }

    private func present(_ page: Panel) {
        learning = false
        panel = page
    }

    private var moreMenu: some View {
        Menu {
            Button {
                learning.toggle()
            } label: {
                Label(learning ? rf("Cancel learning", "取消识别") : rf("Learn buttons", "识别遥控器按键"),
                      systemImage: "appletvremote.gen4")
            }
            Button { present(.wheel) } label: {
                Label(tr("Wheel"), systemImage: "circle.hexagongrid")
            }
            Divider()
            Button {
                learning = false
                model.onOpenTuning?()
            } label: {
                Label(tr("Tuning & Settings…"), systemImage: "slider.horizontal.3")
            }
            if model.onOpenTouchMonitor != nil {
                Button {
                    learning = false
                    model.onOpenTouchMonitor?()
                } label: {
                    Label(tr("Touch Monitor"), systemImage: "waveform.path.ecg")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(hex: 0xBCC1C7))
                .frame(width: 32, height: 30)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .accessibilityIdentifier("remote.more")
        .fixedSize()
        .accessibilityLabel(rf("More", "更多"))
        .help(rf("Learn buttons, wheel, tuning and diagnostics", "识别按键、轮盘、调校与诊断"))
    }

    private var welcome: some View {
        let migrate = FileManager.default.fileExists(atPath: legacy.path)
        return VStack(spacing: 14) {
            Text("RemoteFlow").font(.system(size: 23, weight: .semibold))
            Text(rf("Click a button to customize it.", "点按遥控器上的按键即可自定义。"))
                .foregroundStyle(Color(hex: 0xB7BCC2))
                .padding(.bottom, 12)
            if let url = Bundle.main.url(forResource: "wheel", withExtension: "jsonc") {
                setupButton(rf("Use recommended controls", "使用推荐配置"), primary: true) { start(url) }
            }
            setupButton(rf("Start with no bindings", "从空白配置开始")) { start(nil) }
            if migrate {
                Button(rf("Copy my HyperVibe settings", "复制原 HyperVibe 配置")) { start(legacy) }
                    .buttonStyle(.link)
                Text(rf("Only import trusted settings. They may run scripts.", "请只导入可信配置，其中可能包含脚本。"))
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, migrate ? 28 : 52)
        .padding(.top, 146)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(stops: [.init(color: Color(hex: 0x141517, opacity: 0), location: 0),
                                           .init(color: Color(hex: 0x141517, opacity: 0.97), location: 0.36),
                                           .init(color: Color(hex: 0x141517), location: 0.68)],
                                   startPoint: .top, endPoint: .bottom))
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func setupButton(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: primary ? .semibold : .medium))
                .foregroundStyle(primary ? Color(hex: 0x141517) : .white)
                .frame(width: 232, height: 38)
                .background(primary ? Color(hex: 0xF5F6F8) : .white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
