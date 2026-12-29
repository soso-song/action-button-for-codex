# Action Button for Codex

[简体中文](README.zh-CN.md)

**Press the Action button on your iPhone and talk to Codex on your Mac. The answer appears on top of what you're doing.**

The official *Ask ChatGPT*, *Ask Codex* and *Message Dot* shortcuts take you to the ChatGPT app and leave the answer there. This one works in the background, even while a video plays.

| <img src="docs/ask.jpg" width="270" alt="A film is playing on an iPhone. A card at the top says Recording and has two buttons, Cancel and Stop and Send."> | <img src="docs/answer.jpg" width="270" alt="The film is still playing. A card at the top shows Codex's answer: Yes, all 12 tests are blocked because tip.py no longer exports split."> |
|:---:|:---:|
| *“I just changed tip.py. Did I break any tests?”* | Codex ran them and found the mistake. The film never stopped. |

- **You stay where you are.** No app opens on your iPhone, and your video keeps playing, even while you talk.
- **Codex hears you.** It gets your recording, not a transcript.
- **It's the chat you already use,** with the same history, files and permissions as on your Mac. Close the answer and press again to follow up.
- **Long tasks work.** The answer shows up when Codex is done, seconds or minutes later.
- **It's yours.** Your iPhone talks straight to your Mac. No server, no API key, no App Store.

> **Why isn't this built into Codex?** We found no answer from OpenAI. Our guess: a task can take minutes. By then your iPhone may be locked, and a locked iPhone can't show the answer. This app has the same limit, so the answer waits until you unlock.

<details>
<summary>What the official shortcuts do</summary>

| Action | What happens |
|---|---|
| Ask ChatGPT | Opens ChatGPT with a new chat |
| Ask Codex | Opens a new Codex chat in ChatGPT, with dictation if you turn it on |
| Message Dot | [Opens ChatGPT](https://learn.chatgpt.com/docs/dots/channels#create-an-apple-shortcut) to your dot |
| Speak to ChatGPT Voice, Speak to Codex Voice, Call Dot | Start a live voice call |

Read on December 28, 2026 in ChatGPT for iOS 1.2026.342 and on the linked pages. We ran only *Ask ChatGPT*. One user got *Speak to ChatGPT Voice* to [start without switching apps](https://community.openai.com/t/1442621), but that's a call with ChatGPT, not a message to your Codex chat.

</details>

## Let your AI set it up

This is for people who like to tinker: hand the repo to your AI and end up with a working app. You need:

- a Mac with the ChatGPT app and [Xcode](https://apps.apple.com/app/xcode/id497799835), which today needs Apple silicon and macOS 26.6
- an iPhone with an Action button, on iOS 26 or later, and its cable
- an Apple Account. A free one works
- ChatGPT Plus or higher. Only GPT-6.3 Astra, the default model, can hear recordings

Paste this into Codex on your Mac:

```
Set up https://github.com/soso-song/action-button-for-codex for me. Follow its AGENTS.md.
```

It checks what's missing, builds the app, puts it on your iPhone and pairs it with your Mac. You do what only you can: sign in to Xcode, plug in the iPhone, tap Trust and Allow, and choose the shortcut for the Action button.

To do it yourself, clone the repo and start with `./setup check`. It tells you the next step until everything works.

## Why it's built this way

| Choice | What you get |
|---|---|
| An app, not just a shortcut | It turns on the microphone without pausing your video. Apple's dictation step paused a video app when we tried it. |
| Your voice, not dictation | Names, code and mixed languages arrive the way you said them. |
| Your chat's own queue | The question joins the chat you already have. If Codex is busy, it waits its turn. |
| Many short waits, not one long one | iOS gives a background step 30 seconds. iOS 27 lets an app ask for more, iOS 26 doesn't. Short steps work on both, for as long as Codex needs. |
| SSH straight to your Mac | Nothing sits between your iPhone and your Mac. The iPhone's key can do one thing: ask that chat. |
| You build it yourself | Your copy, signed by you. Want it different? Ask your AI to change it. |

You can also send screenshots or photos from the last 2 minutes, or where you are. All of it is off until you turn it on.

## Good to know

- Your Mac has to be awake, with the ChatGPT app open and on the same network. Away from home, [Tailscale](https://tailscale.com) should work too, but we haven't tried it.
- It takes one question at a time. Until the answer is there, the button does nothing. To give up, tap the shortcut in the Dynamic Island and stop it.
- If the iPhone locks while you talk, nothing is sent. If it locks with an answer open, the answer closes, but it's still in the chat. Tap Done when you've read it.
- When you ask, the ChatGPT app on your Mac switches to that chat. If Codex needs your approval, it waits for you there.
- Your question goes to OpenAI, like everything you ask Codex.
- Anyone holding your unlocked iPhone can use this, so choose a chat with permissions you're comfortable with. `./setup unpair` cuts the iPhone off.
- With a free Apple Account, the app works for 7 days at a time. In the last 3 days your Mac renews it by itself, and tells you if it needs your iPhone.
- Questions go through `codex app-server`, which [may change without notice](https://learn.chatgpt.com/docs/developer-commands?surface=cli). If an update breaks it, start with `mac/codex.py`.

## Tested

**Not yet:** a real iPhone, headphones, video apps other than Safari, and Tailscale. The app grew out of a private one that its author uses every day on an iPhone 17 Pro.

December 29, 2026, with GPT-6.3 Astra, on a Mac (macOS 27.3, Xcode 27.0, ChatGPT 26.1218) with Apple's simulator, as an iPhone 17 Pro. We pressed the simulated Action button and played spoken questions into its microphone. Both pictures are from these tests.

| Test | iOS | Result |
|---|---|---|
| Ask while a film with sound plays in Safari | 27.0 | The film never paused: not while we talked, not while Codex worked, not when the answer appeared |
| Two short questions in a row | 27.0 | Each answer appeared 5 to 7 seconds after Stop and Send. The second one built on the first |
| Four-minute task, iPhone locked the whole time | 27.0 | The answer appeared as soon as we unlocked it |
| Ask while Codex is busy with something else | 26.1 | The question waited its turn and was answered |
| Lock the iPhone while an answer is open | 26.1, 27.0 | The answer closed, and the button did nothing until another shortcut had shown a card. We don't know yet whether a real iPhone does this |
| Tap Cancel | 27.0 | Nothing was sent |
| Mac can't be reached | 27.0 | Nothing was sent, and the app said why |
| Set up by an AI that had never seen the project | 27.0 | It got the app running in the simulator with nothing but this repo |
| Sign with a free Apple Account | | Signed for 7 days, not yet installed on an iPhone |

<sub>Community project, not affiliated with OpenAI or Apple. Film: Big Buck Bunny (cropped), © copyright 2008, Blender Foundation / [www.bigbuckbunny.org](https://www.bigbuckbunny.org), [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Code: [MIT](LICENSE).</sub>
