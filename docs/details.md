# Details

[简体中文](details.zh-CN.md) · [Back to the README](../README.md)

## While you use it

- When you ask, the ChatGPT app on your Mac switches to that chat.
- If Codex is busy in that chat, your question waits its turn.
- Until the answer is there, the button does nothing. To give up on a question, tap the shortcut in the Dynamic Island and stop it.
- You can also send your location, and screenshots or photos from the last 2 minutes. All of it is off until you turn it on in the app's settings.
- Away from home, [Tailscale](https://tailscale.com) should work too, but we haven't tried it.
- `./setup unpair` cuts the iPhone off. `./setup uninstall` removes everything it put on your Mac.
- With a free Apple Account, the app works for 7 days at a time. In the last 3 of them your Mac renews it, and tells you if it needs your iPhone.
- Questions go through `codex app-server`, which [may change without notice](https://learn.chatgpt.com/docs/developer-commands?surface=cli). If an update breaks it, start with `mac/codex.py`.

## What we tested

**Not yet:** asking from a real iPhone, headphones, talking over a loud video, video apps from the App Store, and Tailscale. The app grew out of a private one that its author uses every day on an iPhone 17 Pro.

We tested on December 29, 2026, with GPT-6.3 Astra and a Mac (macOS 27.3, Xcode 27.0, ChatGPT 26.1218). The iPhone was simulated, except where the table says otherwise. We pressed its Action button and played spoken questions into its microphone. The pictures in the README were recorded the same way, but their answers are examples. When we asked for real, Codex did read the progress of a 3D print and find hot pot places nearby. We have not let it book anything.

| Test | iOS | Result |
|---|---|---|
| Ask while a video with sound plays in Safari | 27.0 | The video never paused: not while we talked, not while Codex worked, not when the answer appeared |
| Keep scrolling full-screen videos while Codex works, in a small player app made for this test | 27.0 | The answer appeared on top, and the videos kept playing with sound: 76.2 seconds of film in 76.6 seconds. In an earlier run one stood still, probably because our test player had not loaded enough of it |
| Two short questions in a row | 27.0 | Each answer appeared 5 to 15 seconds after Stop and Send. The second one built on the first |
| Four-minute task, iPhone locked the whole time | 27.0 | The answer appeared as soon as we unlocked it |
| Ask while Codex is busy with something else | 26.1 | The question waited its turn and was answered |
| Lock the iPhone while an answer is open | 26.1, 27.0 | The answer closed, and the button did nothing until another shortcut had shown a card. We don't know yet whether a real iPhone does this |
| Send a photo and the location along | 27.0 | Codex read the total on a photographed receipt and named the city |
| Answers with tables, code, lists and file trees, in English and Chinese | 27.0 | All readable. A very long one is cut, with a note that the rest is in the chat |
| Tap Cancel | 27.0 | Nothing was sent |
| Mac can't be reached | 27.0 | Nothing was sent, and the app said why |
| Set up by an AI that had never seen the project | 27.0 | It got the app running in the simulator with nothing but this repo |
| Install on a real iPhone 14 Pro with a free Apple Account | 27.0.1 | Built, signed, installed and paired in less than 2 minutes. That iPhone has no Action button, and we have not asked it anything yet |
| Renew the app on that iPhone, with the date changed so that 2.5 days were left | 27.0.1 | The Mac's own schedule built and installed it again, good for another 7 days |

## What the official shortcuts do

| Action | What happens |
|---|---|
| Ask ChatGPT | Opens ChatGPT with a new chat |
| Ask Codex | Opens a new Codex chat in ChatGPT, with dictation if you turn it on |
| Message Dot | [Opens ChatGPT](https://learn.chatgpt.com/docs/dots/channels#create-an-apple-shortcut) to your dot |
| Speak to ChatGPT Voice, Speak to Codex Voice, Call Dot | Start a live voice call |

We read this on December 28, 2026, in ChatGPT for iOS 1.2026.342 and on the linked pages. We ran only *Ask ChatGPT*. One user got *Speak to ChatGPT Voice* to [start without switching apps](https://community.openai.com/t/1442621), but that's a call with ChatGPT, not a message to your Codex chat.
