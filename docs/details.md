# Details

[简体中文](details.zh-CN.md) · [Back to the README](../README.md)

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

> **Why isn't this built into Codex?** OpenAI hasn't said, as far as we know. Our guess is the lock screen: a task can take minutes, and this kind of card can't open on a locked iPhone. Our app has the same limit, so the answer waits until you unlock.

## While you use it

- Every question uses the chat's own model, effort and speed. Change them in the chat, and the next question follows.
- When you ask, the ChatGPT app on your Mac switches to that chat.
- If Codex is busy in that chat, your question waits its turn.
- Until the answer is there, the button does nothing. To give up on a question, open the app and tap *Cancel*, or tap the shortcut in the Dynamic Island and stop it. If you swipe the app away instead, iOS says that it quit unexpectedly. The question stays in the chat either way.
- If you are out of Codex messages, the card says so, and when you can ask again.
- Turn on location, screenshots or photos in the app's settings. Only pictures from the last 2 minutes are sent.
- With the watch app, tap *Ask* on your Apple Watch, talk, then tap *Stop and Send*. On a Series 9, Ultra 2, SE 3 or later, a double tap of thumb and index finger does the same. The recording goes through your iPhone, which can stay in your pocket. An answer that comes within about half a minute should tap your wrist. For a later one, raise your wrist and open the app.
- Away from home, put [Tailscale](https://tailscale.com) on the Mac and the iPhone. The app reaches the Mac through it, and your router stays closed. An iPhone runs one VPN at a time, so it stops while another one is on. We haven't tried it yet.
- `./setup unpair` cuts the iPhone off. `./setup uninstall` removes everything it put on your Mac.
- With a free Apple Account, the app works for 7 days at a time. In the last 3 of them your Mac renews it, and tells you if it needs your iPhone.
- Questions go through `codex app-server`, which [may change without notice](https://learn.chatgpt.com/docs/developer-commands?surface=cli). If an update breaks it, start with `mac/codex.py`.

## Limits

- Your Mac has to be awake, with the ChatGPT app open, on the same network as your iPhone or connected to it with Tailscale.
- One question at a time. If Codex needs your approval, it waits for you on the Mac.
- If the iPhone locks while you talk, nothing is sent. If it locks while Codex works, the answer waits until you unlock.
- Tap *Done* before you lock the iPhone. Otherwise the button may stay silent until another shortcut has shown a card.
- Anyone holding your unlocked iPhone can ask Codex too, with that chat's permissions. What you ask goes to OpenAI, like everything in Codex.

## What we tested

**Not yet:** asking from a real iPhone, a real Apple Watch, headphones, talking over a loud video, video apps from the App Store, and Tailscale. The app grew out of a private one that its author uses every day on an iPhone 17 Pro.

We tested on December 29 to 31, 2026, with GPT-6.3 Astra and a Mac (macOS 27.3, Xcode 27.0, ChatGPT 26.1218). The iPhone was simulated, except where the table says otherwise. We pressed its Action button and played spoken questions into its microphone. The pictures in the README were recorded the same way, but their answers are examples. When we asked for real, Codex did read the progress of a 3D print and find hot pot places nearby. We have not let it book anything.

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
| Ask with no Codex messages left, with a stand-in for Codex | 27.0 | 3 seconds after Stop and Send, the card said so, and when to try again. The real Codex gave `./setup try` the same answer |
| Give up while Codex works: Cancel in the app, or stop the shortcut in the Dynamic Island | 27.0 | The shortcut ended without a word |
| Swipe the app away while Codex works | 27.0 | The shortcut ended, and iOS said that the app quit unexpectedly |
| Ask from the watch: a short question, a 34-second recording, a follow-up, and Cancel, with a stand-in for Codex | 27.0, watchOS 27.0 | Every question reached the Mac once, and its answer came back to the watch. Cancel sent nothing |
| Ask the real Codex from the watch | 27.0, watchOS 27.0 | The answer to a short question was on the watch 19 seconds after Stop and Send |
| Close the watch app while the question is on its way, and open it again | 27.0, watchOS 27.0 | It went on where it was, and nothing was sent twice |
| The answer comes while the watch shows its clock | 27.0, watchOS 27.0 | It popped up as a notification. A simulator can't show whether a real watch taps the wrist |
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
