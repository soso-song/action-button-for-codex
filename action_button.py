#!/usr/bin/env python3
"""Action Button for Codex: talk to one of your Codex chats from your iPhone.

The iPhone side is a plain Apple Shortcut. This file is the whole Mac side. It
runs a small SSH listener that accepts two commands from your phone and nothing
else: "ask" and "wait". Questions go in through `codex queue`, and answers are
read back through `codex app-server`.
"""
import argparse
import base64
import binascii
import contextlib
import fcntl
import getpass
import hashlib
import json
import os
import plistlib
import re
import secrets
import shlex
import shutil
import signal
import socket
import subprocess
import sys
import time
import uuid
from pathlib import Path

VERSION = "0.1.0"
ROOT = Path(os.environ.get("ACTION_BUTTON_HOME") or Path.home() / ".action-button-for-codex")
LABEL = "io.github.action-button-for-codex"
AGENT = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
CHATGPT = "/Applications/ChatGPT.app"
BUNDLED = CHATGPT + "/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"

PORT = 22022
MAX_QUESTION = 8000  # bytes
MAX_ANSWER = 60000  # characters
HOLD = 20  # seconds one "wait" call stays open, so no step on the phone runs long
KEEP = 2 * 24 * 3600  # seconds before a ticket is forgotten
WAITING = "action-button-wait"  # tells the shortcut to go round once more
TICKET = re.compile(r"action-button-[0-9a-f]{16}")
KEY_TYPES = ("ssh-ed25519", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384",
             "ecdsa-sha2-nistp521", "ssh-rsa")


class Problem(Exception):
    """Something the person can act on. The text is shown as it is."""


# Codex ---------------------------------------------------------------------

def codex():
    # The app and the command must share one version, so prefer the bundled one.
    for path in (os.environ.get("ACTION_BUTTON_CODEX"), BUNDLED, shutil.which("codex")):
        if path and os.access(path, os.X_OK):
            return path
    raise Problem("Codex was not found. Install the ChatGPT desktop app and open it once.")


class Server:
    """A short-lived client that only reads, never starts or changes a chat."""

    def __enter__(self):
        self.count = 0
        self.proc = subprocess.Popen([codex(), "app-server"], text=True, stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.call("initialize", {"clientInfo": {"name": "action-button-for-codex", "version": VERSION}})
        self.send({"method": "initialized"})
        return self

    def __exit__(self, *_):
        self.proc.kill()
        self.proc.communicate()

    def send(self, message):
        try:
            self.proc.stdin.write(json.dumps(message) + "\n")
            self.proc.stdin.flush()
        except BrokenPipeError:
            raise Problem("Codex stopped unexpectedly. Open the ChatGPT app and try again.") from None

    def call(self, method, params):
        self.count += 1
        self.send({"id": self.count, "method": method, "params": params})
        for line in self.proc.stdout:
            reply = json.loads(line)
            if reply.get("id") != self.count:
                continue
            if "error" in reply:
                raise Problem("Codex refused %s: %s" % (method, reply["error"].get("message")))
            return reply["result"]
        raise Problem("Codex stopped unexpectedly. Open the ChatGPT app and try again.")


def recent_chats(server, limit=20):
    rows = server.call("thread/list", {"limit": limit, "sortDirection": "desc"})["data"]
    return [(row["id"], " ".join((row.get("name") or row.get("preview") or "Untitled").split()))
            for row in rows]


def open_chat(chat):
    # Codex can leave a queued message waiting while a chat is not loaded. Opening the
    # chat in the background loads it without taking over the screen.
    if os.environ.get("ACTION_BUTTON_NO_OPEN"):
        return
    with contextlib.suppress(OSError, subprocess.SubprocessError):
        subprocess.run(["/usr/bin/open", "-g", "-a", CHATGPT, "codex://threads/" + chat],
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, timeout=8)


# Questions and answers -------------------------------------------------------

def config():
    try:
        return json.loads((ROOT / "config.json").read_text())
    except (OSError, ValueError):
        raise Problem("This Mac is not set up yet. Run: python3 action_button.py install") from None


def save(path, data):
    temp = path.with_name(path.name + ".new")
    with open(os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump(data, f)
    temp.replace(path)


@contextlib.contextmanager
def tickets():
    """Which question each phone request belongs to. Holds a fingerprint, never the words."""
    path = ROOT / "tickets.json"
    with open(ROOT / "tickets.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            data = json.loads(path.read_text())
        except (OSError, ValueError):
            data = {}
        data = {k: v for k, v in data.items() if time.time() - v["asked"] < KEEP}
        yield data
        save(path, data)


def fingerprint(text):
    return hashlib.sha256(" ".join(text.split()).encode()).hexdigest()


def ask(text):
    text = "".join(c for c in text if c in "\n\t" or ord(c) >= 32).strip()
    if not text:
        raise Problem("Nothing was heard, so nothing was sent.")
    if len(text.encode()) > MAX_QUESTION:
        raise Problem("That question is too long, so it was not sent.")
    chat = config()["chat"]
    asked = time.time()
    try:
        sent = subprocess.run([codex(), "queue", "--thread", chat, "--message=" + text], text=True,
                              stdin=subprocess.DEVNULL, capture_output=True, timeout=40)
    except subprocess.TimeoutExpired:
        raise Problem("Codex took too long. Check the chat on your Mac before asking again.") from None
    if sent.returncode:
        reason = (sent.stderr.strip().splitlines() or ["no reason given"])[-1]
        raise Problem("Codex did not accept the question: " + reason[:200])
    ticket = "action-button-" + secrets.token_hex(8)
    with tickets() as known:
        known[ticket] = {"asked": asked, "chat": chat, "text": fingerprint(text), "opened": 1}
    open_chat(chat)
    return ticket


def matching_turn(server, note, taken=()):
    """The turn that carries this exact question. Never guess from the latest reply."""
    found, cursor = None, None
    for _ in range(10):
        params = {"threadId": note["chat"], "limit": 20, "sortDirection": "desc", "itemsView": "summary"}
        if cursor:
            params["cursor"] = cursor
        page = server.call("thread/turns/list", params)
        for turn in page["data"]:
            if (turn.get("startedAt") or 0) < note["asked"] - 5:
                return found
            words = ["".join(part.get("text") or "" for part in item["content"])
                     for item in turn["items"] if item["type"] == "userMessage"]
            if turn["id"] not in taken and note["text"] in map(fingerprint, words):
                found = turn  # keep looking, the earliest match is ours
        cursor = page.get("nextCursor")
        if not cursor:
            break
    return found


def reply_in(turn):
    """The finished answer, or None while Codex is still working."""
    # Another process can see a running turn as "interrupted" until it really ends.
    if turn["status"] == "inProgress" or not turn.get("completedAt"):
        return None
    final = [item["text"] for item in turn["items"] if item["type"] == "agentMessage"
             and item.get("phase") in ("final_answer", None) and item.get("text")]
    if final:
        text = final[-1]
        if len(text) > MAX_ANSWER:
            text = text[:MAX_ANSWER] + "\n\n… The rest is in the chat on your Mac."
        return text
    if turn["status"] == "completed":
        return "Codex finished without a written answer. Open the chat on your Mac."
    return "Codex stopped before it finished. Open the chat on your Mac."


def wait(ticket, hold=HOLD):
    """Return the answer, or WAITING when the phone should ask again."""
    with tickets() as known:
        note = known.get(ticket)
        taken = {v["turn"] for k, v in known.items() if k != ticket and v.get("turn")}
    if not note:
        raise Problem("This question is too old. Its answer is in the chat on your Mac.")
    end = time.monotonic() + hold
    with Server() as server:
        while True:
            turn = matching_turn(server, note, taken)
            if turn and note.get("turn") != turn["id"]:
                note["turn"] = turn["id"]
                with tickets() as known:
                    known[ticket] = note
            reply = turn and reply_in(turn)
            if reply:
                return reply
            if not turn and note["opened"] < 3 and time.time() - note["asked"] > 30 * note["opened"]:
                note["opened"] += 1
                with tickets() as known:
                    known[ticket] = note
                open_chat(note["chat"])
            if time.monotonic() >= end:
                return WAITING
            time.sleep(1.5)


def serve():
    """Runs for every SSH connection from the phone, whatever command it sent."""
    def too_slow(*_):
        raise Problem(WAITING)
    signal.signal(signal.SIGALRM, too_slow)
    signal.alarm(HOLD + 60)
    command = os.environ.get("SSH_ORIGINAL_COMMAND", "").strip()
    if command not in ("ask", "wait"):
        sys.exit("This key can only ask Codex a question.")
    # Shortcuts stops with a vague error when a command fails, so report problems as text.
    # "ask" hands its text to "wait", and "wait" shows anything that is not a ticket.
    try:
        body = sys.stdin.buffer.read(MAX_QUESTION + 4096).decode("utf-8", "replace")
        if command == "ask":
            print(ask(body), end="")
        elif TICKET.fullmatch(body.strip()):
            print(wait(body.strip()), end="")
        elif body.strip() in ("", WAITING):
            print("Your Mac did not answer. Please try again.", end="")
        else:
            print(body.strip()[:500], end="")
    except Problem as problem:
        print(problem, end="")
    except Exception as error:  # the phone still needs something it can show
        print("Something went wrong on your Mac. Look in the chat there.", end="")
        print(repr(error), file=sys.stderr)


# The shortcut ----------------------------------------------------------------

def shortcut(host, port, user):
    """Dictate, ask, then wait in short steps until there is something to show."""
    actions = []

    def add(name, **values):
        key = str(uuid.uuid4()).upper()
        actions.append({"WFWorkflowActionIdentifier": "is.workflow.actions." + name,
                        "WFWorkflowActionParameters": dict(values, UUID=key)})
        return key

    def output(key, name):
        return {"Value": {"OutputUUID": key, "Type": "ActionOutput", "OutputName": name},
                "WFSerializationType": "WFTextTokenAttachment"}

    def as_text(token):
        return {"Value": {"string": "\ufffc", "attachmentsByRange": {"{0, 1}": token["Value"]}},
                "WFSerializationType": "WFTextTokenString"}

    def ssh(script, given, name):
        key = add("runsshscript", WFSSHHost=host, WFSSHPort=str(port), WFSSHUser=user, WFSSHScript=script,
                  WFSSHAuthenticationType="SSH Key", WFInput=given, CustomOutputName=name)
        return output(key, name)

    words = output(add("dictatetext", WFDictateTextStopListening="After Pause"), "Dictated Text")
    ticket = ssh("ask", words, "Ticket")
    loop, check = str(uuid.uuid4()).upper(), str(uuid.uuid4()).upper()
    add("repeat.count", GroupingIdentifier=loop, WFControlFlowMode=0, WFRepeatCount=99999)
    reply = ssh("wait", ticket, "Reply")
    # "If" cannot compare what an SSH step returns until it is turned into text.
    answer = output(add("gettext", WFTextActionText=as_text(reply), CustomOutputName="Answer"), "Answer")
    add("conditional", GroupingIdentifier=check, WFControlFlowMode=0, WFCondition=4,
        WFConditionalActionString=WAITING, WFInput={"Type": "Variable", "Variable": answer})
    add("conditional", GroupingIdentifier=check, WFControlFlowMode=1)
    add("showresult", Text=as_text(answer))
    add("exit")
    add("conditional", GroupingIdentifier=check, WFControlFlowMode=2)
    add("repeat.count", GroupingIdentifier=loop, WFControlFlowMode=2)
    return {"WFWorkflowActions": actions, "WFWorkflowClientVersion": "5037.0.19",
            "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowIcon": {"WFWorkflowIconGlyphNumber": 59729, "WFWorkflowIconStartColor": 946986751},
            "WFWorkflowImportQuestions": [], "WFWorkflowInputContentItemClasses": [], "WFWorkflowTypes": [],
            # Otherwise anyone could press the button on your locked phone and instruct Codex.
            "WFWorkflowIsDisabledOnLockScreen": True}


def make_shortcut(host=None):
    setup = config()
    setup["host"] = host = host or bonjour_name()
    save(ROOT / "config.json", setup)
    plain, fresh, signed = (ROOT / name for name in (
        "unsigned.shortcut", "signed.shortcut", "Action Button for Codex.shortcut"))
    plain.write_bytes(plistlib.dumps(shortcut(host, setup["port"], getpass.getuser()), fmt=plistlib.FMT_BINARY))
    done = subprocess.run(["/usr/bin/shortcuts", "sign", "--mode", "anyone", "--input", str(plain),
                           "--output", str(fresh)], capture_output=True, text=True)
    plain.unlink()
    if done.returncode or not fresh.exists():
        raise Problem("Apple could not sign the shortcut. Check your internet connection, sign in to "
                      "iCloud, then run: python3 action_button.py shortcut")
    fresh.replace(signed)  # macOS deletes the file it signed a few minutes later, but not a renamed one
    return signed


# The listener ------------------------------------------------------------------

def bonjour_name():
    name = subprocess.run(["/usr/sbin/scutil", "--get", "LocalHostName"], capture_output=True, text=True)
    return (name.stdout.strip() or socket.gethostname().split(".")[0]) + ".local"


def python():
    # A Homebrew Python can move when it is upgraded. Apple's stays put, but it only
    # works once the Command Line Tools are installed.
    tools = subprocess.run(["/usr/bin/xcode-select", "-p"], capture_output=True)
    return sys.executable if tools.returncode else "/usr/bin/python3"


def sshd_config(port):
    program = ROOT / "action_button.py"
    return "\n".join([
        "Port %d" % port,
        'HostKey "%s"' % (ROOT / "host_key"),
        'AuthorizedKeysFile "%s"' % (ROOT / "phones"),
        "PidFile none",
        "AllowUsers " + getpass.getuser(),
        "ForceCommand %s %s serve" % (shlex.quote(python()), shlex.quote(str(program))),
        "AuthenticationMethods publickey",
        "PubkeyAuthentication yes",
        "PasswordAuthentication no",
        "KbdInteractiveAuthentication no",
        "HostbasedAuthentication no",
        "PermitRootLogin no",
        "UsePAM no",
        "StrictModes yes",
        "DisableForwarding yes",
        "PermitTTY no",
        "PermitTunnel no",
        "PermitUserEnvironment no",
        "PermitUserRC no",
        "MaxAuthTries 3",
        "MaxSessions 1",
        "MaxStartups 5:50:10",
        "LoginGraceTime 30",
        "ClientAliveInterval 30",
        "ClientAliveCountMax 2",
        "LogLevel FATAL",
        "",
    ])


def write_files(port, chat):
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    ROOT.chmod(0o700)
    program = ROOT / "action_button.py"
    if Path(__file__).resolve() != program.resolve():
        shutil.copyfile(__file__, program)
    if not (ROOT / "host_key").exists():
        subprocess.run(["/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "action-button-for-codex",
                        "-f", str(ROOT / "host_key")], check=True)
    phones = ROOT / "phones"
    phones.touch(mode=0o600)
    phones.chmod(0o600)
    (ROOT / "sshd_config").write_text(sshd_config(port))
    save(ROOT / "config.json", {"chat": chat, "port": port})


def stop():
    subprocess.run(["/bin/launchctl", "bootout", "gui/%d/%s" % (os.getuid(), LABEL)], capture_output=True)


def start(port):
    AGENT.parent.mkdir(parents=True, exist_ok=True)
    with open(AGENT, "wb") as f:
        plistlib.dump({"Label": LABEL, "RunAtLoad": True, "KeepAlive": True, "ThrottleInterval": 30,
                       "ProcessType": "Background", "StandardOutPath": "/dev/null",
                       "StandardErrorPath": str(ROOT / "listener.log"),
                       "ProgramArguments": ["/usr/sbin/sshd", "-D", "-e", "-f", str(ROOT / "sshd_config")]}, f)
    stop()
    for _ in range(20):  # launchd needs a moment after a stop
        subprocess.run(["/bin/launchctl", "bootstrap", "gui/%d" % os.getuid(), str(AGENT)], capture_output=True)
        time.sleep(0.5)
        if listening(port):
            return
    raise Problem("The listener did not start. Its log is in " + str(ROOT / "listener.log"))


def fingerprint_of_mac():
    done = subprocess.run(["/usr/bin/ssh-keygen", "-l", "-E", "md5", "-f", str(ROOT / "host_key.pub")],
                          capture_output=True, text=True)
    return done.stdout.split()[1].split(":", 1)[1].upper()  # written the way iOS shows it


def listening(port):
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=3) as link:
            link.settimeout(3)
            return link.recv(8).startswith(b"SSH-2.0")
    except OSError:
        return False


# Commands you run ----------------------------------------------------------------

def choose_chat(wanted=None):
    with Server() as server:
        chats = recent_chats(server)
    if not chats:
        raise Problem("No Codex chats were found. Start one in the ChatGPT app first.")
    if not wanted:
        print("\nWhich Codex chat should answer your phone?\n")
        for number, (_, name) in enumerate(chats, 1):
            print("%3d. %s" % (number, name[:70]))
        wanted = input("\nNumber: ").strip()
    if wanted.isdigit() and 1 <= int(wanted) <= len(chats):
        return chats[int(wanted) - 1]
    for chat, name in chats:
        if wanted in (chat, name):
            return chat, name
    raise Problem("That is not one of the listed chats.")


def install(args):
    chat, name = choose_chat(args.chat)
    if listening(args.port) and not AGENT.exists():
        raise Problem("Port %d is already in use. Try: python3 action_button.py install --port 22023" % args.port)
    write_files(args.port, chat)
    start(args.port)
    print("\nYour phone will talk to: " + name[:70])
    signed = make_shortcut(args.host)
    subprocess.run(["/usr/bin/open", str(signed)])
    print("""
Next:
  1. On this Mac, click Add Shortcut in the window that just opened.
  2. On your iPhone, turn on Settings > Apps > Shortcuts > Advanced > Allow Running Scripts.
     Then edit "Action Button for Codex" in the Shortcuts app. In either SSH step, tap the
     key next to SSH Key and choose Copy Public Key.
  3. Back here, run: python3 action_button.py phone
""")


def change_chat(args):
    setup = config()
    setup["chat"], name = choose_chat(args.chat)
    save(ROOT / "config.json", setup)
    print("Your phone now talks to: " + name[:70])


def hex_pairs(digest):
    return digest.digest().hex(":")


def add_phone(args):
    config()
    text = " ".join(args.key) or subprocess.run(["/usr/bin/pbpaste"], capture_output=True, text=True).stdout
    parts = text.split()
    try:
        kind, body = parts[0], parts[1]
        raw = base64.b64decode(body, validate=True)
        size = int.from_bytes(raw[:4], "big")
        good = kind in KEY_TYPES and raw[4:4 + size] == kind.encode()
    except (IndexError, binascii.Error):
        good = False
    if not good:
        raise Problem("No public key found on the clipboard. Copy it from the SSH step on your iPhone and try again.\n"
                      "If your devices don't share a clipboard, send the key to this Mac and paste it in quotes:\n"
                      '  python3 action_button.py phone "ssh-ed25519 AAAA..."')
    phones = ROOT / "phones"
    known = phones.read_text()
    if body not in known.split():
        with open(phones, "a") as f:
            f.write("restrict %s %s phone\n" % (kind, body))
    print("""Added this key. Your iPhone shows the same MD5 Hash when you tap the key:
  %s

Now set the Action Button to the shortcut "Action Button for Codex" and try it. The first time,
your iPhone asks whether to trust this Mac. Continue only if it shows this fingerprint:
  %s
(After a reinstall it warns that the host has changed. The same rule applies.)"""
          % (hex_pairs(hashlib.md5(raw)), fingerprint_of_mac()))


def remove_phones(_):
    config()
    (ROOT / "phones").write_text("")
    print("No phone can reach this Mac any more.")


def try_it(args):
    """The same path the phone uses, from the terminal."""
    ticket = ask(" ".join(args.question))
    print("Sent. Waiting for the answer. Press Control-C to stop waiting.", file=sys.stderr)
    reply = WAITING
    while reply == WAITING:
        reply = wait(ticket)
    print(reply)


def check(_):
    failed = False

    def line(good, text, fix=""):
        nonlocal failed
        failed |= not good
        print(("  ok    " if good else "  FIX   ") + text + ("" if good or not fix else "\n        " + fix))

    path = codex()
    version = subprocess.run([path, "--version"], capture_output=True, text=True).stdout.strip()
    line(True, "Codex command: " + version)
    queue = subprocess.run([path, "queue", "--help"], capture_output=True, text=True)
    line(not queue.returncode, "Codex can queue messages", "Update the ChatGPT app.")
    line(not subprocess.run(["/usr/bin/pgrep", "-x", "ChatGPT"], capture_output=True).returncode,
         "ChatGPT app is open", "Open it. It runs your chats.")
    setup = config()
    with Server() as server:
        try:
            chat = server.call("thread/read", {"threadId": setup["chat"]})["thread"]
            line(True, "Chat: " + " ".join((chat.get("name") or chat.get("preview") or "Untitled").split())[:60])
        except Problem:
            line(False, "Chat", "It may be archived or deleted. Run: python3 action_button.py chat")
        try:
            server.call("thread/turns/list", {"threadId": setup["chat"], "limit": 1, "itemsView": "summary"})
            line(True, "Answers can be read")
        except Problem:
            line(False, "Answers", "Codex may have changed. Look for a newer version of this project.")
    line(listening(setup["port"]), "Listener on port %d" % setup["port"], "Run: python3 action_button.py install")
    count = len((ROOT / "phones").read_text().split("\n")) - 1
    line(count > 0, "Phones connected: %d" % count, "Run: python3 action_button.py phone")
    print("  Your iPhone looks for this Mac at " + setup.get("host", bonjour_name()))
    if failed:
        sys.exit(1)


def uninstall(_):
    stop()
    if AGENT.exists():
        AGENT.unlink()
    if (ROOT / "config.json").exists():
        shutil.rmtree(ROOT)
    print("Removed from this Mac. Delete the shortcut on your iPhone yourself. Your chats were not touched.")


def main():
    parser = argparse.ArgumentParser(prog="action_button.py", description="Ask a Codex chat from your iPhone.")
    parser.add_argument("--version", action="version", version=VERSION)
    commands = parser.add_subparsers(dest="command", required=True, metavar="command")

    def command(name, run, help, **options):
        sub = commands.add_parser(name, help=help, description=help)
        sub.set_defaults(run=run)
        for flag, values in options.items():
            sub.add_argument(flag if values.get("nargs") else "--" + flag, **values)

    host = {"help": "name or address your phone uses for this Mac, such as a Tailscale name"}
    chat = {"help": "number, name or ID of the chat, instead of choosing from the list"}
    command("install", install, "Set up this Mac and create the shortcut", chat=chat, host=host,
            port={"type": int, "default": PORT, "help": "port for the listener (default %(default)s)"})
    command("phone", add_phone, "Connect an iPhone, using the key on the clipboard", key={"nargs": "*"})
    command("chat", change_chat, "Choose another chat", chat=chat)
    command("shortcut", lambda a: subprocess.run(["/usr/bin/open", str(make_shortcut(a.host))]),
            "Create the shortcut again", host=host)
    command("ask", try_it, "Ask from the terminal, to test without a phone", question={"nargs": "+"})
    command("check", check, "Show what works and what needs fixing")
    command("remove-phones", remove_phones, "Disconnect every phone")
    command("uninstall", uninstall, "Remove everything from this Mac")
    if sys.argv[1:] == ["serve"]:
        return serve()
    args = parser.parse_args()
    try:
        args.run(args)
    except Problem as problem:
        sys.exit(str(problem))
    except KeyboardInterrupt:
        sys.exit("\nStopped waiting. The answer will still be in the chat on your Mac.")


if __name__ == "__main__":
    main()
