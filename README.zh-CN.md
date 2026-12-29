# Action Button for Codex

[English](README.md)

**想到什么，直接跟 Codex 说，不用切 App。**

按下 iPhone 的操作按钮，对 Mac 上的 Codex 说话，回答直接弹在你正在看的画面上。不打开任何 App，视频照常播放。

<table>
<tr><th width="33%">长按按钮，松手，说话，<br>再点「停止并发送」</th><th width="33%">Codex 做完，<br>回答自己弹出来</th><th width="33%">再长按一次，<br>接着追问</th></tr>
<tr><td align="center"><img src="docs/ask.zh-CN.webp" width="250" alt="iPhone 正在全屏放视频，顶部的卡片显示「正在录音」，有「取消」和「停止并发送」两个按钮。"></td><td align="center"><img src="docs/answer.zh-CN.webp" width="250" alt="已经刷到下一条视频，顶部的卡片显示回答：3D 打印完成 51%；表格列出四家火锅店、怎么网上预约和当前等位，用绿点、黄点、红点标出。"></td><td align="center"><img src="docs/follow-up.zh-CN.webp" width="250" alt="又一条视频，第二个回答：比完了价格，订好下午 2:30 两位，写明到店怎么报，地址和时间放进了剪贴板和日历。"></td></tr>
<tr><td align="center">「我的 3D 打印到哪了？<br>附近有什么火锅店开着，<br>能网上预约？」</td><td align="center">点一下 Done，<br>接着刷</td><td align="center">「跟 Uber Eats、DoorDash<br>和饭团比一下。店里吃<br>更便宜的话，就帮我<br>订最好的那家，两位。」</td></tr>
</table>

<sub>图里的回答是示例。</sub>

## 为什么做这个

OpenAI 官方的快捷指令 Ask Codex 会把你带进 ChatGPT App，回答也留在那边。你只想问一句话，人却已经在另一个 App 里了。这个项目全程在后台，把回答送到你面前。（[其他官方快捷指令会做什么](docs/details.zh-CN.md#官方快捷指令实际会做什么)）

> **为什么 Codex 自己没有这个功能？** 据我们所知，OpenAI 没说过。我们猜是因为锁屏：一个任务可能要跑几分钟，而锁着的 iPhone 弹不出这种卡片。这个 App 也有同样的限制，所以回答会等你解锁再弹。

## 交给你的 AI 来装

这是给爱折腾的人做的。你需要：

- **一台 Mac**，Apple 芯片，macOS 26.6 或更高版本，装好 ChatGPT App 和 [Xcode](https://apps.apple.com/app/xcode/id497799835)
- **一部 iPhone**，有操作按钮（15 Pro，或 16 及以后的机型），iOS 26 或更高版本，还有数据线
- **一个 Apple 账户**，免费的就行
- **ChatGPT Plus** 或更高的套餐，因为要用 GPT-6.3 Astra，别的模型听不了录音

把这句话贴给 Mac 上的 Codex：

```
照它的 AGENTS.md 帮我装好：https://github.com/soso-song/action-button-for-codex
```

它会照着 [AGENTS.md](AGENTS.md) 编译 App，装到你的 iPhone 上，再和 Mac 连好。只有必须你亲手做的事才会叫你，比如登录 Xcode、点「允许」。

想自己装，就克隆仓库，运行 `./setup check`。它会告诉你下一步做什么。

## 为什么这样设计

| 做法 | 好处 |
|---|---|
| **做成 App，不只是快捷指令** | 录音时视频可以接着放 |
| **直接发录音** | 不转文字。人名、代码、中英混说，Codex 听到的就是你说的 |
| **用你已有的聊天** | 文件夹、历史记录和权限都照旧。再长按一次就能追问 |
| **位置和照片，想带就带** | Codex 能用上你所在的位置，或你刚拍的照片。默认都是关的 |
| **用 SSH 直连你的 Mac** | 中间没有服务器，不用 API 密钥。iPhone 在你的 Mac 上只能做一件事：往那个聊天里提问 |
| **分多次等** | iOS 后台一次只能跑约 30 秒。分成很多次等，Codex 做几分钟也没关系 |
| **给源码，不走 App Store** | 这份 App 是你自己的，想改就让你的 AI 改 |

## 限制

- Mac 要醒着、开着 ChatGPT App，并且和 iPhone 在同一个网络。
- 一次只能问一个问题。Codex 需要你批准时，会在 Mac 上等你。
- 说话时锁了屏，什么都不会发。Codex 工作时锁了屏，回答等你解锁再弹。
- 锁屏前先点「完成」（图里是 Done）。不然按钮可能没反应，要等别的快捷指令弹过一次卡片才恢复。
- 用免费 Apple 账户，App 每次能用 7 天，Mac 会自动续期。
- iPhone 解锁时，谁拿着它都能用那个聊天的权限问 Codex。问题会发给 OpenAI，和平时用 Codex 一样。

更多见[细节和测试结果](docs/details.zh-CN.md)。

## 仓库里有什么

```
setup       只需要运行这一个命令
iphone/     App，用 SwiftUI 写的
mac/        Mac 端，用 Python 写的
docs/       图片和测试结果
AGENTS.md   给你的 AI 看的安装说明
```

<sub>与 OpenAI、Apple 无关。视频（有裁剪）：Big Buck Bunny，© copyright 2008, Blender Foundation / [www.bigbuckbunny.org](https://www.bigbuckbunny.org)；Caminandes 3: Llamigos，Blender Foundation。都是 [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。代码：[MIT](LICENSE)。</sub>
