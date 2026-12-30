<p align="center">
  <a href="https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-Wheel-EN.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/remoteflow-still.webp">
      <img src="docs/images/remoteflow-hero.webp" width="100%" alt="RemoteFlow 英文演示。在轮盘中选择备忘录、GitHub 或全选，再把播放与暂停键设为 ⌘A。">
    </picture>
  </a>
</p>

<h3 align="center">用你的 Apple TV 遥控器控制你的 Mac。</h3>

<p align="center">
  <a href="https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-0.1.0-beta.2-arm64.zip"><img src="docs/images/download-mac.zh-CN.svg" width="174" height="46" alt="下载 RemoteFlow Mac 版（Apple 芯片，ZIP）"></a><br>
  <sub>配备 Apple 芯片的 Mac（macOS 13 及以上）和第三代 USB-C Siri Remote（A2854）</sub><br>
  <sub>已使用 Developer ID 签名并通过 Apple 公证。<a href="#从源码编译">从源码编译</a></sub>
</p>

<!-- badges:start -->
<p align="center">
  <a href="https://github.com/JosssphZhou/RemoteFlow/stargazers"><img src="https://img.shields.io/github/stars/JosssphZhou/RemoteFlow" alt="GitHub stars"></a>
  <a href="https://github.com/JosssphZhou/RemoteFlow/releases/tag/v0.1.0-beta.2"><img src="https://img.shields.io/badge/RemoteFlow-0.1.0%20Beta%202-blue" alt="RemoteFlow 0.1.0 Beta 2"></a>
  <a href="https://github.com/JosssphZhou/RemoteFlow/actions/workflows/ci.yml"><img src="https://github.com/JosssphZhou/RemoteFlow/actions/workflows/ci.yml/badge.svg?branch=main" alt="主分支自动构建"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue" alt="GPL-3.0-or-later"></a>
</p>
<!-- badges:end -->

<p align="center">
  <a href="README.md">English</a> | 简体中文<br>
  <a href="https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-Wheel-EN.mp4">英文宣传片（12 秒，有声 MP4）</a> | <a href="https://github.com/JosssphZhou/RemoteFlow/releases/tag/v0.1.0-beta.2">版本说明</a>
</p>

## RemoteFlow 是什么

RemoteFlow 是一款开源的 Mac 菜单栏应用。按住遥控器的语音键，就能用听写应用选定的麦克风把想法听写到备忘录。按一下电视键，常用应用、网址和快捷键就会出现在同一个轮盘里。换个应用，同一个按键也能换个用法。

## 为什么用 RemoteFlow

上游 [codex-siri-remote](https://github.com/luobosibing2/codex-siri-remote/blob/3da8bc74cc840c3e048448de203586cd24108f6a/app/AppWheel.swift#L324-L384) 和 [SiriRemoteForge](https://github.com/HOLODATA-COM/SiriRemoteForge/blob/b4b72f0a0213002a23a85bd1c4b1214b3ac041bf/app/AppWheel.swift#L324-L384) 的轮盘根据 Mac 指针位置选择应用。RemoteFlow 直接读取手指在遥控器圆环上的位置，还能把三种操作放进同一个轮盘。

- **选中目标，鼠标指针留在原处。** 手指滑到对应方向，抬手后仍然保留选中项。按中心键执行，按返回键取消。
- **把备忘录、GitHub 和全选放在一起。** 打开应用、访问网址，或向当前窗口发送 ⌘A。在「轮盘」里就能增删和排序。
- **按一下想改的键。** 直接点屏幕上的按键，或从右上角「…」打开「识别遥控器按键」，再按一下实体键。比如让播放与暂停键在备忘录里全选，在 Keynote 里翻到下一页。
- **一个键做完几步操作。** 按名称运行 Mac 上的「快捷指令」，或在「连续快捷键」里填写最多 32 组按键。试试 `cmd+a, cmd+c`，一次按键就能全选并复制文稿内容。

<p align="center">
  <img src="docs/images/controls-zh.webp" width="520" alt="RemoteFlow 中文界面，播放与暂停键亮起，旁边的浮层显示单按已设为 ⌘A"><br>
  <sub>图中已将播放与暂停键设为全选。推荐配置中，这个键对应回车。</sub>
</p>

## 怎么用

### 配对和安装

1. 退出其他遥控工具。在 Mac 上打开「系统设置 → 蓝牙」。将遥控器靠近 Mac，同时按住 **返回键和音量加键**，在蓝牙列表中选中遥控器。
2. 解压 [Mac 版安装包](https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-0.1.0-beta.2-arm64.zip)，将 **RemoteFlow.app** 拖入「应用程序」并打开。点菜单栏里的遥控器图标进入设置。
3. 在「隐私与安全性」中允许「辅助功能」和「输入监控」，分别用于控制键鼠和读取遥控器输入。如果系统将控制权限列在「系统与 App 保护覆盖」下，请在那里选择 RemoteFlow。按提示重新启动 RemoteFlow。切换桌面或运行 AppleScript 时，系统还可能请求「自动化」权限。
4. 选择推荐配置、空白配置，或复制已有的 HyperVibe 配置。原文件保持不变。配置中的 Shell 和 AppleScript 可以在本机执行命令，请只导入可信文件。

### 用遥控器收音（实验功能）

[下载 RemoteFlow Mic](https://github.com/JosssphZhou/RemoteFlow/releases/download/v0.1.0-beta.2/RemoteFlow-Mic-arm64.zip) | [安装与卸载说明](mic/setup/README.md#中文)

Mac 没有麦克风时，可以用第三代 USB-C Siri Remote 收音。此组件需单独安装，需要 Apple PacketLogger 和管理员授权。在听写应用中选 **Siri Remote Mic**，按住侧面的语音键说话，松开即静音。只要有应用占用这个输入，蓝牙实时诊断就会保持开启。

### 试试宣传片里的操作

1. 点屏幕上的「播放与暂停」。保留「所有应用」，或从这个菜单选「添加」，给备忘录单独建一份配置。没有改过的键会沿用全局设置。
2. 点「单按」，将动作设为「快捷键」。点「录制」后按 ⌘A，或输入 `cmd+a`。点「保存」，打开一条备忘录试试全选。
3. 点屏幕上的电视键，选「编辑轮盘」。保留「备忘录」，再添加「网址」`https://github.com` 和「快捷键」`cmd+a`。使用推荐配置时，按实体遥控器上的电视键打开轮盘。关掉轮盘后，沿圆环滑动就能滚动页面。

右上角「…」里也能打开「轮盘」和「触控」。点中心键可以设置轻扫手势，点按键浮层中的「更多手势」可以设置三击和分段长按。

<details>
<summary>查看推荐键位与配置说明</summary>

| 按键 | 操作 |
| --- | --- |
| 语音键 | 按住时模拟 Fn，使用听写应用选定的麦克风 |
| 电视键 | 打开或关闭轮盘 |
| 返回键 | 单按删除，长按连续删除，轮盘打开时取消选择 |
| 播放与暂停 | 回车 |
| 音量加 / 减 | 撤销 / 重做 |
| 电源键 | 最小化当前窗口 |

配置保存在 `~/.config/remoteflow/config.jsonc`，可参考[推荐配置示例](examples/wheel.jsonc)。如果 Codex 安装在其他位置，请在「轮盘」里重新选择应用。

Typeless 听写后自动回车默认关闭。开启后，在程序能识别的中文 Codex 输入框里，文字可能未经再次确认就直接发送。为避免误打开「音乐」，RemoteFlow 运行时会暂停系统遥控服务，正常退出后恢复。

</details>

### 从源码编译

安装带有 macOS SDK 的 Xcode，在仓库根目录运行以下命令。

```sh
cd app
./build.sh
HYPERVIBE_VERSION=0.1.0 HYPERVIBE_SIGN_MODE=adhoc ./create_app_bundle.sh
open RemoteFlow.app
```

本地构建使用临时签名。RemoteFlow 用到了 macOS 私有框架，系统更新可能影响兼容性。我们已在 Mac Studio 上用实体 Siri Remote 测试光标移动。[上游文档](UPSTREAM.md)中的安装脚本仅供旧项目使用。

## 社区

[反馈问题或建议功能](https://github.com/JosssphZhou/RemoteFlow/issues/new/choose) | [参与贡献](CONTRIBUTING.md) | [报告安全问题](SECURITY.md)

如果 RemoteFlow 对你有帮助，欢迎[点亮 Star](https://github.com/JosssphZhou/RemoteFlow)。

<p align="center"><img src="assets/logo.png" width="48" alt="RemoteFlow"></p>

<p align="center"><sub>项目基于 <a href="https://github.com/luobosibing2/codex-siri-remote">codex-siri-remote</a> 和 <a href="https://github.com/HOLODATA-COM/SiriRemoteForge">SiriRemoteForge</a>。查看<a href="NOTICE">上游署名</a>和 <a href="LICENSE">GPL-3.0-or-later 许可证</a>。</sub></p>
