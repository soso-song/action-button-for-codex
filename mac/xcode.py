"""Everything this project asks of Xcode: build the app, put it on an iPhone or in a simulator, and pair it."""
import contextlib
import getpass
import json
import plistlib
import re
import shutil
import subprocess
import tempfile
import time
from datetime import timezone
from pathlib import Path

import listener
import shortcut
from codex import Problem
from service import FOLDER

REPO = Path(__file__).resolve().parent.parent
# Copies to build from, so nothing personal is ever written into the repo. The iPhone's copy also renews the app,
# so trying something in the simulator must not change it.
SOURCE, TRIAL = FOLDER / "source", FOLDER / "trial"
APP = "ActionButton"
PROFILES = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
KEY = "Documents/iphone.pub"  # the app writes its public key here the first time it opens


def run(*command, timeout=120):
    try:
        return subprocess.run([str(part) for part in command], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(command, 1, "", "It took longer than %d seconds." % timeout)


def ask_json(*command, timeout=60):
    """Run a devicectl command and return its JSON result, or None."""
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder) / "out.json"
        run("/usr/bin/xcrun", "devicectl", *command, "--json-output", file, timeout=timeout)
        try:
            return json.loads(file.read_text()).get("result")
        except (OSError, ValueError):
            return None


# What this Mac has -------------------------------------------------------------

def version():
    """Xcode's version, or a Problem that says what is missing."""
    done = run("/usr/bin/xcodebuild", "-version")
    if done.returncode and Path("/Applications/Xcode.app").exists():
        raise Problem("Xcode is installed, but this Mac doesn't use it yet. Run this and type the Mac's password:\n"
                      "        sudo xcode-select -s /Applications/Xcode.app")
    if done.returncode:
        raise Problem("Install Xcode from the App Store and open it once.")
    if int(re.search(r"Xcode (\d+)", done.stdout).group(1)) < 26:
        raise Problem("Update Xcode to version 26 or later.")
    if run("/usr/bin/xcodebuild", "-checkFirstLaunchStatus").returncode:
        raise Problem("Open Xcode once, accept its license and let it finish installing.")
    return done.stdout.splitlines()[0]


def teams():
    """Signing teams of the Apple Accounts added to Xcode: [(id, name, free)]."""
    done = run("/usr/bin/defaults", "export", "com.apple.dt.Xcode", "-")
    try:
        accounts = plistlib.loads(done.stdout.encode()).get("IDEProvisioningTeamByIdentifier") or {}
    except (plistlib.InvalidFileException, ValueError):
        return []
    found = {team["teamID"]: (team["teamID"], team.get("teamName", ""), bool(team.get("isFreeProvisioningTeam")))
             for group in accounts.values() for team in group if team.get("teamID")}
    return sorted(found.values(), key=lambda team: team[2])  # paid teams first


def devices(kind="iPhone"):
    """The iPhones this Mac knows, or with "appleWatch" the watches."""
    result = ask_json("list", "devices")
    if result is None:
        raise Problem("Xcode's devicectl did not answer. Open Xcode once and try again.")
    found = []
    for row in result.get("devices", []):
        hard, link, soft = (row.get(part, {}) for part in
                            ("hardwareProperties", "connectionProperties", "deviceProperties"))
        if hard.get("reality") != "physical" or hard.get("deviceType") != kind:
            continue
        major, minor = (int(part) for part in re.findall(r"\d+", hard.get("productType", "0,0"))[:2])
        found.append({"id": hard.get("udid") or row["identifier"], "name": soft.get("name", kind),
                      "model": hard.get("marketingName", ""),
                      # A paired iPhone within reach can read "disconnected" until something needs it.
                      "ready": link.get("pairingState") == "paired" and link.get("tunnelState") != "unavailable",
                      "system": soft.get("osVersionNumber", "?"),
                      # iPhone 15 Pro was the first with an Action button. Every iPhone since the 16 has one.
                      "action_button": major >= 17 or (major, minor) in ((16, 1), (16, 2)),
                      "developer_mode": soft.get("developerModeStatus") == "enabled"})
    return found


# Building ----------------------------------------------------------------------

def bundle(team):
    # App IDs are unique across everyone's Apple Accounts, so the team's own ID goes in.
    return "actionbutton.codex." + (team or "simulator").lower()


def configure(team):
    """Copy the source and add what this app needs to know: who signs it, and which Mac to call."""
    settings = listener.settings()
    if not settings.get("port") or not settings.get("chat"):
        raise Problem("Set up the Mac first: ./setup mac")
    source = SOURCE if team else TRIAL
    if REPO != source.resolve():  # it is the copy itself that renews the app
        shutil.rmtree(source, ignore_errors=True)
        for name in ("mac", "iphone", "watch"):
            shutil.copytree(REPO / name, source / name, ignore=shutil.ignore_patterns("__pycache__", "xcuserdata"))
        shutil.copy2(REPO / "setup", source / "setup")
    (source / "iphone" / "Local.xcconfig").write_text(
        "DEVELOPMENT_TEAM = %s\nBASE_ID = %s\n" % (team or "", bundle(team)))
    made = source / "iphone" / "App" / "Generated"
    # A simulator shares this Mac's network.
    hosts = [listener.bonjour_name()] + settings.get("also", []) if team else ["127.0.0.1"]
    with open(made / "Mac.plist", "wb") as file:
        plistlib.dump({"hosts": hosts, "port": settings["port"], "user": getpass.getuser(),
                       "key": listener.host_key()}, file)
    (made / (shortcut.NAME + ".shortcut")).write_bytes(shortcut.signed(bundle(team), team or "SIMULATOR0"))
    return source / "iphone" / (APP + ".xcodeproj")


def build(team=None, device=None, simulator=None, watch=None):
    """Returns the finished app. Xcode makes certificates and registers the devices by itself."""
    command = ["/usr/bin/xcodebuild", "-project", configure(team),
               "-derivedDataPath", FOLDER / "build", "COMPILER_INDEX_STORE_ENABLE=NO"]
    app = FOLDER / "build" / "Build" / "Products" / ("Debug-iphonesimulator" if simulator else "Release-iphoneos") / (APP + ".app")
    if simulator:
        steps = [["-scheme", APP, "-configuration", "Debug", "-destination", "platform=iOS Simulator,id=" + simulator]]
    else:
        command += ["-configuration", "Release", "-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration"]
        steps = [["-scheme", APP + ("WithWatch" if watch else ""), "-destination", "platform=iOS,id=" + device]]
        if watch:  # built for the watch itself first, which registers it with Apple. On a free account that lasts 7 days
            steps.insert(0, ["-scheme", APP + "Watch", "-destination", "platform=watchOS,id=" + watch])
        shutil.rmtree(app, ignore_errors=True)  # it may still hold a watch app from last time
    log = FOLDER / "build.log"
    with open(log, "w") as file, contextlib.nullcontext() if simulator else fresh_profiles(team):
        for step in steps:
            done = subprocess.run([str(part) for part in command + step + ["build"]], stdout=file, stderr=subprocess.STDOUT, timeout=3600)
            if done.returncode:
                errors = [line.strip() for line in log.read_text(errors="replace").splitlines() if "error:" in line]
                raise Problem("Xcode could not build the app. The full log is in %s\n        %s"
                              % (log, "\n        ".join(dict.fromkeys(errors[:6])) or "It names no error."))
    return app


def profile(file):
    """The app ID a provisioning profile is for, and when it runs out."""
    done = subprocess.run(["/usr/bin/security", "cms", "-D", "-i", str(file)], capture_output=True)
    try:
        data = plistlib.loads(done.stdout)
        return (data["Entitlements"]["application-identifier"].partition(".")[2],
                data["ExpirationDate"].replace(tzinfo=timezone.utc).timestamp())
    except (plistlib.InvalidFileException, ValueError, KeyError):
        return None, 0


@contextlib.contextmanager
def fresh_profiles(team):
    """Xcode keeps using a profile until it has run out. Set this app's aside, so that it gets one with the full time."""
    aside = FOLDER / "old-profiles"
    shutil.rmtree(aside, ignore_errors=True)
    aside.mkdir()
    ours = [file for file in PROFILES.glob("*.mobileprovision") if (profile(file)[0] or "").startswith(bundle(team))]
    for file in ours:
        shutil.move(str(file), str(aside / file.name))
    try:
        yield
    except BaseException:
        for file in ours:
            shutil.move(str(aside / file.name), str(file))
        raise


# On the iPhone -------------------------------------------------------------------

def install(device, app, name="iPhone"):
    done = run("/usr/bin/xcrun", "devicectl", "device", "install", "app", "--device", device, app, timeout=300)
    if done.returncode:
        raise Problem("The %s did not accept the app:\n        %s" % (name, last_lines(done)))


def launch(device, team):
    done = run("/usr/bin/xcrun", "devicectl", "device", "process", "launch", "--device", device, bundle(team))
    if not done.returncode:
        return
    said = done.stdout + done.stderr
    if "locked" in said.lower():
        raise Problem("Unlock the iPhone, then run the same command again.")
    if "trust" in said.lower() or "invalid code signature" in said.lower() or "Security" in said:
        raise Problem("The app is installed, but the iPhone does not trust its developer yet. On the iPhone, open\n"
                      "        Settings > General > VPN & Device Management, tap your Apple Account and tap Trust.\n"
                      "        Then run the same command again.")
    raise Problem("The app did not open:\n        " + last_lines(done))


def key_from(device, team):
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder) / "iphone.pub"
        run("/usr/bin/xcrun", "devicectl", "device", "copy", "from", "--device", device, "--domain-type",
            "appDataContainer", "--domain-identifier", bundle(team), "--source", KEY, "--destination", file)
        return file.read_text().strip() if file.is_file() else None


def last_lines(done):
    lines = [line.strip() for line in (done.stderr or done.stdout).splitlines() if line.strip()]
    return "\n        ".join(lines[-4:])


# In a simulator, to try the app without an iPhone -----------------------------------

def simulator():
    """Start the simulated iPhone, and make one with an Action button first if there is none yet."""
    listed = json.loads(run("/usr/bin/xcrun", "simctl", "list", "-j").stdout)
    ours = listener.settings().get("simulator")
    if any(row["udid"] == ours and row.get("isAvailable") for group in listed["devices"].values() for row in group):
        return started(ours)
    systems = [row for row in listed["runtimes"] if row.get("isAvailable") and row["identifier"].split(".")[-1]
               .startswith("iOS-") and int(row["version"].split(".")[0]) >= 26]
    if not systems:
        raise Problem("Xcode has no iOS 26 or later simulator. Add one in Xcode > Settings > Components.")
    newest = max(systems, key=lambda row: [int(part) for part in row["version"].split(".")])
    pro = [row["identifier"] for row in newest.get("supportedDeviceTypes", []) if re.search(r"iPhone \d+ Pro$", row["name"])]
    made = run("/usr/bin/xcrun", "simctl", "create", "Action Button", sorted(pro)[-1], newest["identifier"])
    if made.returncode:
        raise Problem("Xcode could not make a simulator:\n        " + last_lines(made))
    listener.save(simulator=made.stdout.strip())
    return started(made.stdout.strip())


def started(udid):
    run("/usr/bin/xcrun", "simctl", "boot", udid)
    run("/usr/bin/xcrun", "simctl", "bootstatus", udid, timeout=300)
    return udid


def delete_simulator():
    ours = listener.settings().get("simulator")
    if ours:
        run("/usr/bin/xcrun", "simctl", "delete", ours)


def show_simulator():
    developer = Path(run("/usr/bin/xcode-select", "-p").stdout.strip())
    # Xcode 27 shows simulators in Device Hub, earlier versions in Simulator.
    for app in (developer.parent / "Applications/DeviceHub.app", developer / "Applications/Simulator.app"):
        if app.exists():
            return run("/usr/bin/open", app)


def open_in_simulator(udid, app):
    for step in (("install", udid, app), ("privacy", udid, "grant", "microphone", bundle(None)),
                 ("launch", udid, bundle(None))):
        done = run("/usr/bin/xcrun", "simctl", *step, timeout=180)
        if done.returncode:
            raise Problem("The simulator refused to %s the app:\n        %s" % (step[0], last_lines(done)))


def key_from_simulator(udid):
    home = run("/usr/bin/xcrun", "simctl", "get_app_container", udid, bundle(None), "data").stdout.strip()
    file = Path(home) / KEY
    return file.read_text().strip() if home and file.is_file() else None


def pair(find_key, kind, patience=40):
    """The app makes its own key and never shows the private half. Copy the public half and let it in."""
    end = time.monotonic() + patience
    while time.monotonic() < end:
        key = find_key()
        if key:
            listener.allow(key, kind)
            return True
        time.sleep(2)
    return False
