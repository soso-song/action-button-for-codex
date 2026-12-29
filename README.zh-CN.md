# Action Button for Codex

[English](README.md)

**按下 iPhone 的操作按钮，直接问 Mac 上的 Codex。答案弹在当前画面上。**

| <img src="docs/film.jpg" width="270" alt="iPhone 正在播放短片，顶部卡片显示 Codex 的答案：All 12 tests passed."> | <img src="docs/page.png" width="270" alt="iPhone 上开着安大略湖的网页，顶部卡片显示 Codex 的答案：最深 244 米（802 英尺）。"> |
|:---:|:---:|
| Codex 在跑测试，片子照常播 | 边看边问，网页还在原处 |

- **不离开当前 App。** 手机上不会打开 ChatGPT。
- **视频照常播放，** Codex 干活时、答案弹出来时都不会停。有些 App 会在你说话的那几秒暂停视频，说完自己接着播。
- **接着已有的聊天问，** 历史、文件和权限都和 Mac 上一样。
- **长任务也行。** 我们试过一个十分钟的任务，中途 iPhone 自己锁了屏，解锁后答案就弹了出来。
- **一条苹果快捷指令，加一个 Python 文件。** 不用装 iPhone App。

## 为什么做这个

OpenAI 的 *Ask ChatGPT*、*Ask Codex* 和 *Message Dot* 会让你跳到 ChatGPT，答案也留在那边。这个项目直接在你已有的 Codex 聊天里提问，再把答案送到你眼前，全程都在后台。

> **Codex 为什么没有自带这个功能？** OpenAI 没说过。我们猜：一个任务可能要做好几分钟，中途 iPhone 要是锁了屏，答案就不一定弹得出来。这个项目也有同样的限制，不过 Mac 上的那个聊天里一定有答案。

<details>
<summary>官方的快捷指令会做什么</summary>

| 操作 | 效果 |
|---|---|
| Ask ChatGPT | 打开 ChatGPT，开一个新聊天 |
| Ask Codex | 在 ChatGPT 里开一个新的 Codex 聊天，可以选择同时开始听写 |
| Open Codex | 打开 ChatGPT，进入 Codex |
| Message Dot | [打开 ChatGPT](https://learn.chatgpt.com/docs/dots/channels#create-an-apple-shortcut)，进入你的 dot |
| Speak to ChatGPT Voice、Speak to Codex Voice、Call Dot | 开始一通实时语音通话 |

以上来自 2026 年 12 月 28 日 ChatGPT iPhone 版 1.2026.342 里的说明和所链接的页面，我们实际运行过的只有 *Ask ChatGPT*。有位用户[没切换 App 就启动了](https://community.openai.com/t/1442621) *Speak to ChatGPT Voice*，但那是和 ChatGPT 通话，不是给你的 Codex 聊天发消息。

</details>

## 安装

需要一台保持唤醒、开着 ChatGPT 桌面版的 Mac，一部有操作按钮的 iPhone，以及苹果的命令行开发者工具（`xcode-select --install`）。两台设备要登录同一个 Apple 账户，连同一个 Wi-Fi。

**1. 在 Mac 上**

```bash
git clone https://github.com/soso-song/action-button-for-codex.git
```

```bash
cd action-button-for-codex && python3 action_button.py install
```

选好由哪个聊天来回答，再在弹出的窗口里点「添加快捷指令」。iCloud 会把它同步到 iPhone。

**2. 在 iPhone 上**

打开「设置 > App > 快捷指令 > 高级」，开启「允许运行脚本」。然后在「快捷指令」里编辑这条快捷指令，点「SSH 密钥」旁边的密钥，选「拷贝公共密钥」。

**3. 在 Mac 上**

```bash
python3 action_button.py phone
```

它会从两台设备共用的剪贴板读取公钥。如果读不到，就把公钥发到 Mac，加上引号贴在 `phone` 后面。

**4. 在 iPhone 上**

打开「设置 > 操作按钮 > 快捷指令」，选 **Action Button for Codex**。长按按钮，再说出问题。

第一次用时，要允许语音识别和运行脚本。接着会显示一串指纹，和第 3 步的一致再点「连接」。

哪里不对，就运行 `python3 action_button.py check`。换聊天或卸载，见 `python3 action_button.py --help`。想出门也能用，就在两台设备上都装 Tailscale，运行 `python3 action_button.py shortcut --host 名称`（填 Mac 的 Tailscale 名称），再给操作按钮选上新生成的快捷指令。

## 使用须知

- 苹果会把你的话转成文字。Codex 只收到这段文字，收不到录音，也看不到你的屏幕。
- 谁拿着你已解锁的 iPhone，谁就能用它，所以请选一个权限你放心的聊天。快捷指令已设为锁屏时不能启动。
- Mac 会监听 22022 端口，只认你登记过的 iPhone 密钥，这些密钥只能提问和等答案。不要在路由器上开放这个端口。
- 你一提问，Mac 上的 ChatGPT 会切到那个聊天。如果 Codex 需要你批准，它会在那里等你。
- 答案通过 `codex app-server` 读取，它[可能随时改动](https://learn.chatgpt.com/docs/developer-commands?surface=cli)。ChatGPT 更新后跑一次 `check`。

## 测试情况

2026 年 12 月 28 日和 29 日，在 iPhone 14 Pro（iOS 27.0.1）和 Mac（macOS 27.3，ChatGPT 26.1218）上测试。这部 iPhone 没有操作按钮，也没设密码。快捷指令是手动启动的，问题是打字输入的。两张截图都来自这次测试。

| 测试 | 结果 |
|---|---|
| Safari 里的有声短片 | 从头到尾没停过：iPhone 在听时、Codex 干活时、答案弹出来时都没停 |
| 小红书 App 里的视频 | iPhone 在听时停住，听完自己接着播 |
| 十分钟的任务，中途 iPhone 锁屏 | 解锁后答案弹出来 |
| 苹果模拟器里的操作按钮 | 能启动快捷指令。模拟器不能听写，也用不了 SSH |

还没测过：真的操作按钮、说出来的问题、设了密码的 iPhone、Tailscale、共用剪贴板，以及用 iCloud 同步快捷指令。

<sub>社区项目，与 OpenAI、Apple 无关。短片：Big Buck Bunny（有裁剪），© copyright 2008, Blender Foundation / [www.bigbuckbunny.org](https://www.bigbuckbunny.org)，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。网页：维基百科 [Lake Ontario](https://en.wikipedia.org/wiki/Lake_Ontario)，[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。代码：[MIT](LICENSE)。</sub>
