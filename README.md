# Action Button for Codex

[简体中文](README.zh-CN.md)

**Tell Codex what comes to mind, without switching apps.**

Press the Action button on your iPhone and talk to Codex on your Mac. The answer appears on top of whatever is on screen. No app opens, and your video keeps playing.

<table>
<tr><th width="33%">Hold the button, let go, talk.<br>Tap <i>Stop and Send</i>.</th><th width="33%">The answer appears<br>when Codex is done.</th><th width="33%">Hold it again<br>to follow up.</th></tr>
<tr><td align="center"><img src="docs/ask.webp" width="250" alt="An iPhone playing a full-screen video. A card at the top says Recording and has two buttons, Cancel and Stop and Send."></td><td align="center"><img src="docs/answer.webp" width="250" alt="The next video is playing. A card at the top shows the answer: the 3D print is 51% done, and a table lists four hot pot places, how to book each one online, and the wait, marked with green, yellow and red dots."></td><td align="center"><img src="docs/follow-up.webp" width="250" alt="Another video, and the second answer: prices compared, a table for two booked for 2:30 PM, what to say at the door, address and time on the clipboard and in the calendar."></td></tr>
<tr><td align="center"><i>“How's my 3D print going?<br>Any hot pot open near me<br>that I can book online?”</i></td><td align="center">Tap <i>Done</i><br>and keep scrolling.</td><td align="center"><i>“Compare that with Uber Eats,<br>DoorDash and Fantuan.<br>If eating there is cheaper,<br>book the best one for two.”</i></td></tr>
</table>

<sub>The answers in these pictures are examples.</sub>

## Why it exists

OpenAI's own *Ask Codex* shortcut opens the ChatGPT app and leaves the answer there. You had one question, and now you're in another app. This one works in the background and brings the answer to you. ([What the other official shortcuts do](docs/details.md#what-the-official-shortcuts-do))

> **Why isn't this built into Codex?** OpenAI hasn't said, as far as we know. Our guess is the lock screen: a task can take minutes, and this kind of card can't open on a locked iPhone. Our app has the same limit, so the answer waits until you unlock.

## Let your AI set it up

This is for people who like to tinker. You need:

- **A Mac** with Apple silicon, macOS 26.6 or later, the ChatGPT app and [Xcode](https://apps.apple.com/app/xcode/id497799835)
- **An iPhone** with an Action button (15 Pro, or 16 and later), iOS 26 or later, and its cable
- **An Apple Account.** A free one works
- **ChatGPT Plus** or higher, for GPT-6.3 Astra. Other models can't hear recordings

Paste this into Codex on your Mac:

```
Set this up for me, following its AGENTS.md: https://github.com/soso-song/action-button-for-codex
```

It follows [AGENTS.md](AGENTS.md): it builds the app, puts it on your iPhone and connects it to your Mac. You do only what it can't, such as signing in to Xcode or tapping *Allow*.

To do it yourself, clone the repo and run `./setup check`. It tells you the next step.

## Why it's built this way

| We chose | You get |
|---|---|
| **An app, not just a shortcut** | It can record while your video keeps playing. |
| **Your voice, not dictation** | Codex hears names, code and mixed languages the way you said them. |
| **A chat you already use** | Same folder, history and permissions. Hold the button again to follow up. |
| **Your place and photos, if you like** | Codex can use where you are, or a photo you just took. Both are off until you turn them on. |
| **Straight to your Mac, over SSH** | No server in between, no API key. The iPhone can do one thing on your Mac: send questions to that chat. |
| **Many short waits, not one long one** | iOS stops a background step after about 30 seconds. With many short ones, Codex can take minutes. |
| **Source code, not the App Store** | It's your own copy, and your AI can change it. |

## Limits

- Your Mac has to be awake, with the ChatGPT app open, on the same network as your iPhone.
- One question at a time. If Codex needs your approval, it waits for you on the Mac.
- If the iPhone locks while you talk, nothing is sent. If it locks while Codex works, the answer waits until you unlock.
- Tap *Done* before you lock the iPhone. Otherwise the button may stay silent until another shortcut has shown a card.
- With a free Apple Account, the app works for 7 days at a time. Your Mac renews it by itself.
- Anyone holding your unlocked iPhone can ask Codex too, with that chat's permissions. What you ask goes to OpenAI, like everything in Codex.

More in [details and test results](docs/details.md).

## What's in this repo

```
setup       the one command you run
iphone/     the app, in SwiftUI
mac/        the Mac side, in Python
docs/       pictures and test results
AGENTS.md   the guide your AI follows
```

<sub>Not affiliated with OpenAI or Apple. Videos, cropped: Big Buck Bunny, © copyright 2008, Blender Foundation / [www.bigbuckbunny.org](https://www.bigbuckbunny.org), and Caminandes 3: Llamigos, Blender Foundation, both [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Code: [MIT](LICENSE).</sub>
