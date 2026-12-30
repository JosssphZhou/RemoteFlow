# RemoteFlow Mic

[Download RemoteFlow Mic for Apple silicon](https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-Mic-arm64.zip) | [中文](#中文)

This optional input works independently of the RemoteFlow button mappings. It targets the third-generation USB-C Siri Remote (A2854) and Apple silicon Macs. Bluetooth audio behavior varies by firmware and macOS version. Keep a second input available while testing.

1. Pair one compatible remote with the Mac. Get [Additional Tools for Xcode](https://developer.apple.com/download/all/?q=Additional%20Tools%20for%20Xcode) from Apple and copy Hardware/PacketLogger.app into Applications.
2. Close calls and recording apps. Unzip the download, open RemoteFlow Mic.app, choose **Install**, then approve the administrator prompt. Setup restarts Core Audio, verifies the input and watches for excessive CPU use for 25 seconds.
3. Choose **Siri Remote Mic** inside your recording or dictation app. Grant microphone access to that app. Hold the side button while speaking and release it to return to silence. This input does not mix in the Mac microphone. The voice button’s keyboard shortcut is configured separately in RemoteFlow.
4. To update or uninstall, open the same setup app. Uninstall removes the driver and helper, leaving your own PacketLogger app and button mappings intact.

A privileged service checks that a client has opened the input before starting PacketLogger. While the input is in use, the service temporarily enables live Bluetooth diagnostics if the Mac has no pre-existing trace policy. This can expose unrelated Bluetooth traffic to the diagnostic process. RemoteFlow pipes the stream through memory, filters for the connected remote and keeps no raw log. Quit recording apps to end the session. A background client that keeps the device open also keeps diagnostics active. The service restores settings it owns on close and checks for an interrupted session on startup.

## 中文

[下载 RemoteFlow Mic（Apple 芯片版）](https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-Mic-arm64.zip)

此组件适用于第三代 USB-C Siri Remote（A2854）和 Apple 芯片 Mac。蓝牙音频格式会随固件和系统版本变化，建议先保留备用输入设备。

1. 将一只兼容遥控器与 Mac 配对。从 Apple 下载 [Additional Tools for Xcode](https://developer.apple.com/download/all/?q=Additional%20Tools%20for%20Xcode)，把 Hardware 文件夹里的 PacketLogger.app 放入「应用程序」。
2. 先结束通话和录音。解压下载的文件，打开 RemoteFlow Mic.app，点「安装」并确认管理员提示。安装会重启系统音频，确认设备已注册，并观察 25 秒内的处理器占用。
3. 在听写或录音应用里选择 **Siri Remote Mic** 并授权该应用使用麦克风。按住遥控器侧面的语音键说话，松开后输入静音。语音键对应的快捷键仍在 RemoteFlow 中配置。组件不会混入 Mac 麦克风的声音，也不会主动改掉系统默认输入。
4. 再次打开同一个安装应用即可更新或卸载。卸载只移除驱动和配套服务，保留你的 PacketLogger 应用和按键映射。

有应用打开此输入时，系统服务才会启动 PacketLogger。如果系统没有已有的跟踪策略，服务会临时开启蓝牙实时诊断。诊断进程可能接触其他蓝牙通信。RemoteFlow 在内存中按配对设备筛选，不保存原始蓝牙记录。最后一个使用该输入的应用释放设备后，服务会结束诊断并恢复自己改动的设置。如果后台应用持续占用输入，诊断也会持续。服务重启时会检查上一次是否异常中断。

## Build and verify

Build on an Apple silicon Mac with Xcode, Python 3, a Developer ID Application identity and the source tree. The release source ZIP includes the pinned Opus tarball. A Git checkout downloads it on the first build. The build verifies its SHA-256 before extraction. Apple PacketLogger is installed separately on the destination Mac.

```sh
export REMOTE_FLOW_SIGN_IDENTITY="Developer ID Application: YOUR NAME (TEAMID)"
bash mic/setup/build.sh
```

The final line gives the staging directory. The local ZIP contains a signed installer. Notarization and publication are separate steps. The component uses the upstream [SiriRemoteForge](https://github.com/HOLODATA-COM/SiriRemoteForge) microphone pipeline, BlackHole and Opus. See [NOTICE](../../NOTICE).

To check the installed device, run these commands without sudo. The second command waits up to five minutes for a sustained signal and silence. It reports only aggregate levels and frame counts.

```sh
bash mic/driver/build.sh
bash mic/driver/live_device_test.sh --wait-for-voice
```
