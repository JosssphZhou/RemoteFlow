# Siri Remote Mic — CoreAudio HAL virtual device (option B)

Select **Siri Remote Mic** in the app that needs sound. Hold Siri and speak into the remote.
When the stream stops, RemoteFlow returns silence. The driver reads only the remote ring
and leaves your Mac’s built-in microphone and default input settings alone.

The capture service creates `/RFRemoteMicAudio` before listening for audio demand. It uses
mode `0640` with owner `root` and group `_coreaudiod`. The HAL checks the shared memory
descriptor and maps it read-only. Unprivileged clients use CoreAudio and normal microphone
permissions.

## Test the installed device

Build with `./build.sh` for offline tests. After installing the add-on, run
`./live_device_test.sh 15` as the logged-in user. Grant microphone permission if prompted.
While the probe is open, hold the remote’s Siri button, speak for several seconds, then
release. The test opens only `SiriRemoteMic_UID` and reports 48 kHz mono sample count,
RMS, peak and the count above 0.001. It saves no audio or Bluetooth logs. A pass confirms
sustained signal, not speech recognition. Exit 2 indicates missing or weak signal.
To check idle silence, repeat without pressing Siri and look for zero RMS and peak.

## Attribution / license

`vendor/BlackHole.c` and `vendor/BlackHole-LICENSE.txt` are **pristine, unmodified** BlackHole
(© 2019–2026 Existential Audio Inc., GPL-3.0). The fork is `SiriRemoteMic.c`; product configuration
is isolated in `SiriRemoteMic.config.h`, injected with `clang -include`, so the upstream source stays
re-syncable. This whole repo is GPL-3.0, so incorporating GPL-3.0 code is clean; add the BlackHole
copyright to `NOTICE` when this integrates. Do not commit BlackHole's icon or branding.

## Build, install and remove

Use the [RemoteFlow Mic setup app](../setup/README.md) to install or remove the driver, router and capture service together. The developer script here only builds and tests a local driver.

## Historical validation of the upstream driver

- **VALIDATED ON THE REAL HOST (2026-07-23, post-fix).** The fixed bundle was installed under an
  auto-rollback watchdog (rm + `killall coreaudiod` on any sustained `coreaudiod` ≥85%). Both prior
  storm paths are now clean: **load/reconciliation** settled to idle within ~2 s (a one-sample 87%
  transient is normal `coreaudiod` restart, not the storm), and **client-open IO** peaked at only
  **6%** (the earlier incident hit 100%+). A CoreAudio consumer opened the device and received
  **147,456 non-silent samples** from the test producer (`PASS — shared-memory audio reached a
  CoreAudio consumer`). The device is mono/48 k/input-only and did **not** hijack the default input
  (built-in mic remained default; `kCanBeDefaultDevice=false` held). `coreaudiod` idle ~3% after.
- **Shipping integration:** Full Setup installs the fixed bundle with the same 25-second watchdog,
  preserves any previous plug-in for rollback, and includes a dedicated uninstaller.
- **The earlier storm (for history):** a test of the *unfixed* bundle drove `coreaudiod` over 100% CPU
  and needed a reboot; that is what motivated the 10 HAL fixes below. It is fixed, not merely avoided.
- **Mechanism proven:** the shared-memory IPC transport (also independently 144,384 samples earlier).
- **Revised HAL offline PASS:** one static 48 kHz mono input device; no Box, mirror device, output
  stream or missing icon; default-device eligibility disabled. UID translation, timestamps, every
  published property, exact buffer sizes/canaries, no-producer silence and 20,000 reconciliation
  cycles pass in a fake-host process. ASan and UBSan also pass.
- **Router offline PASS:** the real 3,071-line trace yields 804/804 decoded frames, 771,840 samples,
  RMS 3232.3, peak 32767, no decode errors.
- **Remaining risk:** broader macOS/firmware coverage and full long-running clock-drift hardening.

`install.sh` intentionally requires an explicit system-audio risk token, refuses to overwrite an
installed bundle, and separately refuses while the stale preferred UID remains. Do not bypass these
gates without a newly approved, bounded test and a rollback watchdog.

## Config surface (`SiriRemoteMic.config.h`)

`kDevice_Name` "Siri Remote Mic" · `kManufacturer_Name` "Holodata.au" · `kPlugIn_BundleID`
au.holodata.SiriRemoteMic · `kDriver_Name` "SiriRemoteMic" · `kHas_Driver_Name_Format` 0 (no "2ch"
suffix). Factory UUID (Info.plist) `75E269CD-FD8C-457E-B1A9-BDEED64F001F`, freshly generated so it can
never collide with a BlackHole install; it maps to the pristine `BlackHole_Create` factory symbol.

Safety overrides also set `kPlugIn_HasBox=false`, `kPlugIn_HasDevice2=false`,
`kDevice_HasIcon=false`, `kCanBeDefaultDevice=false` and
`kCanBeDefaultSystemDevice=false`.
