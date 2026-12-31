# For the AI doing the setup

You are helping someone put this app on their own iPhone and connect it to Codex on their own Mac. Run everything on that Mac, in a clone that can stay, such as `~/action-button-for-codex`. Read this file once, then let `./setup check` guide you.

## How to work

- Run every `./setup` command outside your sandbox, and ask the person to approve that.
- Start with `./setup check` and run it again after every step. It shows what works, what is missing and what comes next. Every command can be repeated safely, except `try`, which asks a new question each time, and `unpair` and `uninstall`, which undo the setup.
- Lines marked `HUMAN` need the person's own hands. Tell them exactly what to tap, one step at a time, and wait for their answer.
- Passwords, passcodes and verification codes are theirs to type. Never ask for one.
- Ask them which chat should answer. Do not choose for them.
- Leave Remote Login, the firewall and other settings alone. Nothing here needs them.
- If a command fails, read its message and the table below before you change any code.

## Steps

1. **Xcode and Apple Account.** The person installs Xcode from the App Store, opens it once, keeps iOS selected when it asks what to install, and signs in under Xcode > Settings > Apple Accounts. A free Apple Account is enough. Both downloads together are about 11 GB, so say so first.
2. **The chat.** Run `./setup chats` and ask which one should answer. A chat of its own works best, because every question from the iPhone lands there. For a new one, they send any first message in Codex in the ChatGPT app. Never use the chat you are working in: its question would wait for you, and you for its answer. The chat has to use GPT-6.3 Astra, which needs ChatGPT Plus or higher, because other models can't hear recordings. Its folder and permissions apply to every question, so ask the person to check them.
3. **The Mac.** Run `./setup mac --chat ID`, then `./setup try "What is two plus two?"`. This asks a real question and switches the ChatGPT app to that chat, so say so first. macOS may announce a new background item. That is the listener.
4. **The iPhone.** Ask which one it is. Only the last one you set up is renewed. It needs an Action button (iPhone 15 Pro, or any iPhone 16 or later) and iOS 26 or later. The person connects it with a cable, unlocks it and taps Trust. On the iPhone they turn on Settings > Privacy & Security > Developer Mode and tap Restart. After the restart they unlock it, tap Enable and enter the passcode. If Developer Mode isn't listed, open Xcode > Open Developer Tool > Device Hub (Xcode 26: Window > Devices and Simulators), select the iPhone, click Pair if it is offered, and look again.
5. **The app.** Run `./setup phone`. The first build takes a few minutes, so give it time or run it in the background. The iPhone has to be unlocked when it ends. If macOS asks for a password for codesign, the person types the Mac's password and clicks Always Allow. On a free account the first run usually stops with a message about trust. The person opens Settings > General > VPN & Device Management on the iPhone, taps their account and taps Trust. Then run the same command again.
6. **In the Action Button app.** It lists what is left, and the person does it. The list goes away with the first question:
   - Allow the microphone, and allow the local network when iOS asks.
   - Tap Add, choose Shortcuts, then Add Shortcut.
   - Open the iPhone's Settings > Action Button, swipe to Shortcut, tap Choose a Shortcut, and pick **Action Button for Codex**.
7. **The first question.** They press and hold the Action button on the side of the iPhone, let go, tap Allow the first time, talk, and tap Stop and Send. The answer appears on top of whatever is on screen. Finish with `./setup check`.
8. **An Apple Watch, if they want one.** Tried only in Apple's simulators so far, so say that first. It needs watchOS 26 or later, and Xcode needs watchOS too: `xcodebuild -downloadPlatform watchOS`, another few GB. Pair the watch with this Mac: Xcode > Open Developer Tool > Device Hub, click +, choose Pair Nearby Device, pick the watch and let the person type the code (Xcode 26: Window > Devices and Simulators). On the watch they turn on Settings > Privacy & Security > Developer Mode, which restarts it. Then run `./setup phone --watch` with the watch on the wrist and unlocked. On the watch they open Action Button, tap Ask and allow the microphone. `./setup check` does not look at the watch. `./setup phone --no-watch` leaves it out again.

Tell them at the end:

- The Mac has to be awake, with the ChatGPT app open.
- On a free account the app works for 7 days at a time. In the last 3 days this Mac tries several times a day to renew it, and shows a notification if it needs the iPhone. `./setup phone` does it by hand.
- The iPhone can ask that chat anything the chat is allowed to do. If the iPhone is lost, run `./setup unpair`.

**No iPhone at hand?** Do steps 1 to 3, then run `./setup simulator`. You are done when the app shows the chat's name under Your Mac. To ask something, the person clicks Ask in the simulated iPhone. It records through the Mac's microphone. The shortcut and the Action button can wait for the real iPhone.

**Away from home (not tested yet).** Use Tailscale, a private network between the two devices. Don't open a port on the router. The app still signs in to the Mac with its own key, and it tries the local network first.

1. The person installs Tailscale on both devices, on the Mac [from its own site](https://tailscale.com/download/mac) and on the iPhone from the App Store. They allow the VPN and sign in to the same account. A free one is enough. Remote-desktop apps with Tailscale built in keep it to themselves, so they can't replace it.
2. Get the Mac's name with `/Applications/Tailscale.app/Contents/MacOS/Tailscale status --json`. It is `DNSName` under `Self`, without the last dot. Run `./setup mac --also NAME.TAILNET.ts.net`, then `./setup phone`.
3. In Tailscale on the iPhone, they turn on VPN On Demand, with Cellular on Always and Wi-Fi on Except On, plus the name of the Wi-Fi at home. An iPhone runs one VPN at a time, so this stops while another one is on.

## When something goes wrong

| What you see | What to do |
|---|---|
| Xcode says iOS or watchOS is not installed | `xcodebuild -downloadPlatform iOS`, or `watchOS` |
| Xcode has several teams, or several iPhones are within reach | Ask which one, then add `--team` or `--device` as the message shows |
| "maximum App ID limit" or "maximum number of apps" | Limits of a free account: 10 new app IDs in 7 days, and 3 apps on an iPhone. Wait, or delete an app |
| "Your Mac can't be reached" on the iPhone | The Mac is asleep, on another network or behind a VPN, or the app may not use the local network (iPhone Settings > Apps > Action Button). If the Mac has a new name, or another port (`./setup mac --port N`), run `./setup phone` |
| "Your Mac doesn't know this iPhone yet" | `./setup phone` |
| "The connection to your Mac broke off" | The Mac was too busy to answer in time. The app keeps trying. Wait a minute |
| The app no longer opens | Its 7 days are over. `./setup phone` |
| The watch says the iPhone can't be reached | Open Action Button on the iPhone once, and keep the two close together |
| A question never gets an answer | Open the chat on the Mac. Codex may be waiting there for an approval, or ChatGPT quit in the middle |
| The button does nothing | It takes one question at a time. Wait for the answer, or close the last one with Done. To give up on a question, open the app and tap Cancel, or tap the shortcut in the Dynamic Island and stop it. Then check that a shortcut is chosen in Settings > Action Button |
| "could not run because the app quit unexpectedly" | iOS says this when the app is swiped away while it waits. Nothing is lost, the question is in the chat. Tap Cancel in the app instead |
| A card was gone after the iPhone locked | An open card closes when the iPhone locks. An answer is still in the chat, a recording is lost. In Apple's simulator the button then stayed silent until another shortcut had shown a card. If that happens on a real iPhone, run any other shortcut that shows something, or restart, and tap Done before it locks next time |
| It stopped working after a ChatGPT update | Everything asked of Codex is in `mac/codex.py`. To compare it with the current protocol, run `/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex app-server generate-json-schema --experimental --out DIR` |

## What it puts on this Mac

- `~/.action-button-for-codex`: settings, keys, the answers of the last 2 days, and the build. Recordings are not kept there. Everything that belongs to one person is in its `config.json`: the chat, the port, more addresses of this Mac, the signing team, the iPhone and the watch. `./setup` writes it, and builds both the app and the shortcut from it
- Two launch agents, `io.github.action-button-for-codex` and `io.github.action-button-for-codex.renew`
- A simulated iPhone named Action Button, if you ran `./setup simulator`

`./setup uninstall` removes all of it. Xcode keeps the signing certificate it made, as for any app. The person deletes the app and the shortcut on the iPhone.

## Changing the code

```
setup                      the command you run
mac/                       what runs on the Mac. Python 3.9 and its standard library, nothing else
  service.py               answers one call from the iPhone, and describes the messages
  codex.py                 everything asked of Codex
  attachments.py           optional pictures and location
                           (these three run for every question, the rest serves ./setup)
  listener.py              the private SSH listener, the iPhones it lets in, and the settings
  xcode.py                 everything asked of Xcode: build, sign, install, pair, simulate
  shortcut.py              builds the shortcut
  renewal.py               the timer that runs ./setup renew
  tests.py                 tests for this folder
iphone/                    what runs on the iPhone. SwiftUI, iOS 26 or later
  App/Shortcut.swift       the shortcut's three steps: record, wait, show
  App/Asker.swift          records a question and keeps track of it
  App/Courier.swift        takes a question to the Mac and waits for the answer
  App/Question.swift       one question and its answer
  App/Recorder.swift       starts the microphone without stopping a video
  App/MixingRecorder.swift the recorder it uses while the iPhone's own speaker is playing
  App/MacConnection.swift  what is said to the Mac, and this iPhone's key
  App/SSH.swift            the connection that carries it
  App/AnswerCard.swift     the card with the answer. Its text is in AnswerBody.swift
  App/RecentPictures.swift optional photos and screenshots
  App/Location.swift       optional location
  App/WatchRelay.swift     passes a question from the watch on to the Mac
  App/Trouble.swift        what can go wrong, in the words people read
  App/HomeView.swift       the app's own screen. Its settings are in SettingsView.swift
  DynamicIsland/           the red microphone in the Dynamic Island
  Tests/                   tests for this folder
  project.yml              describes the Xcode project
watch/                     what runs on the Apple Watch, for ./setup phone --watch
  App/WatchAsker.swift     records a question, hands it to the iPhone, waits for the answer
  App/WatchApp.swift       the screens
  Face/                    the button for the watch face
  Shared/                  what the watch and the iPhone say to each other
docs/                      pictures, test results and details for people
```

- `./setup phone` and `./setup simulator` build from a copy, so nothing personal ends up in this folder, and any change here can be pushed. Keep it that way. The tests fail if something of yours did get in, such as a team chosen in Xcode's own window.
- Rules to keep: only Stop and Send may send a recording. A question keeps its ID and is added to the chat at most once. An answer is shown only for the question it belongs to.
- Run the tests after a change. They use no real chat and no microphone:
  ```
  python3 mac/tests.py
  xcodebuild test -project iphone/ActionButton.xcodeproj -scheme ActionButton -destination 'platform=iOS Simulator,name=iPhone 17'
  ```
- After a change in `service.py`, `codex.py`, `attachments.py` or `listener.py`, run `./setup mac` again. After any other change, run `./setup phone` or `./setup simulator`. A changed shortcut has to be added again, in the app's settings.
- After adding a file to the app or changing `iphone/project.yml`, run `xcodegen generate` in `iphone/` (`brew install xcodegen`) and keep the project's `Package.resolved`.
