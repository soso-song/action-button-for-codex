# Action Button for Codex

[简体中文](README.zh-CN.md)

**Tell Codex what comes to mind, without switching apps.**

Hold the Action button on your iPhone and talk. Codex works on your Mac, and the answer pops up on top of whatever is on screen.

<table>
<tr><th width="33%">Hold the button, let go, talk.<br>Tap <i>Stop and Send</i>.</th><th width="33%">The answer appears<br>when Codex is done.</th><th width="33%">Hold it again<br>to follow up.</th></tr>
<tr><td align="center"><img src="docs/ask.webp" width="250" alt="An iPhone playing a full-screen video. A card at the top says Recording and has two buttons, Cancel and Stop and Send."></td><td align="center"><img src="docs/answer.webp" width="250" alt="The next video is playing. A card at the top shows the answer: the 3D print is 51% done, and a table lists four hot pot places, how to book each one online, and the wait, marked with green, yellow and red dots."></td><td align="center"><img src="docs/follow-up.webp" width="250" alt="Another video, and the second answer: prices compared, a table for two booked for 2:30 PM, what to say at the door, address and time on the clipboard and in the calendar."></td></tr>
<tr><td align="center"><i>“How's my 3D print going?<br>Any hot pot open near me<br>that I can book online?”</i></td><td align="center">Tap <i>Done</i><br>to close it.</td><td align="center"><i>“Compare that with Uber Eats,<br>DoorDash and Fantuan.<br>If eating there is cheaper,<br>book the best one for two.”</i></td></tr>
</table>

<sub>The answers in these pictures are examples.</sub>

## How it works

![Apple Watch (optional), iPhone, your Mac and Codex in a row. The iPhone reaches the Mac over SSH, with no server in between. Codex answers in a chat you already have.](docs/how-it-works.svg)

Codex hears your actual voice, not a transcript, so names, code and mixed languages come across more accurately.

## You need

- **A Mac** with Apple silicon, macOS 26.6 or later, the ChatGPT app and [Xcode](https://apps.apple.com/app/xcode/id497799835)
- **An iPhone** with an Action button, iOS 26 or later, and its cable
- **ChatGPT Plus** or higher. Only GPT-6.3 Astra can hear recordings
- **An Apple Account.** A free one works; your Mac then renews the app every 7 days
- **Optional: an Apple Watch** with watchOS 26 or later

## Set it up

Paste this into Codex on your Mac:

```
Set this up for me, following its AGENTS.md: https://github.com/soso-song/action-button-for-codex
```

It follows [AGENTS.md](AGENTS.md): it builds the app, puts it on your iPhone and connects the two. You only do what it can't, such as signing in to Xcode or tapping *Allow*. To do it yourself, clone the repo and run `./setup check`.

<table>
<tr><th width="50%">On your iPhone:<br>four steps, once</th><th width="50%">Settings:<br>the extras start switched off</th></tr>
<tr><td align="center"><img src="docs/steps.webp" width="250" alt="The app's first page, Set up, with four steps: allow the microphone, connect to your Mac, add the shortcut, choose it for the Action button."></td><td align="center"><img src="docs/settings.webp" width="250" alt="The app's settings: the chat that answers, a button to check the connection, and switches for screenshots, photos and location, all off."></td></tr>
</table>

The app is in English or Chinese, following your iPhone.

## Why it exists

OpenAI's own *Ask Codex* shortcut opens the ChatGPT app and leaves the answer there. This one stays in the background and uses a chat you already have, so you can follow up.

## What's inside

```
action-button-for-codex/
├── iphone/     the app: records, sends, shows the answer
├── mac/        hands your question to Codex and brings the answer back
├── watch/      optional: ask and read from your wrist
├── docs/       limits, reasons and test results
├── setup       the one command that installs it all
└── AGENTS.md   the guide your AI follows
```

## Good to know

- **Privacy.** Your iPhone talks straight to your Mac: no server in between, no API key. What you ask then goes to OpenAI, like everything in Codex. Turn on Developer Mode, the microphone and the local network. Location and photos stay off unless you want them.
- **Speed.** Give it a chat of its own and turn on [Fast mode](https://learn.chatgpt.com/docs/agent-configuration/speed) there, which uses more of your plan. Your main chat keeps its settings, and this one can pass messages on to it.
- **Yours to change.** Your chat, Mac, signing team and keys stay in `~/.action-button-for-codex`, outside this folder. Change the code and push it, and none of that goes along.
- **Limits.** Your Mac has to be awake, with the ChatGPT app open, on the same network. Away from home, use [Tailscale](https://tailscale.com). A locked iPhone shows the answer once you unlock it. Anyone holding it unlocked can ask too, with that chat's permissions.

[More limits, the reasons behind it, and test results](docs/details.md)

⭐ If it saves you a few taps, a star helps others find it.

<sub>Not affiliated with OpenAI or Apple. Videos, cropped: Big Buck Bunny, © copyright 2008, Blender Foundation / [www.bigbuckbunny.org](https://www.bigbuckbunny.org), and Caminandes 3: Llamigos, Blender Foundation, both [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Code: [MIT](LICENSE).</sub>
