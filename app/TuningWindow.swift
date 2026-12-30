import AppKit
import SwiftUI

final class TuningWindowController {
    private var window: NSWindow?
    private let model: SettingsModel
    private let state = SelectionState()
    private var closeObserver: NSObjectProtocol?

    private final class SelectionState: ObservableObject {
        @Published var section: TuningSection = .pointer
    }

    private struct Host: View {
        @ObservedObject var model: SettingsModel
        @ObservedObject var state: SelectionState
        var body: some View {
            TuningView(model: model, selection: $state.section)
        }
    }

    init(model: SettingsModel) {
        self.model = model
    }

    deinit {
        if let obs = closeObserver { NotificationCenter.default.removeObserver(obs) }
    }

    func show(section: TuningSection? = nil) {
        if let section {
            state.section = section
        }
        if window == nil {
            let hosting = NSHostingController(rootView: Host(model: model, state: state))
            hosting.sizingOptions = []
            let win = NSWindow(contentViewController: hosting)
            win.title = rf("RemoteFlow - Tuning & Settings", "RemoteFlow — 调校与设置")
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            win.isReleasedWhenClosed = false
            win.appearance = NSAppearance(named: .darkAqua)
            win.minSize = NSSize(width: 660, height: 500)
            win.setContentSize(NSSize(width: 720, height: 580))
            win.center()
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: win, queue: .main
            ) { [weak self] _ in
                self?.model.device.stop()
                self?.window = nil
                if let observer = self?.closeObserver {
                    NotificationCenter.default.removeObserver(observer)
                }
                self?.closeObserver = nil
            }
            window = win
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

enum TuningSnapshot {
    static func renderAndExit(to path: String, section: TuningSection = .pointer) {
        NSApp.setActivationPolicy(.accessory)
        let config = ConfigStore.loadConfig()
        let model = SettingsModel(initial: TuneSettings(seed: config.settings))
        model.config = config
        model.connected = true
        let root = TuningView(model: model, selection: .constant(section))
            .frame(width: 720, height: 580)
            .environment(\.colorScheme, .dark)
        let hosting = NSHostingView(rootView: root)
        hosting.appearance = NSAppearance(named: .darkAqua)
        hosting.frame = NSRect(x: 0, y: 0, width: 720, height: 580)
        hosting.layoutSubtreeIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            exit(1)
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            exit(1)
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            exit(0)
        } catch {
            fputs("snapshot failed: \(error)\n", stderr)
            exit(1)
        }
    }
}
