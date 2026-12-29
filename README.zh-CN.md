# Action Button for Codex

[English](README.md)

**按下 iPhone 的操作按钮，对 Mac 上的 Codex 说话，回答直接弹在你正在看的画面上。**

官方的 Ask ChatGPT、Ask Codex 和 Message Dot 都会跳进 ChatGPT App，回答也留在那边。这个 App 全程在后台，放着视频也能问。

| <img src="docs/ask.jpg" width="270" alt="iPhone 正在放电影，顶部的卡片显示正在录音，有「取消」和「停止并发送」两个按钮。"> | <img src="docs/answer.jpg" width="270" alt="电影还在放，顶部的卡片显示 Codex 的回答：12 项测试全都跑不了，因为 tip.py 不再导出 split。"> |
|:---:|:---:|
| 问：「我刚改了 tip.py，有测试挂掉吗？」 | Codex 跑完测试，找到了问题。电影一直没停 |

- **不离开当前画面。** iPhone 上不会打开任何 App，视频照常播放，说话时也不停。
- **Codex 听到的是原声。** 发过去的是你的录音，不是转写的文字。
- **就是你平时用的那个聊天，** 历史、文件和权限都和 Mac 上一样。关掉回答，再按一次就能追问。
- **任务久一点也没关系。** 几秒也好，几分钟也好，Codex 做完，回答就弹出来。
- **全是你自己的。** iPhone 直接连你的 Mac，没有服务器，不用 API 密钥，也不经过 App Store。

> **为什么 Codex 自己不做？** 我们没找到 OpenAI 的说法。我们猜，一个任务可能要几分钟，等做完时 iPhone 可能已经锁屏，而锁屏上弹不出回答。我们也有这个限制，所以回答会等你解锁再弹。

<details>
<summary>官方快捷指令实际会做什么</summary>

| 操作 | 结果 |
|---|---|
| Ask ChatGPT | 打开 ChatGPT，新建聊天 |
| Ask Codex | 在 ChatGPT 里新建 Codex 聊天，可选听写 |
| Message Dot | [打开 ChatGPT](https://learn.chatgpt.com/docs/dots/channels#create-an-apple-shortcut)，进入你的 dot |
| Speak to ChatGPT Voice、Speak to Codex Voice、Call Dot | 开始实时语音通话 |

2026 年 12 月 28 日在 ChatGPT iOS 1.2026.342 和上面的链接页面里看到的，其中只实际运行了 Ask ChatGPT。有人让 Speak to ChatGPT Voice [不切换 App 就启动了](https://community.openai.com/t/1442621)，不过那是和 ChatGPT 通话，不是给你的 Codex 聊天发消息。

</details>

## 交给你的 AI 来装

这是给爱折腾的人做的：把仓库交给你的 AI，它就能装出一个能用的 App。你需要：

- 一台 Mac，装好 ChatGPT App 和 [Xcode](https://apps.apple.com/app/xcode/id497799835)。现在的 Xcode 要求 Apple 芯片和 macOS 26.6
- 一部有操作按钮的 iPhone，iOS 26 或更新，还有数据线
- 一个 Apple 账户，免费的就行
- ChatGPT Plus 或更高的套餐。目前只有默认模型 GPT-6.3 Astra 能听录音

把这句话贴给 Mac 上的 Codex：

```
帮我装好 https://github.com/soso-song/action-button-for-codex ，照它的 AGENTS.md 一步步来。
```

它会检查缺什么、编译 App、装到 iPhone 上，再和 Mac 配对。你只做它做不了的几件事：登录 Xcode，用线连上 iPhone，点「信任」和「允许」，给操作按钮选好快捷指令。

想自己装，就克隆仓库，从 `./setup check` 开始。它每次都会告诉你下一步做什么，直到全部就绪。

## 为什么这样设计

| 做法 | 好处 |
|---|---|
| 做成 App，不只是快捷指令 | 开麦克风时不打断视频。我们试过苹果自带的听写，会让一个视频 App 暂停 |
| 发原声，不用听写 | 人名、代码、中英混说，都照你说的原样送到 |
| 直接排进聊天自己的队列 | 问题进的就是你已有的聊天。Codex 正忙，就排队等 |
| 分段等，不一次等到底 | iOS 只给后台步骤 30 秒，iOS 27 的 App 可以申请延长，iOS 26 不行。分成小段，两个系统都能用，Codex 要多久都行 |
| 用 SSH 直连你的 Mac | iPhone 和 Mac 之间没有别人。iPhone 上的密钥只能做一件事：向那个聊天提问 |
| 自己编译 | 这份 App 是你的，由你签名。想改哪里，让你的 AI 改 |

提问时还可以附带最近 2 分钟的截图、照片，或你所在的位置。默认都是关的。

## 使用须知

- Mac 不能睡眠，ChatGPT App 要开着，并且和 iPhone 在同一个网络。出门在外应该可以用 [Tailscale](https://tailscale.com)，我们还没试过。
- 一次只能问一个问题。回答出来之前，再按没有反应。不想等了，就点灵动岛里的快捷指令，再点停止。
- 说话时锁了屏，什么都不会发。回答开着时锁了屏，回答会关掉，聊天里还能看到，所以看完请点「完成」。
- 提问时，Mac 上的 ChatGPT 会切到那个聊天。如果 Codex 需要你批准，会在那里等你。
- 问题会发给 OpenAI，和平时用 Codex 一样。
- 谁拿着你解锁的 iPhone 都能提问，所以选一个权限你放心的聊天。`./setup unpair` 可以断开 iPhone。
- 用免费 Apple 账户，App 每次能用 7 天。最后 3 天里 Mac 会自动续期，需要你接上 iPhone 时会提醒。
- 提问走的是 `codex app-server`，它[可能随时变动](https://learn.chatgpt.com/docs/developer-commands?surface=cli)。哪天更新后坏了，先看 `mac/codex.py`。

## 测试情况

**还没测：** 真机、耳机、Safari 以外的视频 App，以及 Tailscale。这个 App 来自作者每天在 iPhone 17 Pro 上用的私人版。

2026 年 12 月 29 日，用 GPT-6.3 Astra，在 Mac（macOS 27.3、Xcode 27.0、ChatGPT 26.1218）上用苹果的模拟器测试，机型 iPhone 17 Pro。按的是模拟的操作按钮，问题用语音播进模拟的麦克风。上面两张图都来自这些测试。

| 测试 | iOS | 结果 |
|---|---|---|
| 在 Safari 里开着声音放电影时提问 | 27.0 | 说话时、Codex 工作时、回答弹出时，电影都没有停 |
| 连问两个短问题 | 27.0 | 点「停止并发送」后 5 到 7 秒弹出回答，第二问接得上第一问 |
| 任务跑 4 分钟，iPhone 一直锁着 | 27.0 | 一解锁回答就弹出来 |
| Codex 正忙着别的事时提问 | 26.1 | 排队等到，正常回答 |
| 回答还开着就锁屏 | 26.1、27.0 | 回答关掉了，之后按钮一直没反应，运行一次别的会弹卡片的快捷指令才恢复。真机会不会这样还不知道 |
| 点取消 | 27.0 | 什么都没发 |
| Mac 连不上 | 27.0 | 什么都没发，App 说明了原因 |
| 让一个没见过这个项目的 AI 来装 | 27.0 | 只靠这个仓库，就在模拟器里装好、连上了 |
| 用免费 Apple 账户签名 | | 签名成功，有效 7 天，还没装过真机 |

<sub>社区项目，与 OpenAI、Apple 无关。影片：Big Buck Bunny（有裁剪），© copyright 2008, Blender Foundation / [www.bigbuckbunny.org](https://www.bigbuckbunny.org)，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。代码：[MIT](LICENSE)。</sub>
