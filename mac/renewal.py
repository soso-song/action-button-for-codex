"""Renews the app on the iPhone before its signature runs out.

A free Apple Account signs an app for 7 days, a paid one for a year. Four times a day this Mac
looks at the date, and in the last 3 days it builds and installs the same app again.
"""
import os
import plistlib
import subprocess
from pathlib import Path

import listener
from service import FOLDER

LABEL = listener.LABEL + ".renew"
AGENT = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")


def start():
    AGENT.parent.mkdir(parents=True, exist_ok=True)
    with open(AGENT, "wb") as file:
        plistlib.dump({"Label": LABEL, "ProcessType": "Background",
                       "ProgramArguments": [listener.python(), str(FOLDER / "source" / "setup"), "renew"],
                       "StartCalendarInterval": [{"Hour": hour, "Minute": 30} for hour in (4, 10, 16, 22)],
                       "EnvironmentVariables": {key: os.environ[key] for key in ("DEVELOPER_DIR",) if key in os.environ},
                       "StandardOutPath": str(FOLDER / "renew.log"), "StandardErrorPath": str(FOLDER / "renew.log")}, file)
    if not listener.launchctl("print", LABEL):  # never restart it from within itself
        listener.launchctl("bootstrap", LABEL, AGENT)


def stop():
    listener.launchctl("bootout", LABEL)
    if AGENT.exists():
        AGENT.unlink()


def tell(text):
    subprocess.run(["/usr/bin/osascript", "-e", 'display notification "%s" with title "Action Button for Codex"' % text],
                   capture_output=True)
