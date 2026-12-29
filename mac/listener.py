"""The Mac's side of the connection: a private SSH listener that runs only service.py.

It is Apple's own sshd with its own port, its own key and its own list of iPhones. It is
separate from Remote Login, which can stay off. A phone's key can do one thing: ask Codex.
"""
import base64
import binascii
import json
import os
import plistlib
import shlex
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

from codex import Problem
from service import FOLDER

HERE = Path(__file__).resolve().parent
PORT = 22022
LABEL = "io.github.action-button-for-codex"
AGENT = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
CODE = ("service.py", "codex.py", "attachments.py")  # what runs for every question. The rest only serves ./setup


def settings():
    try:
        return json.loads((FOLDER / "config.json").read_text())
    except (OSError, ValueError):
        return {}


def save(**changes):
    """Change some settings. None removes one."""
    FOLDER.mkdir(mode=0o700, parents=True, exist_ok=True)
    temp = FOLDER / "config.json.new"
    with open(os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as file:
        json.dump({key: value for key, value in dict(settings(), **changes).items() if value is not None}, file, indent=2)
    temp.replace(FOLDER / "config.json")


def bonjour_name():
    name = subprocess.run(["/usr/sbin/scutil", "--get", "LocalHostName"], capture_output=True, text=True)
    return (name.stdout.strip() or socket.gethostname().split(".")[0]) + ".local"


def python():
    # A Homebrew Python can move when it is upgraded. Apple's stays put.
    tools = subprocess.run(["/usr/bin/xcode-select", "-p"], capture_output=True)
    return sys.executable if tools.returncode else "/usr/bin/python3"


def sshd_config(port):
    run = "%s -B %s" % (shlex.quote(python()), shlex.quote(str(FOLDER / "service" / "service.py")))
    return "\n".join([
        "Port %d" % port,
        'HostKey "%s"' % (FOLDER / "host_key"),
        'AuthorizedKeysFile "%s"' % (FOLDER / "iphones"),
        "PidFile none",
        "ForceCommand " + run,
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
        "PerSourcePenalties no",  # an app that is not paired yet keeps knocking, and must not be shut out for it
        "LoginGraceTime 30",
        "ClientAliveInterval 30",
        "ClientAliveCountMax 4",
        "LogLevel FATAL",
        "",
    ])


def install(port):
    if listening(port) and not AGENT.exists():
        raise Problem("Port %d is already in use on this Mac. Try another one: ./setup mac --port %d" % (port, port + 1))
    FOLDER.mkdir(mode=0o700, parents=True, exist_ok=True)
    FOLDER.chmod(0o700)
    code = FOLDER / "service"
    code.mkdir(mode=0o700, exist_ok=True)
    for name in CODE:  # a copy, so moving or deleting the repo does not break the phone
        shutil.copyfile(HERE / name, code / name)
    if not (FOLDER / "host_key").exists():
        subprocess.run(["/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "action-button-for-codex",
                        "-f", str(FOLDER / "host_key")], check=True)
    iphones = FOLDER / "iphones"
    iphones.touch(mode=0o600)
    iphones.chmod(0o600)
    (FOLDER / "sshd_config").write_text(sshd_config(port))
    save(port=port)
    AGENT.parent.mkdir(parents=True, exist_ok=True)
    with open(AGENT, "wb") as file:
        plistlib.dump({"Label": LABEL, "RunAtLoad": True, "KeepAlive": True, "ThrottleInterval": 30,
                       "ProcessType": "Interactive", "StandardOutPath": "/dev/null",
                       "StandardErrorPath": str(FOLDER / "listener.log"),
                       "ProgramArguments": ["/usr/sbin/sshd", "-D", "-e", "-f", str(FOLDER / "sshd_config")]}, file)
    launchctl("bootout", LABEL)
    for _ in range(20):  # launchd needs a moment after a stop
        launchctl("bootstrap", LABEL, AGENT)
        time.sleep(0.5)
        if listening(port):
            return
    raise Problem("The listener did not start. Its log is in %s" % (FOLDER / "listener.log"))


def launchctl(action, label, *files):
    domain = "gui/%d" % os.getuid()
    done = subprocess.run(["/bin/launchctl", action, domain if files else domain + "/" + label, *map(str, files)],
                          capture_output=True)
    return done.returncode == 0


def uninstall():
    launchctl("bootout", LABEL)
    if AGENT.exists():
        AGENT.unlink()
    if (FOLDER / "config.json").exists():
        shutil.rmtree(FOLDER)


def listening(port):
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=15) as link:  # long enough for a very busy Mac
            return link.recv(8).startswith(b"SSH-2.0")
    except OSError:
        return False


def host_key():
    return " ".join((FOLDER / "host_key.pub").read_text().split()[:2])


def keys(kind=""):
    """The keys that may connect. `kind` is what they were added as: iphone, simulator or try."""
    try:
        return [line for line in (FOLDER / "iphones").read_text().splitlines() if line.strip().endswith(kind)]
    except OSError:
        return []


def forget(kind=""):
    """Take keys away again. Without a kind, all of them."""
    keep = [line for line in keys() if not line.strip().endswith(kind)]
    (FOLDER / "iphones").write_text("".join(line + "\n" for line in keep))


def allow(key, kind):
    """Let one app in. Only an Ed25519 public key is accepted, and the restrictions are ours."""
    try:
        algorithm, body = key.split()[:2]
        good = algorithm == "ssh-ed25519" and base64.b64decode(body, validate=True)[4:15] == b"ssh-ed25519"
    except (ValueError, binascii.Error):
        good = False
    if not good:
        raise Problem("That is not the iPhone app's public key.")
    line = "restrict %s %s %s" % (algorithm, body, kind)
    if line not in keys():
        with open(FOLDER / "iphones", "a") as file:
            file.write(line + "\n")
