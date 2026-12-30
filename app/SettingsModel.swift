//
//  SettingsModel.swift
//  HyperVibe (settings UI)
//

import Foundation
import Combine

/// Observable wrapper around TuneSettings. Any change persists and applies live.
final class SettingsModel: ObservableObject {
    @Published var tune: TuneSettings {
        didSet {
            guard tune != oldValue else { return }
            // Persistence is via config.jsonc (SiriRemoteApp.persistTuneToConfig) — config is the
            // single source of truth; there's no separate UserDefaults store.
            onApply?(tune)
        }
    }

    /// Live connection status shown in the window header.
    @Published var connected: Bool = false

    /// The tuning sheet starts polling. Window close also stops it if SwiftUI skips onDisappear.
    let device = DeviceInfo()

    /// The live parsed config (modes / bindings / appProfiles), refreshed on hot-reload.
    /// Read-only for the "Layout" tab. Set by AppDelegate at load and on every config reload.
    @Published var config: Config?

    /// Set by AppDelegate to push values into the running TouchHandler.
    var onApply: ((TuneSettings) -> Void)?
    /// Set by AppDelegate to open the dedicated Tuning & Settings window.
    var onOpenTuning: (() -> Void)?
    /// Set by AppDelegate to open the live Touch Monitor window.
    var onOpenTouchMonitor: (() -> Void)?
    /// Set by AppDelegate to request opening the Wheel editor inside the Controls window.
    @Published var pendingOpenWheel: Bool = false

    init(initial: TuneSettings) {
        self.tune = initial
    }

    func resetToDefaults() {
        tune = .default
    }
}
