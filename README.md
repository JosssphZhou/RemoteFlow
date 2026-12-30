<p align="center">
  <a href="https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-Wheel-EN.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/remoteflow-still.webp">
      <img src="docs/images/remoteflow-hero.webp" width="100%" alt="RemoteFlow demo. Choose Notes, GitHub or Select All on the wheel, then map Play/Pause to ⌘A.">
    </picture>
  </a>
</p>

<h3 align="center">Control your Mac with your Apple TV Remote.</h3>

<p align="center">
  <a href="https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-0.1.0-beta.2-arm64.zip"><img src="docs/images/download-mac.svg" width="216" height="46" alt="Download RemoteFlow for Mac (Apple silicon, ZIP)"></a><br>
  <sub>Apple silicon | macOS 13+ | USB-C Siri Remote (3rd generation, A2854)</sub><br>
  <sub>Signed with Developer ID and notarized by Apple. <a href="#build-from-source">Build from source</a></sub>
</p>

<!-- badges:start -->
<p align="center">
  <a href="https://github.com/JosssphZhou/RemoteFlow/stargazers"><img src="https://img.shields.io/github/stars/JosssphZhou/RemoteFlow" alt="GitHub stars"></a>
  <a href="https://github.com/JosssphZhou/RemoteFlow/releases/tag/v0.1.0-beta.2"><img src="https://img.shields.io/badge/RemoteFlow-0.1.0%20Beta%202-blue" alt="RemoteFlow 0.1.0 Beta 2"></a>
  <a href="https://github.com/JosssphZhou/RemoteFlow/actions/workflows/ci.yml"><img src="https://github.com/JosssphZhou/RemoteFlow/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI on main"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue" alt="GPL-3.0-or-later"></a>
</p>
<!-- badges:end -->

<p align="center">
  English | <a href="README.zh-CN.md">简体中文</a><br>
  <a href="https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-Wheel-EN.mp4">English film (12 s, MP4 with sound)</a> | <a href="https://github.com/JosssphZhou/RemoteFlow/releases/tag/v0.1.0-beta.2">Release notes</a>
</p>

## What RemoteFlow is

RemoteFlow is an open-source Mac menu bar app for the Siri Remote. Hold the voice button to dictate into a note using the microphone selected in your dictation app. Press TV to bring up a wheel of apps, websites and keyboard shortcuts. Give the same button a different job in each app.

## Why RemoteFlow

The wheel in [codex-siri-remote](https://github.com/luobosibing2/codex-siri-remote/blob/3da8bc74cc840c3e048448de203586cd24108f6a/app/AppWheel.swift#L324-L384) and [SiriRemoteForge](https://github.com/HOLODATA-COM/SiriRemoteForge/blob/b4b72f0a0213002a23a85bd1c4b1214b3ac041bf/app/AppWheel.swift#L324-L384) follows the Mac pointer to pick an app. RemoteFlow reads your thumb’s position on the ring and lets you mix three kinds of actions.

- **Leave the pointer where it is.** Touch a sector, lift your thumb, then press the center to confirm. The selection stays put. Press Back to cancel.
- **Put Notes, GitHub and ⌘A on one wheel.** Open an app, visit a website or send a shortcut to the active window. Choose and reorder the items in **Wheel**.
- **Press the button you want to change.** Click the onscreen button, or choose **… → Learn buttons** and press the physical key. Make Play/Pause select all in Notes and advance a slide in Keynote.
- **Run several steps with one press.** Assign a macOS Shortcut by name, or enter up to 32 keystrokes under **Key sequence**. Try `cmd+a, cmd+c` to select and copy the text in a document.

<p align="center">
  <img src="docs/images/controls-en.webp" width="520" alt="RemoteFlow on macOS. Play/Pause is highlighted and its popover shows ⌘A for a single tap."><br>
  <sub>Play/Pause mapped to Select All. The recommended layout starts with Return.</sub>
</p>

## How to use

### Pair and install

1. Quit other remote utilities. Open **System Settings → Bluetooth** on your Mac. Hold **Back + Volume Up** on the remote near the Mac, then select it in Bluetooth.
2. Unzip the [Mac download](https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-0.1.0-beta.2-arm64.zip), drag **RemoteFlow.app** into **Applications** and open it. Look for the remote in the menu bar.
3. In **Privacy & Security**, allow **Accessibility** for keyboard and pointer actions and **Input Monitoring** for remote input. If your Mac lists control permissions under system and app protection overrides, select RemoteFlow there. Restart RemoteFlow if prompted. Switching desktops or running AppleScript may also prompt you for Automation access.
4. Choose the recommended layout, start blank or copy a HyperVibe profile. The original stays untouched. Only import profiles you trust. Shell and AppleScript actions can run commands on your Mac.

### Use the remote’s microphone (experimental)

[Download RemoteFlow Mic](https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-Mic-arm64.zip) | [Install or remove it](mic/setup/README.md)

On a Mac without a microphone, you can use the mic in a third-generation USB-C Siri Remote. Install this optional add-on separately from Beta 2. It requires Apple PacketLogger and administrator approval. Select **Siri Remote Mic** in your dictation app, then hold the side button to speak. Release it for silence. Live Bluetooth diagnostics stay active while an app uses this input.

### Try the setup in the film

1. Click **Play / Pause** on the onscreen remote. Leave **All apps** selected, or choose **Add…** from that menu to make a profile for Notes. Unchanged buttons inherit the global settings.
2. Choose **Tap → Keystroke**. Click **Record** and press ⌘A, or type `cmd+a`. Click **Save** and try it in a note.
3. Click **TV → Edit wheel**. Keep Notes and add **Website** (`https://github.com`) and **Keyboard shortcut** (`cmd+a`). With the recommended layout, press **TV** on the remote to open the wheel. When the wheel is closed, slide around the ring to scroll.

The **…** menu also opens **Wheel** and **Tuning**. Select the center button for swipe gestures, or **More gestures** on a button for triple taps and longer holds.

<details>
<summary>Recommended buttons and configuration</summary>

| Button | Action |
| --- | --- |
| Siri / voice | Hold Fn for dictation through the selected input |
| TV | Open or close the wheel |
| Back | Delete, hold to repeat, or cancel the wheel |
| Play / Pause | Return |
| Volume + / − | Undo / Redo |
| Power | Minimize the active window |

Settings live in `~/.config/remoteflow/config.jsonc`. See the [sample layout](examples/wheel.jsonc). If Codex is installed elsewhere, choose its actual location in Wheel.

Automatic Return after Typeless dictation is off by default. Enabling it can submit text without confirmation in a recognized Chinese-language Codex input field. RemoteFlow pauses the macOS remote service to prevent Music from opening and restores it on normal exit.

</details>

### Build from source

With Xcode and the macOS SDK installed, run these commands from the repository root.

```sh
cd app
./build.sh
HYPERVIBE_VERSION=0.1.0 HYPERVIBE_SIGN_MODE=adhoc ./create_app_bundle.sh
open RemoteFlow.app
```

Local builds use ad hoc signing. RemoteFlow uses private macOS frameworks, so updates can affect compatibility. We tested pointer movement with a physical Siri Remote on a Mac Studio. The installers in the [upstream guide](UPSTREAM.md) are for earlier projects.

## Community

[Report a bug or request a feature](https://github.com/JosssphZhou/RemoteFlow/issues/new/choose) | [Contribute](CONTRIBUTING.md) | [Report a security issue](SECURITY.md)

If RemoteFlow is useful to you, [give it a star](https://github.com/JosssphZhou/RemoteFlow).

<p align="center"><img src="assets/logo.png" width="48" alt="RemoteFlow"></p>

<p align="center"><sub>Based on <a href="https://github.com/luobosibing2/codex-siri-remote">codex-siri-remote</a> and <a href="https://github.com/HOLODATA-COM/SiriRemoteForge">SiriRemoteForge</a>. See <a href="NOTICE">credits</a> and the <a href="LICENSE">GPL-3.0-or-later license</a>.</sub></p>
