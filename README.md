# Skydive WG2 · 手机控制连接实验

本分支以独立应用身份安装。首次使用选择 Wi-Fi 直连，保留 Wi-Fi，仅打开 Hiddify，不需要 WireGuard。请关闭当前无线网络的手动电脑代理，以免误判。直连使用设备发布的服务地址，执行原有配对和认证，可能因系统的同机连接限制失败。不会自动切换到回环。

在设置的手机控制中切换路径。WG 回环需要 SideStore 的 WireGuard 配置，WG 动态端口还会采用设备公布的服务端口。连接前退出 WG1 以避免端口冲突。回环测试只发送随机值，不包含屏幕和配对资料。画面计数不表示外网质量。开发者镜像挂载和签名仍需独立完成。请勿公开上传配对码、订阅或隐私屏幕。若手机卡死，请停止测试。

Actions 选择 WG2 和 wg2 分支打包。下方为上游历史说明。

---

# Skydive WG1 · 非官方实验版

本分支单独安装，使用 WireGuard 的 SideStore 配置。启用该隧道后再打开手机设置，配对时选 Skydive WG1。连接失败时记录界面的阶段及数据包计数。计数仅表示本次尝试的本机数据流动，不能证明触控已就绪。不要公开配对码或密钥。

手动运行 Actions 中的 WG1，下载未签名的 IPA。构建需要 Xcode 27。请勿将测试版用于敏感屏幕，遇到系统卡死请停止测试。原版说明和下载链接仅供参考。

Based on [wznyun/skydive-ios](https://github.com/wznyun/skydive-ios/commit/e08ee0d) and [PlayProxy](https://github.com/PlayLoader/PlayProxy/tree/d9ed1e40551d1aed6fcf96032707bd6e7b9735db). WG1 changes and the combined work are provided under [AGPL-3.0](Vendor/PlayProxy/LICENSE). Original files retain their notices and licenses. Changes on 2026-12-29 include app identity, local responder integration, limited destination, startup handling, aggregate diagnostics and build workflow.

---

<div align="center">

# 🪂 Skydive iOS 汉化版

**语音控制你的 iPhone · 非官方个人项目**

[📦 下载安装包](https://github.com/wznyun/skydive-ios/releases/tag/v0.30.0-zh.1) &nbsp;·&nbsp; [📖 简介](#-简介) &nbsp;·&nbsp; [🔀 对比原版](#-对比原版的改动) &nbsp;·&nbsp; [🛠️ 使用方式](#️-使用方式)

</div>

---

## 📖 简介

Skydive iOS 汉化版，语音控制 iPhone。连上 ChatGPT 后，对着手机说话，它就能跨应用点按、滑动、打字、回主屏幕。

> [!NOTE]
> 本项目为非官方个人项目，与 OpenAI、Apple 无关。需要有 Skydive 权限的 ChatGPT 账号。

---

## 🔀 对比原版的改动

| 项目 | 原版 | 汉化版 |
|:--|:--|:--|
| 界面语言 | 英文 | ✅ 约 585 处汉化 |
| 回环方式 | 自带 VPN 扩展 | ✅ 去掉自带扩展，改外部回环 |
| 签名要求 | 需支持 Network Extensions 的付费团队 | ✅ 免费 Apple ID 可自签 |
| 其余功能 | — | 与原版相同 |

---

## 🛠️ 使用方式

### 1️⃣ 下载

到 [Release](https://github.com/wznyun/skydive-ios/releases/tag/v0.30.0-zh.1) 下载未签名 IPA：`skydive-ios-zh-unsigned.ipa`。

### 2️⃣ 签名（二选一）

| 方式 | 工具 | 说明 |
|:--|:--|:--|
| 🆓 免费自签 | SideStore / iLoader X | 用免费 Apple ID 自签，7 天续签 |
| 🔐 证书签名 | 全能签 / 轻松签 | 导入 P12 证书签名 |

签名时改 bundle id，装好后信任证书，并开启开发者模式。

### 3️⃣ 开回环（三选一，只能开一个 VPN）

| 方式 | 操作 |
|:--|:--|
| 🚀 小火箭 | 设置 → 其它 → 包含路由，填 `10.7.0.1/32`，保存后重连 |
| 🔁 LocalDevVPN | 打开 LocalDevVPN 的 VPN |
| 🧩 其他工具 | 其他支持 `10.7.0.1` 回环的工具 |

### 4️⃣ 配对使用

1. 手机连家里 Wi-Fi。
2. 打开 App，输入 6 位配对码完成配对。
3. 登录 ChatGPT Plus，即可语音控制。

---

## 🌐 Original README（原版说明）

<div align="center">
  <img src="Docs/Brand/skydive.webp" width="100%" alt="Skydive for iOS — Control your iPhone by voice">
  <br><br>
  <strong>iOS 27</strong> &nbsp; · &nbsp; Swift 6 &nbsp; · &nbsp; SwiftUI &nbsp; · &nbsp; Metal &nbsp; · &nbsp; WebRTC
  <br><br>
  <a href="#first-session">First session</a> &nbsp; · &nbsp;
  <a href="#build-for-iphone">Build for iPhone</a> &nbsp; · &nbsp;
  <a href="#privacy-and-control">Privacy</a> &nbsp; · &nbsp;
  <a href="#inside-the-app">Inside the app</a>
</div>

<br>

> **“Open Spotify and go to Your Library.”**<br>
> **“Keep the music playing and open Calculator.”**

Skydive lets you talk to your iPhone across apps. It shares the screen and microphone with OpenAI, then translates the assistant’s commands into taps, swipes, typing, and Home presses. Once you’ve installed and paired the app, you can unplug the Mac.

> [!NOTE]
> **Unofficial iOS client · v0.30.0 · Build 76**<br>
> This independent project has no affiliation with or endorsement from OpenAI or Apple. It requires a ChatGPT account with Skydive access. The connection is experimental, and service changes can break sign-in or live sessions.

## First session

| | On your iPhone |
|:--:|:--|
| **01** | **Connect ChatGPT.** Approve sign-in on OpenAI’s page. The app saves your session in the iPhone Keychain. |
| **02** | **Set up phone control.** Keep Wi-Fi on and your phone upright. Allow Local Network access and the local VPN. If prompted, follow the pairing instructions below. |
| **03** | **Start session.** Confirm sharing and allow the microphone. Wait for **Listening**, then say *“Open Calculator and tap seven.”* |
| **04** | **Check the result.** Tap the Live Activity to return to Skydive. Choose **Pause** to take a break or **Stop session** to finish. |

<details>
<summary><strong>Pair this iPhone for the first time</strong></summary>

In **Settings → Phone control**, tap **Start pairing**. Wait for six digits to appear before leaving Skydive. Open the iPhone’s **Settings → Privacy & Security → Developer Mode**, select **Skydive**, and enter the code. Keep it private.

Return to Skydive and tap **Done** when the screen and touch checks finish. Future sessions reuse the saved pairing.

</details>

<details>
<summary><strong>Using Tailscale or another VPN?</strong></summary>

Skydive’s [embedded tunnel](Docs/embedded-tunnel.md) routes phone-control traffic back to the iPhone. Activating it can disconnect another VPN, including Tailscale. Stopping voice control leaves the tunnel available for the next session.

To turn it off, open **Settings → Phone control → … → Disconnect** in Skydive. Reconnect your usual VPN if needed.

</details>

## Build for iPhone

Use a **physical iPhone running iOS 27** with Developer Mode enabled. On the Mac, select Xcode 27, prepare the phone in Xcode, and use an Apple development team that supports the Network Extensions capability.

Install Git, Python 3, XcodeGen, ripgrep and Rust via rustup. Ensure both `cargo` and `rustup` are on your path.

```sh
git clone https://github.com/JuanQuenga/skydive-ios.git
cd skydive-ios
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Set your unique bundle ID and team ID in the ignored local configuration.

```xcconfig
PROBE_BUNDLE_ID = com.example.skydive
PROBE_TEAM = YOUR_TEAM_ID
```

```sh
bash Scripts/build-macos.sh
open CellUseDemo.xcodeproj
```

The [build script](Scripts/build-macos.sh) fetches the pinned dependencies, builds the Rust bridge, generates the Xcode project, compiles an unsigned device build, and runs the Swift package tests. Select the **CellUseDemo** scheme and your iPhone in Xcode. Choose **Product → Run** to sign and install **Skydive**.

## Opening apps

Try “Open Spotify”, “Open Clock” or “Open Apple Maps”. Skydive keeps one app-service connection per paired session and handles launches alongside screenshot capture. It doesn’t terminate running apps or pass arguments. If the app service is unavailable, Skydive can still use Home or Search. Check the destination since a successful request doesn’t guarantee the app came to the front.

Use **Settings → Open apps directly** to turn this feature on or off. **Usage & history** separates time waiting for a launch request to be picked up, time spent in the app service and time waiting for the next screen.

For a fixed alarm routine, create a shortcut called **Skydive Alarms** in Apple Shortcuts. Choose your usual alarms and set the action to **Turn On** so running it twice doesn’t turn them off. Test it, then enable **Settings → Use my alarm shortcut**. Say “Run my alarm shortcut” from the listening screen. Only enable this if you trust the shortcut, since it can run all its actions. Skydive sends no parameters and allows one attempt per session. Requests for specific time ranges still use visual control in Clock.

## Privacy and control

> [!IMPORTANT]
> **Start session** shares your microphone and entire screen, including visible notifications. After the first confirmation, sharing starts with one tap. Returning to the app keeps sharing active until you pause or stop.

- **Your controls** · Use **Settings → Ask before sharing next time** to restore the confirmation. Sign out in Settings to remove the saved ChatGPT session.
- **Your data** · The local report records timings, command categories and outcomes. It excludes screenshots, audio, transcripts, typed text and coordinates. Skydive keeps the latest 20 reports on this iPhone, including start dates and build numbers. Use **Settings → Usage & history → Delete history** to clear them.
- **Your usage** · **Settings → Usage & history** shows available account limits and estimates the change during a session. Rounding, delayed updates and other activity can affect the estimate.
- **Your safety** · A delivered tap can still hit the wrong target. Supervise actions, silence sensitive notifications and pause before opening private screens. Avoid purchases, passwords and destructive actions.

### Starting with the Action Button

On supported iPhones, open **Settings → Action Button → Shortcut → Choose a Shortcut** and select **Start Skydive**. Press and hold the button to launch the app. The shortcut requires local authentication and follows the same sign-in, setup and sharing preferences as the Start button. It leaves an active or paused session alone.

### Reading feedback and reviewing a run

The compact Dynamic Island shows five microphone bars while listening, and switches to a short preview when Skydive replies. The app checks the latest sound levels every 40 ms while backgrounded and skips redundant updates. The flower turns as Skydive performs actions or changes state. iOS controls how often the display refreshes. Press and hold to read the full preview. Skydive asks iOS to expand the Island only for answers, explicit spoken replies, and issues or questions for you—routine UI actions stay quiet. Progress updates stay quiet. iOS controls expansion and may play a sound. If screen updates or touch control stall, press and hold the Island for recovery instructions.

Choose **Settings → Hide reply previews** to keep reply text in Skydive. If Live Activities are unavailable, you can still read answers in the app.

Tap the **speech bubbles** at the top left to read, copy or share a reply. The latest 30 replies are stored in a protected file on this iPhone, excluded from backups and separate from run reports. Swipe to delete one, use the trash button to clear all, or sign out to erase history. Opening replies keeps the current session sharing. Pause first to keep past answers off the shared screen.

Open **Settings → Usage & history** and choose a run. The timeline shows when a command arrived for processing, how long it spent waiting in the queue, and how long the app waited for a new screen after delivery. The scroll categories describe finger travel as a fraction of the screen (8%, 25%, or 64%). Actual list movement depends on the app. The timeline keeps the latest 512 events per run. Help and reply events record their category only.

### Screen capture and microphone

Skydive streams a sequence of screenshots over WebRTC. It skips duplicate frames, waits for fresh images after taps and checks whether a list is still moving after a scroll. Fast animations can still make the next action take longer.

Use **Settings → Test microphone** to check sound locally without starting a session. **Test phone control** checks screenshot capture over the local VPN. Neither test sends audio or screenshots to OpenAI.

<details>
<summary><strong>Why we left out HEVC capture and Automation Mode</strong></summary>

- **HEVC display streaming.** During testing, both Skydive and Voice Memos received silence, even after Skydive closed. Restarting the iPhone restored sound. An [Apple engineer explains](https://developer.apple.com/forums/thread/837948) that interactive Device Hub sessions disable microphone and camera input for privacy. That makes the display service a likely cause. We couldn't confirm why the silence persisted or isolate the codec itself.
- **Automation Mode.** We tried reading the accessibility state of switches before tapping them. iOS sometimes requested a passcode on every session, startup could stall, and the automation indicator sometimes remained after Stop. This build uses screenshots to locate controls. Check important results, especially alarms.

</details>

## Inside the app

| Layer | What it does |
|---|---|
| [SwiftUI](Examples/CellUseDemo/GlideHome.swift) · [Metal](Examples/CellUseDemo/SkydiveGlass.swift) | Renders the glass mark and manages session controls. The animation respects Reduce Motion. |
| [WebRTC](Examples/CellUseDemo/GlideLive.swift) | Carries microphone audio, screen frames, commands and acknowledgments directly between the phone and Skydive. |
| [Frame processing](Examples/CellUseDemo/SkydiveRenderer.swift) | Resizes screen images off the main thread and skips identical frames when the screen is idle. |
| [Touch delivery](Examples/CellUseDemo/GlideCommands.swift) | Maintains contact through a drag and rejects queued input from an earlier screen after navigation. |
| [Live Activity](Examples/SkydiveActivity/SkydiveWidget.swift) | Shows sharing status on the Lock Screen and short replies in the expanded Dynamic Island. |
| [Local diagnostics](Examples/CellUseDemo/GlideDiagnostics.swift) | Records the last run and separates screen processing time from command execution. |

<details>
<summary><strong>Run the app checks on macOS</strong></summary>

```sh
set -e
for check in audio live reconnect login diagnostics renderer glass; do
  bash "Scripts/test-${check}.sh"
done
```

The glass test needs a Metal-capable Mac. These checks cover local behavior. Voice recognition, account access and accurate placement on the Home Screen still require a physical-device test.

</details>

## Future features

**Optional spoken replies** · Skydive could use Grok text-to-speech to read replies aloud while you’re using another app. Only the reply text would go to Grok. Skydive would keep handling microphone input and phone control, and you could still read each reply in your inbox.

## Credits

Built on [cell-use](https://github.com/Raynan00/cell-use/tree/61871a1df2ffe9850c13b599318b6c4e4292daee), [DeviceHub](https://github.com/JaviSoto/device-hub-ios), [idevice](https://github.com/jkcoxson/idevice) and [WebRTC](https://github.com/stasel/WebRTC). The live connection follows [Freefall’s protocol notes](https://github.com/colonelpanic8/freefall/blob/main/docs/protocol.md).

The Skydive artwork comes from the ChatGPT Mac app. This project is independent of OpenAI. See [LICENSE](LICENSE), [NOTICE](NOTICE) and [third-party notices](THIRD_PARTY_NOTICES.md) for attribution.
