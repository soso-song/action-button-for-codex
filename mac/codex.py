"""Everything this project asks of Codex.

If a ChatGPT update breaks something, the fix is almost certainly in this file.
Every call goes to `codex app-server`, the program the ChatGPT app itself uses.
This helper only reads chats and adds to a chat's queue. It never runs a task:
the ChatGPT app picks the question up and answers it in your chat.
"""
import json
import os
import re
import subprocess
import threading
from contextlib import suppress

CHATGPT = "/Applications/ChatGPT.app"
BUNDLED = CHATGPT + "/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"


class Problem(Exception):
    """Something a person can act on. The text is shown to them as it is."""


class Refused(Problem):
    """Codex answered with an error, so the call had no effect."""


def program():
    path = os.environ.get("ACTION_BUTTON_CODEX") or BUNDLED
    if os.access(path, os.X_OK):
        return path
    raise Problem("Codex was not found. Install the ChatGPT desktop app and open it once.")


class Codex:
    """A short-lived connection to Codex."""

    def __init__(self, patience=90):
        self.patience = patience  # seconds before a silent Codex is given up on

    def __enter__(self):
        self.count = 0
        self.proc = subprocess.Popen([program(), "app-server"], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.guard = threading.Timer(self.patience, self.proc.kill)
        self.guard.daemon = True
        self.guard.start()
        try:
            # Adding a voice message to a queue is still marked experimental.
            self.call("initialize", clientInfo={"name": "action-button-for-codex", "version": "1"},
                      capabilities={"experimentalApi": True})
            self._send({"method": "initialized"})
        except Problem:
            self.__exit__()
            raise
        return self

    def __exit__(self, *_):
        self.guard.cancel()
        self.proc.kill()
        self.proc.communicate()

    def _send(self, message):
        try:
            self.proc.stdin.write(json.dumps(message).encode() + b"\n")
            self.proc.stdin.flush()
        except OSError:
            raise Problem("Codex stopped unexpectedly. Open the ChatGPT app and try again.") from None

    def call(self, method, **params):
        self.count += 1
        self._send({"id": self.count, "method": method, "params": params})
        for line in self.proc.stdout:
            reply = json.loads(line)
            if reply.get("id") != self.count or "method" in reply:
                continue
            if "error" in reply:
                raise Refused("Codex refused %s: %s" % (method, reply["error"].get("message")))
            return reply["result"]
        raise Problem("Codex stopped unexpectedly. Open the ChatGPT app and try again.")

    # Chats --------------------------------------------------------------------

    def chats(self, limit=20):
        rows = self.call("thread/list", limit=limit, sortKey="recency_at", sortDirection="desc")["data"]
        return [(row["id"], title(row)) for row in rows]

    def named(self, chat):
        """The ID of a chat, given its ID or its name."""
        if re.fullmatch(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}", chat):
            return chat
        found = [key for key, name in self.chats(100) if name.lower() == chat.strip().lower()]
        if len(found) != 1:
            raise Problem("%s called \"%s\". Take the ID from ./setup chats." % ("Several chats are" if found else "No recent chat is", chat))
        return found[0]

    def check(self, chat):
        """Read everything a question will need. Returns the chat's name."""
        name = self.listening(chat)
        self.call("thread/queue/list", threadId=chat, limit=1)
        self.call("thread/turns/list", threadId=chat, limit=1, sortDirection="desc", itemsView="summary")
        return name

    def listening(self, chat):
        """Make sure the chat's model can hear a recording. Returns the chat's name."""
        thread = self.call("thread/read", threadId=chat)["thread"]
        hears = {row["model"]: (row["displayName"], "audio" in row.get("inputModalities", []))
                 for row in self.call("model/list", limit=100, includeHidden=True)["data"]}
        name, good = hears.get(thread.get("model"), ("", True))
        if not good:
            raise Refused("The chat uses %s, which can't hear recordings. In the ChatGPT app, switch the chat to %s."
                          % (name, " or ".join(name for name, good in hears.values() if good) or "a model that can"))
        return title(thread)

    # Questions ----------------------------------------------------------------

    def ask(self, chat, question, parts):
        """Add one message to the chat's queue. `question` marks it so its answer can be found."""
        self.listening(chat)
        added = self.call("thread/queue/add", threadId=chat, clientUserMessageId=question, input=parts)
        if added["queuedSubmission"].get("clientUserMessageId") != question:
            raise Problem("Codex did not confirm the question.")

    def find(self, chat, question, asked):
        """What became of one question, and its answer once there is one.

        "absent"   Codex does not have it
        "queued"   it waits for something else in the chat to finish
        "stuck"    it is next, but the chat is not doing anything
        "held"     someone pressed Stop on the Mac, and the chat's queue waits for them
        "working"  Codex is answering it
        "done"     here is the answer

        Only the turn that carries this question's mark counts. Never fall back to
        the newest reply in the chat, which may answer something else.
        """
        cursor, newest = None, None
        for _ in range(40):
            page = self.call("thread/turns/list", threadId=chat, limit=10, sortDirection="desc",
                             itemsView="summary", **({"cursor": cursor} if cursor else {}))
            for turn in page["data"]:
                newest = newest or turn
                if any(item["type"] == "userMessage" and item.get("clientId") == question
                       for item in turn["items"]):
                    # Only the newest turn can still be running. An older one without an end was cut off.
                    return ("working", None) if turn is newest and not ended(turn) else ("done", self._answer(chat, turn))
            oldest = page["data"][-1].get("startedAt") if page["data"] else None
            cursor = page.get("nextCursor")
            if not cursor or (oldest and oldest < asked - 90):
                break
        waiting = [entry.get("clientUserMessageId")
                   for entry in self.call("thread/queue/list", threadId=chat, limit=50)["data"]]
        if question not in waiting:
            return "absent", None
        if newest and ended(newest) and newest["status"] == "interrupted":
            return "held", None
        return ("queued" if waiting[0] != question or (newest and not ended(newest)) else "stuck"), None

    def _answer(self, chat, turn):
        final = [item for item in turn["items"] if item["type"] == "agentMessage"
                 and item.get("phase") in ("final_answer", None) and item.get("text")]
        if final:
            text = final[-1]["text"]
            with suppress(Refused, KeyError):  # the summary may be shortened, so ask for the whole text
                for row in self.call("thread/items/read", threadId=chat, turnId=turn["id"],
                                     itemIds=[final[-1]["id"]])["data"]:
                    text = row["item"].get("text") or text
            return text
        if turn["status"] == "completed":
            return "Codex finished without a written answer. Look in the chat on your Mac."
        reason = " ".join(str((turn.get("error") or {}).get("message") or "").split())[:300]
        return "Codex stopped before it finished. Look in the chat on your Mac." + ("\n\n" + reason if reason else "")


def ended(turn):
    # Seen from another process, a running turn can look "interrupted" until it really ends.
    return turn["status"] != "inProgress" and bool(turn.get("completedAt"))


def title(row):
    return " ".join((row.get("name") or row.get("preview") or "Untitled").split())[:80]


def open_chat(chat):
    """Load the chat in the background. Codex can leave a question waiting until it is loaded."""
    if os.environ.get("ACTION_BUTTON_NO_OPEN"):
        return
    with suppress(OSError, subprocess.SubprocessError):
        subprocess.run(["/usr/bin/open", "-g", "-a", CHATGPT, "codex://threads/" + chat], timeout=8,
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
