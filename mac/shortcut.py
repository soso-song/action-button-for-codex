"""Builds the shortcut behind the Action button.

The app records and sends in one step. iOS gives a single step about 30 seconds, so the
shortcut then keeps asking the app "is it ready?" in short steps until the answer is there.
"""
import plistlib
import subprocess
import tempfile
import uuid
from pathlib import Path

from codex import Problem

NAME = "Action Button for Codex"


def build(bundle, team):
    steps = []

    def new():
        return str(uuid.uuid4()).upper()

    def add(action, **values):
        steps.append({"WFWorkflowActionIdentifier": action, "WFWorkflowActionParameters": values})

    def app(intent, output=None, **values):
        key = new()
        if output:
            values["CustomOutputName"] = output
        add("%s.%s" % (bundle, intent), UUID=key, AppIntentDescriptor={
            "TeamIdentifier": team, "BundleIdentifier": bundle, "Name": "Action Button",
            "AppIntentIdentifier": intent}, **values)
        return {"Value": {"OutputUUID": key, "Type": "ActionOutput", "OutputName": output},
                "WFSerializationType": "WFTextTokenAttachment"}

    def text(token):
        return {"Value": {"string": "\ufffc", "attachmentsByRange": {"{0, 1}": token["Value"]}},
                "WFSerializationType": "WFTextTokenString"}

    def when(token, match=None):
        key = new()
        test = {"WFCondition": 100} if match is None else {"WFCondition": 4, "WFConditionalActionString": match}
        add("is.workflow.actions.conditional", GroupingIdentifier=key, WFControlFlowMode=0,
            WFInput={"Type": "Variable", "Variable": token}, **test)
        return key

    def end(key):
        add("is.workflow.actions.conditional", GroupingIdentifier=key, WFControlFlowMode=2, UUID=new())

    ticket = app("RecordQuestion", "Ticket")
    sent = when(ticket)  # empty when the recording was cancelled
    loop = new()
    add("is.workflow.actions.repeat.count", GroupingIdentifier=loop, WFControlFlowMode=0, WFRepeatCount=99999)
    state = app("WaitForAnswer", "State", ticket=text(ticket))
    over = when(state, "end")
    add("is.workflow.actions.exit")
    end(over)
    ready = when(state, "ready")
    app("ShowAnswer", ticket=text(ticket), ShowWhenRun=True)
    add("is.workflow.actions.exit")
    end(ready)
    add("is.workflow.actions.repeat.count", GroupingIdentifier=loop, WFControlFlowMode=2, UUID=new())
    end(sent)
    return {"WFWorkflowActions": steps, "WFWorkflowClientVersion": "5037.0.19",
            "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowIcon": {"WFWorkflowIconGlyphNumber": 59729, "WFWorkflowIconStartColor": 946986751},
            "WFWorkflowImportQuestions": [], "WFWorkflowInputContentItemClasses": [], "WFWorkflowTypes": []}


def signed(bundle, team):
    """The shortcut, signed by Apple so that any iPhone can import it."""
    with tempfile.TemporaryDirectory() as folder:
        plain, result = Path(folder) / "plain.shortcut", Path(folder) / "signed.shortcut"
        plain.write_bytes(plistlib.dumps(build(bundle, team), fmt=plistlib.FMT_BINARY))
        done = subprocess.run(["/usr/bin/shortcuts", "sign", "--mode", "anyone", "--input", str(plain),
                               "--output", str(result)], capture_output=True, text=True)
        if done.returncode or not result.exists():
            raise Problem("Apple could not sign the shortcut. Check the internet connection, sign in to iCloud on this "
                          "Mac, and try again.\n        " + done.stderr.strip()[-300:])
        return result.read_bytes()
