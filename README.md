# Action Button for Codex

[简体中文](README.zh-CN.md)

**Press the Action button on your iPhone and talk to Codex on your Mac. The answer appears on top of what you're doing.**

| <img src="docs/film.jpg" width="270" alt="A film is playing on an iPhone. A card at the top shows Codex's answer: All 12 tests passed."> | <img src="docs/page.png" width="270" alt="A web page about Lake Ontario is open on an iPhone. A card at the top shows Codex's answer: Lake Ontario reaches a maximum depth of 244 metres (802 feet)."> |
|:---:|:---:|
| Codex runs your tests. The film keeps playing. | Ask while you read. The page stays put. |

- **You stay in your app.** ChatGPT never opens on your iPhone.
- **Your video keeps playing** while Codex works and when the answer appears. Some apps pause it for the few seconds you talk, then resume on their own.
- **You continue a chat you already have,** with the same history, files and permissions as on your Mac.
- **Long tasks work too.** In a ten-minute test the iPhone locked itself halfway through, and the answer appeared once we unlocked it.
- **It's one Apple Shortcut and one Python file.** There's no iPhone app to install.

## Why it exists

OpenAI's *Ask ChatGPT*, *Ask Codex* and *Message Dot* shortcuts take you to the ChatGPT app and leave the answer there. This one asks in a Codex chat you already have and brings the answer to you, all in the background.

> **Why isn't this built into Codex?** OpenAI hasn't said. Our guess: a task can take minutes, and the answer may not pop up if your iPhone locks in the meantime. This project has the same limit, but the answer is always in the chat on your Mac.

<details>
<summary>What the official shortcuts do</summary>

| Action | What happens |
|---|---|
| Ask ChatGPT | Opens ChatGPT with a new chat |
| Ask Codex | Opens a new Codex chat in ChatGPT, with dictation if you turn it on |
| Open Codex | "This action launches the ChatGPT app to open Codex." |
| Message Dot | [Opens ChatGPT](https://learn.chatgpt.com/docs/dots/channels#create-an-apple-shortcut) to your dot |
| Speak to ChatGPT Voice, Speak to Codex Voice, Call Dot | Start a live voice call |

Read on December 28, 2026 in ChatGPT for iOS 1.2026.342 and on the linked pages. We ran only *Ask ChatGPT*. One user got *Speak to ChatGPT Voice* to [start without switching apps](https://community.openai.com/t/1442621), but that's a call with ChatGPT, not a message to your Codex chat.

</details>

## Set up

You need a Mac that stays awake with the ChatGPT desktop app open, an iPhone with an Action button, and Apple's Command Line Tools (`xcode-select --install`). Use the same Apple Account and the same Wi-Fi on both.

**1. On your Mac**

```bash
git clone https://github.com/soso-song/action-button-for-codex.git
```

```bash
cd action-button-for-codex && python3 action_button.py install
```

Choose the chat that should answer, then click **Add Shortcut** in the window that opens. iCloud brings it to your iPhone.

**2. On your iPhone**

Go to Settings > Apps > Shortcuts > Advanced and turn on **Allow Running Scripts**. Then edit the shortcut in the Shortcuts app, tap the key next to **SSH Key**, and choose **Copy Public Key**.

**3. On your Mac**

```bash
python3 action_button.py phone
```

This reads the key from the clipboard your devices share. If it finds no key, send the key to your Mac and paste it in quotes after `phone`.

**4. On your iPhone**

Go to Settings > Action Button > Shortcut and choose **Action Button for Codex**. Press and hold the button, then talk.

The first time, allow speech recognition and the script. Then tap **Connect** only if the fingerprint matches the one from step 3.

If something doesn't work, run `python3 action_button.py check`. To change the chat or uninstall, see `python3 action_button.py --help`. To use it away from home, put both devices on Tailscale, run `python3 action_button.py shortcut --host NAME` with your Mac's Tailscale name, and choose the new shortcut for the Action button.

## Good to know

- Apple turns your speech into text. Codex gets only that text, not the recording or your screen.
- Anyone holding your unlocked iPhone can use this, so choose a chat with permissions you're comfortable with. The shortcut is set not to start on a locked iPhone.
- Your Mac listens on port 22022. It accepts only the iPhone keys you add, and those can only ask and wait for an answer. Don't open that port on your router.
- When you ask, the ChatGPT app on your Mac switches to that chat. If Codex needs your approval, it waits for you there.
- Answers come through `codex app-server`, which [may change without notice](https://learn.chatgpt.com/docs/developer-commands?surface=cli). Run `check` after a ChatGPT update.

## Tested

December 28 and 29, 2026, on an iPhone 14 Pro (iOS 27.0.1) and a Mac (macOS 27.3, ChatGPT 26.1218). That iPhone has no Action button and no passcode. We started the shortcut by hand and typed the questions. Both screenshots are from these tests.

| Test | Result |
|---|---|
| Film with sound in Safari | Never paused: not while the iPhone listened, not while Codex worked, not when the answer appeared |
| Video in the rednote app | Paused while the iPhone listened, then resumed on its own |
| Ten-minute task, iPhone locked halfway | The answer appeared after unlocking |
| Action button in Apple's simulator | Started the shortcut. The simulator can't dictate or use SSH |

Not tested yet: a real Action button, a spoken question, an iPhone with a passcode, Tailscale, the shared clipboard, and getting the shortcut through iCloud.

<sub>Community project, not affiliated with OpenAI or Apple. Film: Big Buck Bunny (cropped), © copyright 2008, Blender Foundation / [www.bigbuckbunny.org](https://www.bigbuckbunny.org), [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Page: [Lake Ontario](https://en.wikipedia.org/wiki/Lake_Ontario) on Wikipedia, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Code: [MIT](LICENSE).</sub>
