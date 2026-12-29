"""Answers the iPhone. sshd runs this file once for every connection, and nothing else.

The iPhone sends one line of JSON, sometimes followed by a recording:

    {"action": "probe"}
    {"action": "submit", "id": "...", "audioBytes": 12345, "place": {...}, "pictures": [...]}  + the recording
    {"action": "status", "id": "...", "waitMs": 12000}

It gets one JSON object back. `state` is one of
    ready      the Mac, Codex and the chosen chat all work
    unknown    not sure the question reached Codex. With "missing": true it did not, so send it again
    pending    Codex has the question
    complete   `answer` holds the whole answer
    rejected   it was not sent, and `message` says why

A question keeps its id through every retry, and it is added to the chat at most once.
"""
import base64
import fcntl
import json
import os
import re
import signal
import sqlite3
import subprocess
import sys
import tempfile
import time
import uuid
from contextlib import closing
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import attachments  # noqa: E402
from codex import Codex, Problem, Refused, open_chat  # noqa: E402

FOLDER = Path(os.environ.get("ACTION_BUTTON_HOME") or Path.home() / ".action-button-for-codex")
MARK = "action-button-"  # goes in front of a question's id in Codex
RECORDING = 48 * 1024 * 1024  # bytes, about 100 minutes
HEADER = 12 * 1024 * 1024
WAIT = 20  # seconds one status call may take
LOST = 20  # seconds before an unconfirmed question counts as never sent
GONE = 60  # seconds a question may be nowhere in the chat, or first in line with nothing happening
FORGET = 2 * 24 * 3600


def config():
    try:
        return json.loads((FOLDER / "config.json").read_text())
    except (OSError, ValueError):
        raise Problem("This Mac is not set up yet. Run: ./setup mac") from None


def database():
    db = sqlite3.connect(str(FOLDER / "questions.sqlite"), timeout=10, isolation_level=None)
    db.row_factory = sqlite3.Row
    db.execute("""CREATE TABLE IF NOT EXISTS questions (id TEXT PRIMARY KEY, chat TEXT NOT NULL, asked REAL NOT NULL,
                  state TEXT NOT NULL, answer TEXT, opened INTEGER NOT NULL DEFAULT 1, gone REAL)""")
    db.execute("DELETE FROM questions WHERE asked < ?", (time.time() - FORGET,))
    return db


def reply(question, state, **more):
    return dict(more, id=question, state=state)


def recording(data):
    """Check that this is a playable recording, then hand it to Codex untouched."""
    if len(data) > RECORDING:
        raise Problem("That recording is too long, so it was not sent.")
    if len(data) < 32 or data[4:8] != b"ftyp":
        raise Problem("That was not a usable recording, so it was not sent.")
    with tempfile.NamedTemporaryFile(suffix=".m4a", dir=str(FOLDER)) as file:
        file.write(data)
        file.flush()
        info = subprocess.run(["/usr/bin/afinfo", file.name], capture_output=True, text=True, timeout=20)
    length = re.search(r"duration: ([0-9.]+) sec", info.stdout)
    if info.returncode or " aac" not in info.stdout or not length or float(length.group(1)) < 0.2:
        raise Problem("Nothing was recorded, so nothing was sent.")
    return {"type": "audio", "url": "data:audio/mp4;base64," + base64.b64encode(data).decode()}


def submit(db, request, audio):
    question = request["id"]
    if db.execute("SELECT 1 FROM questions WHERE id=?", (question,)).fetchone():
        return status(db, question)
    try:
        parts, chat = [recording(audio)], config()["chat"]
    except Problem as problem:
        return reply(question, "rejected", message=str(problem))
    notes = [note for note in (attachments.place(request.get("place")),
                               attachments.save(FOLDER / "files", question, request.get("pictures"))) if note]
    if notes:
        parts.insert(0, {"type": "text", "text": "\n".join(notes), "text_elements": []})
    with open(FOLDER / "sending", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        # Written down first. If anything goes wrong from here on, the next call looks for the
        # question in the chat before the iPhone may send it again.
        if not db.execute("INSERT INTO questions (id, chat, asked, state) VALUES (?,?,?,'sending') ON CONFLICT DO NOTHING",
                          (question, chat, time.time())).rowcount:
            return status(db, question)
        asking = False
        try:
            with Codex() as codex:
                asking = True
                codex.ask(chat, MARK + question, parts)
        except Problem as problem:
            if not asking or isinstance(problem, Refused):  # it certainly did not reach the chat
                db.execute("UPDATE questions SET state='rejected', answer=? WHERE id=?", (str(problem), question))
        else:
            db.execute("UPDATE questions SET state='sent' WHERE id=?", (question,))
            open_chat(chat)
    if notes:
        clean_up_later()
    row = db.execute("SELECT * FROM questions WHERE id=?", (question,)).fetchone()
    return told(row) or reply(question, "pending" if row["state"] == "sent" else "unknown")


def still_sending():
    """The iPhone may hang up while a long recording is still on its way into the chat."""
    with open(FOLDER / "sending", "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return True
    return False


def told(row):
    """The final word on a question, if there is one."""
    if row["state"] == "done":
        return reply(row["id"], "complete", answer=row["answer"])
    if row["state"] == "rejected":
        return reply(row["id"], "rejected", message=row["answer"])


def status(db, question, wait=0):
    row = db.execute("SELECT * FROM questions WHERE id=?", (question,)).fetchone()
    if not row:
        return reply(question, "unknown", missing=True)
    if told(row):
        return told(row)
    end, chat = time.monotonic() + min(wait, WAIT), row["chat"]
    state, opened, gone = row["state"], row["opened"], row["gone"]

    def finish(answer):
        db.execute("UPDATE questions SET state='done', answer=? WHERE id=?", (answer, question))
        return reply(question, "complete", answer=answer)

    with Codex() as codex:
        while True:
            where, answer = codex.find(chat, MARK + question, row["asked"])
            now = time.time()
            if where == "done":
                return finish(answer)
            if where == "absent" and state == "sending" and now - row["asked"] > LOST and not still_sending():
                db.execute("DELETE FROM questions WHERE id=?", (question,))
                return reply(question, "unknown", missing=True)
            if where == "held":
                return finish("Codex was stopped in this chat, so your question is waiting there. "
                              "On your Mac, open the chat and click Resume or send a message.")
            if where != "absent":
                state = "sent"
            gone = (gone or now) if where in ("absent", "stuck") else None
            if state == "sent" and gone and now - gone > GONE:
                return finish("Codex no longer has this question. Look in the chat on your Mac." if where == "absent" else
                              "Codex has your question but isn't working on it. Open the chat on your Mac to continue.")
            # Codex does not look at a chat's queue while the chat is not loaded.
            if where == "stuck" and opened < 4 and now - row["asked"] > 6 * opened:
                opened += 1
                open_chat(chat)
            db.execute("UPDATE questions SET state=?, opened=?, gone=? WHERE id=?", (state, opened, gone, question))
            if time.monotonic() >= end:
                return reply(question, "pending" if state == "sent" else "unknown")
            time.sleep(1)


def probe():
    try:
        with Codex() as codex:
            name = codex.check(config()["chat"])
    except Problem as problem:
        return {"state": "rejected", "message": str(problem)}
    simulated = os.environ.get("SSH_CONNECTION", "").startswith("127.")  # it calls from this Mac itself
    (FOLDER / ("simulator-seen" if simulated else "iphone-seen")).touch()
    return {"state": "ready", "message": name}


def clean_up_later():
    subprocess.Popen([sys.executable, str(Path(__file__).resolve()), "clean-up"], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def read(stream):
    """One line of JSON and, for a submit, exactly the number of bytes it promised."""
    line = stream.readline(HEADER)
    if not line.endswith(b"\n"):
        raise ValueError("incomplete request")
    request = json.loads(line)
    if request["action"] not in ("probe", "submit", "status"):
        raise ValueError("unknown action")
    if request["action"] != "probe" and str(uuid.UUID(request["id"])) != request["id"]:
        raise ValueError("bad id")
    audio = b""
    if request["action"] == "submit":
        size = request["audioBytes"]
        if type(size) is not int or not 0 <= size <= 2 * RECORDING:
            raise ValueError("bad size")
        signal.alarm(60 + size // (64 * 1024))
        audio = stream.read(size)
        if len(audio) != size:
            raise ValueError("incomplete recording")
    return request, audio


def main():
    os.umask(0o077)
    if sys.argv[1:] == ["clean-up"]:
        time.sleep(attachments.KEEP + 5)
        return attachments.tidy(FOLDER / "files")
    if os.environ.get("SSH_ORIGINAL_COMMAND", "").strip() != "phone":
        sys.exit("This key can only ask Codex a question.")
    signal.alarm(60)
    try:
        request, audio = read(sys.stdin.buffer)
        signal.alarm(150)
        attachments.tidy(FOLDER / "files")
        if request["action"] == "probe":
            result = probe()
        else:
            with closing(database()) as db:
                if request["action"] == "submit":
                    result = submit(db, request, audio)
                else:
                    wait = request.get("waitMs") or 0
                    result = status(db, request["id"], wait / 1000 if type(wait) is int else 0)
    except Exception as error:
        sys.exit("The request failed: %r" % error)
    print(json.dumps(result))


if __name__ == "__main__":
    main()
