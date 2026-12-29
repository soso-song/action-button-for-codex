# 细节

[English](details.md) · [回到 README](../README.zh-CN.md)

## 使用时

- 提问时，Mac 上的 ChatGPT 会切到那个聊天。
- Codex 在那个聊天里正忙时，你的问题会排队。
- 回答出来之前，再按按钮没有反应。不想等了，就点灵动岛里的快捷指令，再点停止。
- 提问时还可以附带你的位置，以及最近 2 分钟的截图和照片。默认都是关的，在 App 的设置里打开。
- 出门在外应该可以用 [Tailscale](https://tailscale.com)，我们还没试过。
- `./setup unpair` 断开 iPhone，`./setup uninstall` 删掉它装在 Mac 上的所有东西。
- 用免费 Apple 账户，App 每次能用 7 天。最后 3 天里 Mac 会自动续期，需要你接上 iPhone 时会提醒。
- 提问走的是 `codex app-server`，它[可能随时变动](https://learn.chatgpt.com/docs/developer-commands?surface=cli)。哪天更新后坏了，先看 `mac/codex.py`。

## 测过什么

**还没测：** 在真机上提问、耳机、视频声音很大时说话、App Store 里的视频 App，以及 Tailscale。这个 App 来自作者每天在 iPhone 17 Pro 上用的私人版。

2026 年 12 月 29 日，用 GPT-6.3 Astra，在 Mac（macOS 27.3、Xcode 27.0、ChatGPT 26.1218）上测试。除了表里注明的，用的都是苹果的模拟器。按的是模拟的操作按钮，再把语音问题播给模拟的麦克风。README 里的图也是这样录的，不过图里的回答是示例。真的去问时，Codex 读出了 3D 打印的进度，也找到了附近的火锅店。订位还没让它真做过。

| 测试 | iOS | 结果 |
|---|---|---|
| 在 Safari 里开着声音放视频时提问 | 27.0 | 说话时、Codex 工作时、回答弹出时，视频都没有停 |
| Codex 工作时接着刷全屏视频，用的是为测试写的小播放器 | 27.0 | 回答弹在画面上面，视频照常有声播放，76.6 秒里放了 76.2 秒。之前有一次停住过，多半是测试播放器自己没加载够 |
| 连问两个短问题 | 27.0 | 点「停止并发送」后 5 到 15 秒弹出回答，第二问接得上第一问 |
| 任务跑 4 分钟，iPhone 一直锁着 | 27.0 | 一解锁回答就弹出来 |
| Codex 正忙着别的事时提问 | 26.1 | 问题排了队，之后正常回答 |
| 回答还开着就锁屏 | 26.1、27.0 | 回答关掉了，之后按钮一直没反应，运行一次别的会弹卡片的快捷指令才恢复。真机会不会这样还不知道 |
| 提问时附带照片和位置 | 27.0 | Codex 读出了小票照片上的总额，也说对了所在城市 |
| 带表格、代码、列表、目录树的回答，中英文 | 27.0 | 都能看清。特别长的只显示前面，并提示其余的在聊天里 |
| 点取消 | 27.0 | 什么都没发 |
| Mac 连不上 | 27.0 | 什么都没发，App 说明了原因 |
| 让一个没见过这个项目的 AI 来装 | 27.0 | 只靠这个仓库，就在模拟器里装好、连上了 |
| 用免费 Apple 账户装到真机 iPhone 14 Pro | 27.0.1 | 不到 2 分钟就编译、签名、安装、配对完成。这部 iPhone 没有操作按钮，还没提过问题 |
| 给这部 iPhone 上的 App 续期（把日期改成只剩 2.5 天） | 27.0.1 | Mac 按自己的定时任务重新编译、安装，又能用 7 天 |

## 官方快捷指令实际会做什么

| 操作 | 结果 |
|---|---|
| Ask ChatGPT | 打开 ChatGPT，新建聊天 |
| Ask Codex | 在 ChatGPT 里新建 Codex 聊天，可选听写 |
| Message Dot | [打开 ChatGPT](https://learn.chatgpt.com/docs/dots/channels#create-an-apple-shortcut)，进入你的 dot |
| Speak to ChatGPT Voice、Speak to Codex Voice、Call Dot | 开始实时语音通话 |

2026 年 12 月 28 日在 ChatGPT iOS 1.2026.342 和上面的链接页面里看到的，其中只实际运行了 Ask ChatGPT。有人让 Speak to ChatGPT Voice [不切换 App 就启动了](https://community.openai.com/t/1442621)，不过那是和 ChatGPT 通话，不是给你的 Codex 聊天发消息。
