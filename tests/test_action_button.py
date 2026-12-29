"""Run with: python3 -m unittest discover tests

Everything happens in temporary folders. No test touches your chats, your
settings, or the network outside this Mac.
"""
import contextlib
import getpass
import io
import json
import os
import plistlib
import shutil
import socket
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
import uuid
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.dont_write_bytecode = True
import action_button as app  # noqa: E402

CHAT = "11111111-2222-4333-8444-555555555555"

# A stand-in for the codex command. It keeps queued messages and turns in one file.
FAKE = r'''#!/usr/bin/env python3
import json, os, sys, time
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "codex.json")
def load(): return json.load(open(path))
if "--version" in sys.argv or "--help" in sys.argv: print("codex-cli test"); sys.exit()
if sys.argv[1] == "queue":
    data = load()
    if data.get("refuse"): sys.exit("error: " + data["refuse"])
    text = [a for a in sys.argv if a.startswith("--message=")][0][10:]
    data["queued"].append({"chat": sys.argv[sys.argv.index("--thread") + 1], "text": text})
    json.dump(data, open(path, "w")); print("Queued message x for thread y."); sys.exit()
for line in sys.stdin:
    call = json.loads(line)
    if "id" not in call: continue
    method, data = call["method"], load()
    if method == data.get("broken"):
        print(json.dumps({"id": call["id"], "error": {"message": "unknown method"}}), flush=True); continue
    if method == "thread/turns/list":
        start = int(call["params"].get("cursor") or 0); size = call["params"]["limit"]
        rows = data["turns"][::-1]
        more = str(start + size) if start + size < len(rows) else None
        result = {"data": rows[start:start + size], "nextCursor": more}
    elif method == "thread/list": result = {"data": data["chats"], "nextCursor": None}
    elif method == "thread/read": result = {"thread": data["chats"][0]}
    else: result = {}
    print(json.dumps({"id": call["id"], "result": result}), flush=True)
'''


def turn(question, answer=None, status="completed", started=None, ended=True):
    now = int(time.time()) if started is None else started
    items = [{"type": "userMessage", "content": [{"type": "text", "text": question}]}]
    items.append({"type": "agentMessage", "phase": "commentary", "text": "Looking into it"})
    if answer is not None:
        items.append({"type": "agentMessage", "phase": "final_answer", "text": answer})
    return {"id": str(uuid.uuid4()), "status": status, "startedAt": now,
            "completedAt": now + 1 if ended else None, "items": items}


class Case(unittest.TestCase):
    def setUp(self):
        self.temp = Path(tempfile.mkdtemp(prefix="action-button-for-codex-")).resolve()
        self.addCleanup(shutil.rmtree, self.temp, ignore_errors=True)
        self.root = self.temp / "home"
        self.root.mkdir(mode=0o700)
        self.fake = self.temp / "codex"
        self.fake.write_text(FAKE)
        self.fake.chmod(0o755)
        self.codex(chats=[{"id": CHAT, "name": "Daily"}, {"id": "other", "name": None, "preview": "Fix\n the bug"}])
        self.env = {"ACTION_BUTTON_HOME": str(self.root), "ACTION_BUTTON_CODEX": str(self.fake),
                    "ACTION_BUTTON_NO_OPEN": "1"}
        for patch in (mock.patch.dict(os.environ, self.env), mock.patch.object(app, "ROOT", self.root)):
            patch.start()
            self.addCleanup(patch.stop)
        app.save(self.root / "config.json", {"chat": CHAT, "port": 1})

    def codex(self, **changes):
        path = self.temp / "codex.json"
        data = json.loads(path.read_text()) if path.exists() else {"queued": [], "turns": [], "chats": []}
        data.update(changes)
        path.write_text(json.dumps(data))
        return data


class Asking(Case):
    def test_question_goes_to_the_chosen_chat_word_for_word(self):
        ticket = app.ask("  --what's  $HOME `date`?\n两人多少钱 ")
        self.assertRegex(ticket, app.TICKET)
        self.assertEqual(self.codex()["queued"], [{"chat": CHAT, "text": "--what's  $HOME `date`?\n两人多少钱"}])

    def test_the_words_are_not_kept(self):
        app.ask("my secret question")
        self.assertNotIn("secret", (self.root / "tickets.json").read_text())
        self.assertEqual((self.root / "tickets.json").stat().st_mode & 0o777, 0o600)

    def test_nothing_is_sent_when_nothing_was_heard(self):
        for silence in ("", "  \n", "\x00"):
            with self.assertRaises(app.Problem):
                app.ask(silence)
        self.assertEqual(self.codex()["queued"], [])

    def test_a_refusal_is_explained(self):
        self.codex(refuse="no such session")
        with self.assertRaisesRegex(app.Problem, "no such session"):
            app.ask("hello")


class Checking(Case):
    def report(self):
        (self.root / "phones").touch()
        with contextlib.redirect_stdout(io.StringIO()) as said, self.assertRaises(SystemExit):
            app.check(None)  # nothing listens on the test port, so it always finds something to fix
        return said.getvalue()

    def test_it_notices_when_answers_can_no_longer_be_read(self):
        self.assertIn("ok    Answers can be read", self.report())
        self.codex(broken="thread/turns/list")
        self.assertIn("FIX   Answers", self.report())

    def test_it_notices_when_the_chat_is_gone(self):
        self.assertIn("ok    Chat: Daily", self.report())
        self.codex(broken="thread/read")
        self.assertIn("FIX   Chat", self.report())


class Answers(Case):
    def test_only_the_answer_to_this_question_comes_back(self):
        old = turn("price?", "old answer", started=int(time.time()) - 500)
        ticket = app.ask("price?")
        self.codex(turns=[old, turn("something else", "wrong answer")])
        self.assertEqual(app.wait(ticket, 0), app.WAITING)
        self.codex(turns=[old, turn("price?", "$78"), turn("something else", "wrong answer")])
        self.assertEqual(app.wait(ticket, 0), "$78")

    def test_a_running_turn_is_not_an_answer(self):
        ticket = app.ask("go")
        for status in ("inProgress", "interrupted"):
            self.codex(turns=[turn("go", "half", status=status, ended=False)])
            self.assertEqual(app.wait(ticket, 0), app.WAITING)

    def test_a_stopped_turn_does_not_wait_for_ever(self):
        ticket = app.ask("go")
        self.codex(turns=[turn("go", status="interrupted")])
        self.assertIn("stopped", app.wait(ticket, 0))
        self.codex(turns=[turn("go")])
        self.assertIn("without a written answer", app.wait(ticket, 0))

    def test_asking_the_same_thing_twice_gives_each_its_own_answer(self):
        first = app.ask("again")
        self.codex(turns=[turn("again", "one")])
        self.assertEqual(app.wait(first, 0), "one")
        second = app.ask("again")
        self.assertEqual(app.wait(second, 0), app.WAITING)
        self.codex(turns=self.codex()["turns"] + [turn("again", "two")])
        self.assertEqual(app.wait(second, 0), "two")
        self.assertEqual(app.wait(first, 0), "one")

    def test_an_answer_behind_many_newer_turns_is_still_found(self):
        ticket = app.ask("first")
        self.codex(turns=[turn("first", "found")] + [turn("later %d" % n, "no") for n in range(45)])
        self.assertEqual(app.wait(ticket, 0), "found")

    def test_a_very_long_answer_is_cut_with_a_note(self):
        ticket = app.ask("long")
        self.codex(turns=[turn("long", "x" * (app.MAX_ANSWER + 5))])
        reply = app.wait(ticket, 0)
        self.assertTrue(reply.endswith("in the chat on your Mac."))
        self.assertLess(len(reply), app.MAX_ANSWER + 100)

    def test_unknown_and_old_tickets(self):
        with self.assertRaises(app.Problem):
            app.wait("action-button-" + "0" * 16, 0)
        ticket = app.ask("hello")
        with mock.patch.object(app, "KEEP", -1), self.assertRaises(app.Problem):
            app.wait(ticket, 0)


class Phone(Case):
    KEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJmEFn6rR1hZ1p1m0mYy7o3pZ8qk1l2m3n4o5p6q7r8s"

    def add(self, *words):
        with mock.patch("builtins.print"), mock.patch.object(app, "fingerprint_of_mac", return_value=""):
            app.add_phone(mock.Mock(key=list(words)))

    def test_a_key_is_added_once_and_locked_down(self):
        (self.root / "phones").touch()
        self.add(self.KEY)
        self.add(*self.KEY.split(), "iPhone")
        self.assertEqual((self.root / "phones").read_text(), "restrict " + self.KEY + " phone\n")

    def test_the_added_key_is_shown_the_way_the_iphone_shows_it(self):
        (self.root / "phones").touch()
        with mock.patch.object(app, "fingerprint_of_mac", return_value=""), \
                contextlib.redirect_stdout(io.StringIO()) as said:
            app.add_phone(mock.Mock(key=self.KEY.split()))
        shown = subprocess.run(["/usr/bin/ssh-keygen", "-l", "-E", "md5", "-f", "-"], input=self.KEY,
                               capture_output=True, text=True).stdout.split()[1]
        self.assertIn(shown[len("MD5:"):], said.getvalue())

    def test_anything_else_is_refused(self):
        (self.root / "phones").touch()
        for text in ("hello", "ssh-ed25519 notbase64!", "ssh-rsa " + self.KEY.split()[1],
                     'command="sh" ' + self.KEY):
            with self.assertRaises(app.Problem):
                self.add(text)
        self.assertEqual((self.root / "phones").read_text(), "")

    def test_the_shortcut_waits_in_short_steps(self):
        data = plistlib.loads(plistlib.dumps(app.shortcut("mac.local", 22022, "me"), fmt=plistlib.FMT_BINARY))
        names = [a["WFWorkflowActionIdentifier"].rsplit("actions.", 1)[1] for a in data["WFWorkflowActions"]]
        self.assertEqual(names, ["dictatetext", "runsshscript", "repeat.count", "runsshscript", "gettext",
                                 "conditional", "conditional", "showresult", "exit", "conditional", "repeat.count"])
        steps = [a["WFWorkflowActionParameters"] for a in data["WFWorkflowActions"]]
        self.assertEqual([steps[1]["WFSSHScript"], steps[3]["WFSSHScript"]], ["ask", "wait"])
        self.assertEqual(steps[1]["WFInput"]["Value"]["OutputUUID"], steps[0]["UUID"])
        self.assertEqual(steps[3]["WFInput"]["Value"]["OutputUUID"], steps[1]["UUID"])
        # iOS refuses to compare an SSH result directly, so "If" has to look at the text step.
        self.assertEqual(steps[5]["WFInput"]["Variable"]["Value"]["OutputUUID"], steps[4]["UUID"])
        self.assertEqual(steps[5]["WFConditionalActionString"], app.WAITING)
        self.assertIs(data["WFWorkflowIsDisabledOnLockScreen"], True)

    def test_chats_can_be_chosen_by_number_id_or_name(self):
        for wanted, chat in (("1", CHAT), ("2", "other"), (CHAT, CHAT), ("Fix the bug", "other")):
            self.assertEqual(app.choose_chat(wanted)[0], chat)
        with self.assertRaises(app.Problem):
            app.choose_chat("3")


class Listener(Case):
    """The real macOS sshd and ssh, on a spare local port."""

    def setUp(self):
        super().setUp()
        with socket.socket() as spare:
            spare.bind(("127.0.0.1", 0))
            self.port = spare.getsockname()[1]
        app.write_files(self.port, CHAT)
        # The forced command starts with a clean environment, so hand it the test settings.
        wrapper = self.temp / "serve"
        wrapper.write_text("#!/bin/sh\nexport %s\nexec %s %s serve\n" % (
            " ".join("%s='%s'" % kv for kv in self.env.items()), app.python(), self.root / "action_button.py"))
        wrapper.chmod(0o755)
        lines = (self.root / "sshd_config").read_text().splitlines()
        lines = ["ForceCommand %s" % wrapper if x.startswith("ForceCommand") else x for x in lines]
        (self.root / "sshd_config").write_text("\n".join(["ListenAddress 127.0.0.1"] + lines) + "\n")
        for name in ("phone", "stranger"):
            subprocess.run(["/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(self.temp / name)],
                           check=True)
        with mock.patch("builtins.print"):
            app.add_phone(mock.Mock(key=(self.temp / "phone.pub").read_text().split()))
        self.sshd = subprocess.Popen(["/usr/sbin/sshd", "-D", "-e", "-f", str(self.root / "sshd_config")],
                                     stderr=subprocess.DEVNULL)
        self.addCleanup(self.sshd.wait)
        self.addCleanup(self.sshd.terminate)
        for _ in range(50):
            if app.listening(self.port):
                return
            time.sleep(0.1)
        self.fail("sshd did not start")

    def ssh(self, command, text="", key="phone", *more):
        return subprocess.run(
            ["/usr/bin/ssh", "-F", "/dev/null", "-p", str(self.port), "-i", str(self.temp / key), *more,
             "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none", "-o", "BatchMode=yes",
             "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR",
             getpass.getuser() + "@127.0.0.1", command], input=text, capture_output=True, text=True, timeout=40)

    def test_a_full_question_and_answer(self):
        ticket = self.ssh("ask", "两人多少钱？\n").stdout
        self.assertRegex(ticket, app.TICKET)
        self.assertEqual(self.codex()["queued"][0]["text"], "两人多少钱？")
        self.codex(turns=[turn("两人多少钱？", "| 项目 | 价格 |\n|---|---|\n| 合计 | $78 |")])
        self.assertEqual(self.ssh("wait", ticket).stdout, "| 项目 | 价格 |\n|---|---|\n| 合计 | $78 |")

    def test_problems_reach_the_phone_as_text(self):
        said = self.ssh("ask", "")
        self.assertEqual((said.returncode, said.stdout), (0, "Nothing was heard, so nothing was sent."))
        self.assertEqual(self.ssh("wait", said.stdout).stdout, said.stdout)
        # The phone must never be told to wait for a question that does not exist.
        for lost in ("", app.WAITING):
            self.assertIn("try again", self.ssh("wait", lost).stdout)

    def test_the_phone_key_can_do_nothing_else(self):
        for command in ("id", "ask; id", "sh", "serve", ""):
            done = self.ssh(command)
            self.assertEqual((done.returncode, done.stdout), (1, ""), command)
        self.assertNotEqual(self.ssh("ask", "x", "phone", "-o", "ExitOnForwardFailure=yes",
                                     "-R", "0:127.0.0.1:22").returncode, 0)

    def test_the_fingerprint_is_the_one_the_phone_sees(self):
        seen = subprocess.run(["/usr/bin/ssh-keyscan", "-p", str(self.port), "127.0.0.1"], capture_output=True)
        shown = subprocess.run(["/usr/bin/ssh-keygen", "-l", "-E", "md5", "-f", "-"], input=seen.stdout,
                               capture_output=True).stdout.decode()
        self.assertIn(app.fingerprint_of_mac().lower(), shown)

    def test_other_keys_are_refused(self):
        self.assertEqual(self.ssh("ask", "hello", "stranger").returncode, 255)
        self.assertEqual(self.codex()["queued"], [])


@unittest.skipUnless(os.access(app.BUNDLED, os.X_OK), "needs the ChatGPT desktop app")
class RealCodex(unittest.TestCase):
    """Does the installed Codex still behave the way this project expects?

    Uses an empty Codex home with one made-up chat. The sandbox blocks the
    network and your real Codex folder.
    """

    def test_queue_and_read_back(self):
        home = Path(tempfile.mkdtemp(prefix="action-button-for-codex-codex-")).resolve()
        self.addCleanup(shutil.rmtree, home, ignore_errors=True)
        codex_home, chat, now = home / ".codex", str(uuid.uuid4()), int(time.time()) - 60
        day = codex_home / "sessions/2026/01/02"
        day.mkdir(parents=True)

        def event(kind, **body):
            stamp = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime(now))
            return json.dumps({"timestamp": stamp, "type": kind, "payload": body}) + "\n"

        running = str(uuid.uuid4())
        (day / ("rollout-2026-01-02T03-04-05-%s.jsonl" % chat)).write_text(
            event("session_meta", id=chat, session_id=chat, timestamp="2026-01-02T03:04:05.000Z", cwd=str(home),
                  originator="test", cli_version="0.1.0", source="vscode", model_provider="openai",
                  history_mode="legacy")
            + event("event_msg", type="task_started", turn_id=running, started_at=now, model_context_window=1000)
            + event("event_msg", type="user_message", message="two people?", images=[], local_images=[],
                    text_elements=[])
            + event("event_msg", type="agent_message", message="$78", phase="final_answer")
            + event("event_msg", type="task_complete", turn_id=running, last_agent_message="$78", started_at=now,
                    completed_at=now + 5))
        rules = "(version 1)(allow default)(deny network*)(deny file-read* file-write* (subpath %s))" % json.dumps(
            str(Path.home() / ".codex"))
        wrapper = home / "codex"
        wrapper.write_text("#!/bin/sh\nexport HOME='%s' CODEX_HOME='%s'\nexec /usr/bin/sandbox-exec -p '%s' '%s' \"$@\"\n"
                           % (home, codex_home, rules, app.BUNDLED))
        wrapper.chmod(0o755)
        root = home / "app"
        root.mkdir(mode=0o700)
        with mock.patch.dict(os.environ, ACTION_BUTTON_CODEX=str(wrapper), ACTION_BUTTON_NO_OPEN="1"), \
                mock.patch.object(app, "ROOT", root):
            self.assertEqual(app.choose_chat("1"), (chat, "two people?"))
            app.save(root / "config.json", {"chat": chat, "port": 1})
            note = {"chat": chat, "asked": now, "text": app.fingerprint("two people?")}
            with app.Server() as server:
                self.assertEqual(app.reply_in(app.matching_turn(server, note)), "$78")
            self.assertRegex(app.ask("-- four people?"), app.TICKET)
        with sqlite3.connect(next(codex_home.glob("queue_*.sqlite"))) as db:
            rows = db.execute("select thread_id, payload_json from queued_items").fetchall()
        self.assertEqual([(row[0], json.loads(row[1])["UserInput"]["content"][0]["text"]) for row in rows],
                         [(chat, "-- four people?")])


if __name__ == "__main__":
    unittest.main()
