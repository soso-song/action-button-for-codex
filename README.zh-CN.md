# Action Button for Codex

[English](README.md)

**想到什么，直接跟 Codex 说，不用切 App。**

长按 iPhone 的操作按钮，说话。Codex 在你的 Mac 上干活，回答直接弹在你正在看的画面上。

<table>
<tr><th width="33%">长按按钮，松手，说话，<br>再点「停止并发送」</th><th width="33%">Codex 做完，<br>回答自己弹出来</th><th width="33%">再长按一次，<br>接着追问</th></tr>
<tr><td align="center"><img src="docs/ask.zh-CN.webp" width="250" alt="iPhone 正在全屏放视频，顶部的卡片显示「正在录音」，有「取消」和「停止并发送」两个按钮。"></td><td align="center"><img src="docs/answer.zh-CN.webp" width="250" alt="已经刷到下一条视频，顶部的卡片显示回答：3D 打印完成 51%；表格列出四家火锅店、怎么网上预约和当前等位，用绿点、黄点、红点标出。"></td><td align="center"><img src="docs/follow-up.zh-CN.webp" width="250" alt="又一条视频，第二个回答：比完了价格，订好下午 2:30 两位，写明到店怎么报，地址和时间放进了剪贴板和日历。"></td></tr>
<tr><td align="center">「我的 3D 打印到哪了？<br>附近有什么火锅店开着，<br>能网上预约？」</td><td align="center">点一下 Done<br>就关掉</td><td align="center">「跟 Uber Eats、DoorDash<br>和饭团比一下。店里吃<br>更便宜的话，就帮我<br>订最好的那家，两位。」</td></tr>
</table>

<sub>图里的回答是示例。</sub>

## 怎么连的

![从左到右：Apple Watch（可选）、iPhone、你的 Mac、Codex。iPhone 用 SSH 直连 Mac，中间没有服务器，Codex 在你已有的聊天里回答。](docs/how-it-works.zh-CN.svg)

录音直接交给 Codex 听，不先转成文字，人名、代码、中英混说都识别得更准。

## 你需要

- **一台 Mac**：Apple 芯片，macOS 26.6 或更高版本，装好 ChatGPT App 和 [Xcode](https://apps.apple.com/app/xcode/id497799835)
- **一部 iPhone**：有操作按钮，iOS 26 或更高版本，还有数据线
- **ChatGPT Plus** 或更高的套餐。只有 GPT-6.3 Astra 听得了录音
- **一个 Apple 账户**。免费的就行，Mac 会每 7 天自动续一次
- **可选：一块 Apple Watch**，watchOS 26 或更高版本

## 安装

把这句话贴给 Mac 上的 Codex：

```
照它的 AGENTS.md 帮我装好：https://github.com/soso-song/action-button-for-codex
```

它会照着 [AGENTS.md](AGENTS.md) 编译 App，装到你的 iPhone 上，再和 Mac 连好。只有必须你亲手做的事才会叫你，比如登录 Xcode、点「允许」。想自己装，就克隆仓库，运行 `./setup check`。

<table>
<tr><th width="50%">iPhone 上：<br>四步，只做一次</th><th width="50%">设置页：<br>可选的默认都关着</th></tr>
<tr><td align="center"><img src="docs/steps.zh-CN.webp" width="250" alt="App 首页的设置步骤，共四步：允许麦克风、连上 Mac、添加快捷指令、把它选给操作按钮。"></td><td align="center"><img src="docs/settings.zh-CN.webp" width="250" alt="App 的设置页：由哪个聊天回答、检查连接的按钮，以及截图、照片、位置三个开关，都关着。"></td></tr>
</table>

App 有中文和英文，跟着 iPhone 的语言走。

## 为什么做这个

OpenAI 官方的快捷指令 Ask Codex 会把你带进 ChatGPT App，回答也留在那边。这个全程在后台，用的是你已有的聊天，所以能接着追问。

## 里面有什么

```
action-button-for-codex/
├── iphone/     App 本体：录音、发送、弹出回答
├── mac/        把问题交给 Codex，再把回答取回来
├── watch/      可选：在手腕上问，在手腕上看
├── docs/       限制、设计理由和测试结果
├── setup       装好这一切的那条命令
└── AGENTS.md   你的 AI 照着它装
```

## 几点说明

- **隐私**：iPhone 直连你的 Mac，中间没有服务器，不用 API 密钥。问题之后会发给 OpenAI，和平时用 Codex 一样。要打开开发者模式，允许麦克风和本地网络。位置和照片默认是关的。
- **速度**：给它单独开一个聊天，在那里打开 [Fast mode](https://learn.chatgpt.com/docs/agent-configuration/speed)（更费额度）。你的主力聊天不用改设置，要找它就让这个聊天传话。
- **放心改**：你的聊天、Mac、签名团队和密钥都在 `~/.action-button-for-codex`，不在这个文件夹里。改完代码直接推，不会带上这些。
- **限制**：Mac 要醒着，开着 ChatGPT App，和 iPhone 在同一个网络。出门在外就用 [Tailscale](https://tailscale.com)。锁屏时，回答等你解锁再弹。iPhone 解锁着时，谁拿着都能用那个聊天的权限提问。

[更多限制、设计理由和测试结果](docs/details.zh-CN.md)

⭐ 觉得有用的话，点个 Star，能让更多人看到。

<sub>与 OpenAI、Apple 无关。视频（有裁剪）：Big Buck Bunny，© copyright 2008, Blender Foundation / [www.bigbuckbunny.org](https://www.bigbuckbunny.org)；Caminandes 3: Llamigos，Blender Foundation。都是 [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。代码：[MIT](LICENSE)。</sub>
