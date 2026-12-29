# Press to Ask

[简体中文](README.zh-CN.md)

Hold the iPhone Action Button and talk. Your question goes into a Codex chat you already have on your Mac, and the answer pops up over whatever app you're using. ChatGPT never opens on your phone.

It's one Apple Shortcut and one Python file. There's no iPhone app to build, and no extra account.

![An answer from Codex showing on top of a web page in Safari](docs/demo.png)

*A real test: the question was about the [Wikipedia page](https://en.wikipedia.org/wiki/Lake_Ontario) that was open. The answer came back on top of it.*

> **Early version.** Community project, not affiliated with OpenAI or Apple.
>
> Tested on December 28, 2026 with an iPhone 14 Pro (iOS 27.0.1) and a Mac on macOS 27.3. Short questions, a follow-up and a task of about 105 seconds all came back. **Not tested yet:** speaking the question (I typed it), the Action Button itself (that iPhone doesn't have one), and getting the shortcut onto the phone through iCloud (I copied it over by hand).

## Why this exists

I wanted to ask Codex something in the middle of a video and keep watching. OpenAI's own iPhone shortcuts can't do that yet.

I checked these on December 28, 2026, in ChatGPT for iOS 1.2026.342:

| OpenAI's shortcut action | Stays in your current app | Lets you pick an existing Codex chat | Sends the answer back |
|---|---|---|---|
| Ask ChatGPT | No | No, only a new chat | No |
| Ask Codex | No | No, only a new chat | No |
| Message Dot | [No](https://learn.chatgpt.com/docs/dots/channels#ios-widgets-and-shortcuts) | No, opens your dot | No |
| Speak to ChatGPT Voice | [One user got it to](https://community.openai.com/t/1442621), with Open When Run off | No | By voice only |

"Speak to Codex Voice" also starts a live call, and it has no chat picker either.

**The Mac half already exists.** OpenAI's [`codex queue`](https://learn.chatgpt.com/docs/developer-commands?surface=cli) command sends text to a chat you already have. Nothing on the iPhone uses it, so this project adds the phone half.

**OpenAI knows people want this.** On OpenAI's forum, someone asked for a way to send text from an iOS Shortcut straight into an existing chat. In September 2026, OpenAI Support replied that it would pass the request on, with [no timeline](https://community.openai.com/t/64167/14).

**Short questions used to work.** Since [2023](https://techcrunch.com/2023/06/08/chatgpt-comes-to-ipad-adds-support-for-siri-and-shortcuts/), Ask ChatGPT had taken a prompt and handed the answer back to the shortcut. In December 2026, [one user reported](https://community.openai.com/t/1417107/3) that it now forces the app open. The version I checked no longer has a field for your question.

**iOS isn't what's stopping it.** Apple's design guidelines tell developers to let people use Action Button features ["without leaving their current context"](https://developer.apple.com/design/human-interface-guidelines/action-button).

### Why hasn't OpenAI done it?

OpenAI hasn't said. These are my guesses, most likely first:

- **These actions were built to open the app.** OpenAI's [release notes](https://learn.chatgpt.com/docs/changelog) describe them as ways to open Codex. They never mention asking and answering in place.
- **Codex tasks are long.** iOS normally gives a background action [up to 30 seconds](https://developer.apple.com/documentation/appintents/longrunningintent). One developer timed the old Ask ChatGPT on an iPhone, and it was [cut off at about 30 seconds](https://github.com/vadimchernets/poly-duo/blob/main/CHANGELOG.md). Codex can take minutes or hours. That explains why the answer doesn't come back, but not why asking has to open the app.
- **OpenAI wants you to review results in the app.** Approvals, code changes and long answers all live there.

It probably isn't a security rule. An action can require an unlocked phone and still stay in the background.

## Set it up

You need:

- A Mac that stays awake, with the ChatGPT desktop app open and at least one Codex chat
- Apple's Command Line Tools (`xcode-select --install`)
- An iPhone with an Action Button. On other iPhones, use Settings > Accessibility > Touch > Back Tap.
- The same Apple Account on both, with iCloud turned on for Shortcuts
- Both on the same Wi-Fi, or on a private network such as Tailscale

**1. On your Mac**

```bash
git clone https://github.com/soso-song/press-to-ask.git
```

```bash
cd press-to-ask && python3 press_to_ask.py install
```

Pick the chat that should answer your phone. A window opens with the shortcut. Click **Add Shortcut**, and iCloud brings it to your iPhone.

**2. On your iPhone**

1. Open Settings > Apps > Shortcuts > Advanced and turn on **Allow Running Scripts**.
2. In the Shortcuts app, edit **Press to Ask**. In either SSH step, tap the key next to **SSH Key** and choose **Copy Public Key**.

**3. Back on your Mac**

```bash
python3 press_to_ask.py phone
```

This reads the key from the clipboard, which your iPhone and Mac share, and prints a fingerprint for step 4. If it can't find the key, paste it in quotes at the end of the command.

**4. On your iPhone**

Open Settings > Action Button > Shortcut and choose **Press to Ask**. Hold the button and ask something short.

The first time, iOS asks whether the shortcut may run a script on your Mac, and then shows your Mac's fingerprint. Tap **Connect** only if it matches the one from step 3.

To test without a phone:

```bash
python3 press_to_ask.py ask "What is 6 times 7?"
```

If something doesn't work, this tells you what to fix:

```bash
python3 press_to_ask.py check
```

Other commands: `chat` picks another chat, `shortcut --host NAME` makes a shortcut for another address such as a Tailscale name, `remove-phones` disconnects every phone, and `uninstall` removes everything from the Mac.

## How it works

```text
iPhone   Action Button > Dictate Text > "ask" over SSH > "wait" over SSH, repeated > show the answer
Mac      ask  > codex queue        puts your words in the chat, unchanged
         wait > codex app-server   reads the finished answer, changes nothing
```

The ChatGPT desktop app runs the question in your chat, with that chat's own model and permissions. The phone waits in 20-second steps, so no single step has to stay connected for a long task.

## Limits

- If your phone is locked when the answer arrives, it may not pop up. In one short test it appeared after I unlocked the phone, but don't count on it. Either way, the answer is in the chat on your Mac.
- If your phone loses the Mac while it waits, the shortcut stops. The answer is still in the chat.
- Apple turns your speech into text on the way. The recording itself is not sent to your Mac.
- Answers show as plain text, so tables look rough.
- `codex queue` is documented by OpenAI. `codex app-server`, which reads the answer, [may change without notice](https://learn.chatgpt.com/docs/developer-commands?surface=cli). Run `check` after a ChatGPT update.

I also use an iPhone app of my own that sends the original recording and lays out tables. It isn't ready for other people to install, so it isn't here yet.

## Security

- Anyone holding your unlocked iPhone can ask Codex to do whatever the chosen chat is allowed to do. Pick a chat with permissions you're comfortable with.
- The shortcut is set not to run while your iPhone is locked. Leave it that way.
- The Mac accepts only the phone keys you add, and those keys can run only `ask` and `wait`. They can't open a shell or forward ports.
- Don't open the port on your router. Use a private network when you're away from home.
- Your questions go to OpenAI, as they do when you type them in Codex. This project sends nothing anywhere else. It keeps a fingerprint of each question for two days, not the words.

## When you don't need this

- **You don't mind switching apps.** Use OpenAI's [Codex on mobile](https://learn.chatgpt.com/docs/mobile).
- **You don't care which chat answers.** [Text your dot](https://learn.chatgpt.com/docs/dots/channels#texting) over iMessage. It's in beta for a limited number of ChatGPT Pro users in the U.S., Canada and Mexico.
- **You just want a quick answer and don't need your Mac.** Use Apple's [Use Model](https://support.apple.com/en-us/125148) action with ChatGPT.

## Related projects

- [Dot Phone](https://github.com/ErwannMillon/dot-helper) records from the Action Button and shows your dot's short answer in the Dynamic Island. You build it with Xcode.
- [Landline](https://github.com/darkshadoww/landline) records from the Action Button and passes requests to agents on your Mac, including Codex.
- [OpenBot](https://github.com/openbot-hub/openbot) is on the App Store and works from the Action Button with its own agents.

## Tests

```bash
python3 -m unittest discover tests
```

The tests use temporary folders, a stand-in for Codex, and the real macOS SSH tools on a spare local port. One test runs your installed Codex in an empty, offline sandbox to check that `codex queue` still works the same way.

## License

[MIT](LICENSE)
