//
//  SettingsModel.swift
//  HyperVibe (settings UI)
//

import Foundation
import Combine

/// Observable wrapper around TuneSettings. Any user change persists and applies live.
final class SettingsModel: ObservableObject {
    private var suppressApply = false

    @Published var tune: TuneSettings {
        didSet {
            guard tune != oldValue, !suppressApply else { return }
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
    /// Tracks whether `ConfigStore.path` currently exists on disk independently of `Config` equality,
    /// so onboarding updates in both directions even when a restored file equals the minimal fallback.
    @Published var configFileExists: Bool = FileManager.default.fileExists(atPath: ConfigStore.path.path)

    /// Set by AppDelegate to push user-driven tuning edits into the running app and persist them.
    var onApply: ((TuneSettings) -> Void)?
    /// Set by AppDelegate to apply reloaded tuning values without marking them dirty or writing back.
    var onSyncTune: ((TuneSettings) -> Void)?
    /// Set by AppDelegate to open the dedicated Tuning & Settings window.
    var onOpenTuning: (() -> Void)?
    /// Set by AppDelegate to open the live Touch Monitor window.
    var onOpenTouchMonitor: (() -> Void)?
    /// Set by AppDelegate to save Controls edits merged with any pending tuning, clearing dirty state only on success.
    var onSaveConfig: ((Config) throws -> Config)?
    /// Set by AppDelegate to flush pending debounced tune writes before a Wheel save reads disk.
    var onFlushPendingTune: (() throws -> Void)?
    /// Set by AppDelegate so onboarding profile creation uses the same dirty-aware sync path as reload.
    var onProfileCreated: ((Config) -> Void)?
    /// Set by AppDelegate to request opening the Wheel editor inside the Controls window.
    @Published var pendingOpenWheel: Bool = false

    init(initial: TuneSettings) {
        self.tune = initial
    }

    /// Apply tuning values reloaded from disk without triggering user-edit persistence.
    func applyReloadedTune(_ newTune: TuneSettings) {
        suppressApply = true
        tune = newTune
        suppressApply = false
        onSyncTune?(newTune)
    }

    func resetToDefaults() {
        tune = .default
    }
}
