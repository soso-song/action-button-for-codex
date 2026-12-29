# Press to Ask

[English](README.md)

长按 iPhone 的操作按钮，说话。问题会进你 Mac 上已有的那个 Codex 聊天，答案直接弹在你正在用的 App 上面。手机上全程不会打开 ChatGPT。

整个项目只有一条苹果快捷指令和一个 Python 文件，不用自己编译 iPhone App，也不用另外注册账号。

![Codex 的答案弹在 Safari 网页上面](docs/demo.png)

*实测截图：正在看[维基百科的这一页](https://en.wikipedia.org/wiki/Lake_Ontario)，问了一个相关的问题，答案直接弹在网页上面。*

> **早期版本。** 社区项目，与 OpenAI、Apple 无关。
>
> 2026 年 12 月 28 日用 iPhone 14 Pro（iOS 27.0.1）和 macOS 27.3 的 Mac 实测过：短问题、追问和一个约 105 秒的任务，答案都回来了。**还没测过的：** 说话提问（当时是打字）、操作按钮本身（那台 iPhone 没有），以及用 iCloud 把快捷指令同步到手机（当时是手动传过去的）。

## 为什么要做它

我想在看视频时随口问 Codex 一句，问完接着看。OpenAI 自己的 iPhone 快捷指令目前做不到。

2026 年 12 月 28 日，我在 ChatGPT iPhone 版 1.2026.342 上看过这些动作：

| 官方快捷指令动作 | 留在当前 App | 能选已有的 Codex 聊天 | 会把答案送回来 |
|---|---|---|---|
| Ask ChatGPT | 不能 | 不能，只开新聊天 | 不会 |
| Ask Codex | 不能 | 不能，只开新聊天 | 不会 |
| Message Dot | [不能](https://learn.chatgpt.com/docs/dots/channels#ios-widgets-and-shortcuts) | 不能，打开你的 dot | 不会 |
| Speak to ChatGPT Voice | 关掉 Open When Run 后，[有人做到了](https://community.openai.com/t/1442621) | 不能 | 只有语音 |

「Speak to Codex Voice」也是开始一通语音通话，同样不能选聊天。

**Mac 这一半其实已经有了。** OpenAI 的 [`codex queue`](https://learn.chatgpt.com/docs/developer-commands?surface=cli) 命令能把文字送进已有的聊天，只是 iPhone 上没有东西用它。这个项目补的就是手机这一半。

**OpenAI 知道有人要这个功能。** 有人在官方论坛问，能不能从 iOS 快捷指令把文字直接发进已有的聊天。2026 年 9 月，官方客服回复说会转给产品团队，[没有时间表](https://community.openai.com/t/64167/14)。

**短问题以前是可以的。** 从 [2023 年](https://techcrunch.com/2023/06/08/chatgpt-comes-to-ipad-adds-support-for-siri-and-shortcuts/)起，Ask ChatGPT 一直能填问题，并把答案交回给快捷指令。2026 年 12 月，[有用户反映](https://community.openai.com/t/1417107/3)它变成了强制打开 App。我看的这个版本里，已经没有填问题的地方了。

**这不是苹果不让做。** 苹果的设计规范就建议，操作按钮的功能应该[不离开当前场景](https://developer.apple.com/design/human-interface-guidelines/action-button)就能用。

### 官方为什么没做

OpenAI 没说过原因。下面是我的猜测，可能性大的在前：

- **这些动作本来就是用来打开 App 的。** 官方[更新记录](https://learn.chatgpt.com/docs/changelog)写的是「可以直接打开 Codex」，从没提过原地问答。
- **Codex 的任务很长。** iOS 通常只给后台动作[最多 30 秒](https://developer.apple.com/documentation/appintents/longrunningintent)。有人在 iPhone 上计时，旧版 Ask ChatGPT [约 30 秒就被切断](https://github.com/vadimchernets/poly-duo/blob/main/CHANGELOG.md)，而 Codex 可能要做几分钟到几小时。这能解释答案为什么回不来，但解释不了发问时为什么也要打开 App。
- **官方希望你在 App 里看结果。** 批准操作、看代码改动、读长答案都在那里。

应该不是安全限制。动作可以要求手机先解锁，同时留在后台。

## 安装

需要准备：

- 一台保持唤醒的 Mac，开着 ChatGPT 桌面版，里面至少有一个 Codex 聊天
- 苹果的命令行工具（`xcode-select --install`）
- 有操作按钮的 iPhone。其他 iPhone 可以用「设置 > 辅助功能 > 触控 > 轻点背面」
- 两台设备登录同一个 Apple 账户，并在 iCloud 里打开「快捷指令」
- 两台设备在同一个 Wi-Fi，或者用 Tailscale 这类私有网络

**1. 在 Mac 上**

```bash
git clone https://github.com/soso-song/press-to-ask.git
```

```bash
cd press-to-ask && python3 press_to_ask.py install
```

选好由哪个聊天来回答手机。随后会弹出快捷指令的窗口，点「添加快捷指令」，iCloud 会把它同步到 iPhone。

**2. 在 iPhone 上**

1. 打开「设置 > App > 快捷指令 > 高级」，开启「允许运行脚本」。
2. 在「快捷指令」里编辑 Press to Ask，在任意一个 SSH 步骤里点「SSH 密钥」旁边的密钥，选「拷贝公钥」。

**3. 回到 Mac**

```bash
python3 press_to_ask.py phone
```

它会从剪贴板读取公钥（iPhone 和 Mac 的剪贴板是共用的），并打印一串指纹，第 4 步要用。如果读不到，就把公钥加上引号，贴在命令后面。

**4. 在 iPhone 上**

打开「设置 > 操作按钮 > 快捷指令」，选 Press to Ask。长按按钮，先问个短问题。

第一次用时，iOS 会问是否允许在你的 Mac 上运行脚本，随后显示 Mac 的指纹。和第 3 步打印的一致，再点「连接」。

不用手机也能先试：

```bash
python3 press_to_ask.py ask "6 乘 7 等于几？"
```

哪里不对，可以让它自己检查：

```bash
python3 press_to_ask.py check
```

其他命令：`chat` 换一个聊天，`shortcut --host 名字` 为别的地址（比如 Tailscale 名字）重新生成快捷指令，`remove-phones` 断开所有手机，`uninstall` 从 Mac 上全部移除。

## 原理

```text
iPhone   操作按钮 > 听写文本 > 通过 SSH 发 ask > 通过 SSH 反复发 wait > 显示答案
Mac      ask  > codex queue        把你的话原样放进聊天
         wait > codex app-server   只读取做好的答案，不改任何东西
```

问题由 ChatGPT 桌面版在你的聊天里执行，用的是那个聊天自己的模型和权限。手机每 20 秒接力等一次，所以再长的任务也不用一直保持同一个连接。

## 限制

- 答案到的时候如果手机锁着，可能不会弹出来。我短暂试过一次，解锁后弹了，但别指望每次都这样。不管弹没弹，答案都在 Mac 上的那个聊天里。
- 等待时如果手机连不上 Mac，快捷指令会停下来，答案仍然在聊天里。
- 苹果会先把你的话转成文字，录音本身不会发到 Mac。
- 答案按纯文字显示，表格不太好看。
- `codex queue` 是 OpenAI 写进文档的命令。读取答案用的 `codex app-server` [可能随时改动](https://learn.chatgpt.com/docs/developer-commands?surface=cli)，ChatGPT 更新后跑一次 `check`。

我自己还在用一个 iPhone App 版，能发送原声，也会把表格排好。它还不适合给别人安装，所以暂时没放进来。

## 安全

- 谁拿着你已解锁的 iPhone，谁就能让 Codex 做那个聊天被允许做的任何事。请选一个权限你放心的聊天。
- 这条快捷指令默认不能在锁屏时运行，请保持这个设置。
- Mac 只认你登记过的手机密钥，而且这些密钥只能执行 `ask` 和 `wait`，打不开终端，也不能转发端口。
- 不要在路由器上开放这个端口。出门在外请用私有网络。
- 你的问题会发给 OpenAI，和你在 Codex 里打字一样。这个项目不会把内容发到别处，只保留每个问题的指纹两天，不保留原话。

## 什么时候不需要它

- **切换 App 也无所谓：** 用官方的[手机版 Codex](https://learn.chatgpt.com/docs/mobile)。
- **哪个聊天回答都行：** 用 iMessage [给 dot 发消息](https://learn.chatgpt.com/docs/dots/channels#texting)。目前是测试版，只开放给美国、加拿大、墨西哥的部分 ChatGPT Pro 用户。
- **只想问个小问题，用不到 Mac：** 用苹果自带的 [Use Model](https://support.apple.com/en-us/125148) 动作选 ChatGPT。

## 相关项目

- [Dot Phone](https://github.com/ErwannMillon/dot-helper)：用操作按钮录音，在灵动岛显示 dot 的简短回答，需要自己用 Xcode 编译。
- [Landline](https://github.com/darkshadoww/landline)：用操作按钮录音，把请求转给 Mac 上的 Codex 等助手。
- [OpenBot](https://github.com/openbot-hub/openbot)：App Store 可以直接装，支持操作按钮，用的是它自己的助手。

## 测试

```bash
python3 -m unittest discover tests
```

测试只用临时文件夹、一个假的 Codex，以及真的 macOS SSH 工具（只开本机的空闲端口）。其中一项会在断网的空沙盒里运行你装的 Codex，确认 `codex queue` 的行为没变。

## 许可

[MIT](LICENSE)
