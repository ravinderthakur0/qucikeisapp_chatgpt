import re
import json
import subprocess
import time
from pathlib import Path
from xml.etree import ElementTree as XML

PACKAGE = "com.aistudio.quickiesnews.krxvpz"


def adb(*args):
    return subprocess.check_output(["adb", *args], text=True, timeout=35)


def wait(check, description, timeout=35):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = check()
        if value is not None and value is not False:
            return value
        time.sleep(0.5)
    labels = [node.get("text") or node.get("content-desc") for node in nodes()]
    print("Visible accessibility labels:", [label for label in labels if label], flush=True)
    print(adb("logcat", "-d", "-t", "100", "-s", "AndroidRuntime:E", "RadioPlaybackService:W", "MediaPlayerNative:V", "MediaHTTPConnection:V", "AudioFlinger:W"))
    raise RuntimeError("Timed out waiting for " + description)


def launch():
    adb("shell", "settings", "put", "global", "hide_error_dialogs", "1")
    adb("shell", "am", "force-stop", "com.google.android.apps.nexuslauncher")
    adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
    adb("shell", "wm", "dismiss-keyguard")
    result = adb("shell", "am", "start", "-W", "-n", PACKAGE + "/com.example.MainActivity")
    print(result.strip(), flush=True)
    wait(lambda: PACKAGE in adb("shell", "dumpsys", "activity", "activities"), "activity launched", 20)


def nodes():
    try:
        adb("shell", "uiautomator", "dump", "/sdcard/quickies-smoke.xml")
        return list(XML.fromstring(adb("shell", "cat", "/sdcard/quickies-smoke.xml")).iter("node"))
    except (subprocess.SubprocessError, XML.ParseError):
        return []



def find(label):
    for node in nodes():
        if label.casefold() in (node.get("text", "").casefold(), node.get("content-desc", "").casefold()):
            return node
    return None


def tap(label, timeout=35):
    node = wait(lambda: find(label), label, timeout)
    coordinates = list(map(int, re.findall(r"\d+", node.get("bounds", ""))))
    assert len(coordinates) == 4, (label, coordinates)
    x1, y1, x2, y2 = coordinates
    adb("shell", "input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))
    print("Tapped", label, flush=True)


def media_state(number):
    session = adb("shell", "dumpsys", "media_session")
    blocks = re.split(r"\n\s+Session #", session)
    for block in blocks:
        start = block.find("Quickies audio")
        if start < 0:
            continue
        details = block[start:start + 3200]
        if re.search(r"state=PlaybackState \{state=(?:[A-Z_]+\()?" + str(number) + r"\)?[, ]", details):
            return details
    return None


def media_command(command, number):
    adb("shell", "cmd", "media_session", "dispatch", command)
    wait(lambda: media_state(number), "MediaSession " + command)


def search(text):
    adb("shell", "input", "text", text.replace(" ", "%s"))
    adb("shell", "input", "keyevent", "KEYCODE_BACK")


assert "Success" in adb("install", str(Path("previous/Quickies.apk")))
adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")
adb("root")
adb("wait-for-device")
appdir = "/data/user/0/" + PACKAGE
owner = adb("shell", "stat", "-c", "%u:%g", appdir).strip()
assert re.fullmatch(r"\d+:\d+", owner), owner
prefs = XML.Element("map")
XML.SubElement(prefs, "string", name="manual_radio_stations").text = json.dumps([{
    "id": "manual_emulator_fixture",
    "name": "Fixture",
    "url": "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3",
    "country": "",
}])
XML.SubElement(XML.SubElement(prefs, "set", name="manual_radio_favorites"), "string").text = "manual_emulator_fixture"
XML.ElementTree(prefs).write("emulator-preferences.xml", encoding="utf-8", xml_declaration=True)
adb("shell", "mkdir", "-p", appdir + "/shared_prefs")
adb("push", "emulator-preferences.xml", appdir + "/shared_prefs/quickies_beta.xml")
adb("shell", "chown", "-R", owner, appdir + "/shared_prefs")
adb("shell", "restorecon", "-R", appdir + "/shared_prefs")
launch()
tap("Live Radio")
tap("Favourites")
wait(lambda: find("Remove Fixture from favourites"), "radio favourite in previous version")
adb("shell", "am", "force-stop", PACKAGE)
print("Previous APK loaded a station favourite", flush=True)

assert "Success" in adb("install", "-r", str(Path("current/Quickies.apk")))
launch()
tap("Live Radio")
wait(lambda: find("News Briefs"), "audio section buttons")
tap("Favourites")
wait(lambda: find("Remove Fixture from favourites"), "existing radio favourite after upgrade")
tap("Play Fixture", 40)
wait(lambda: media_state(3), "playing radio", 65)
print("Android MediaSession reports a playing radio station", flush=True)
media_command("pause", 2)
media_command("play", 3)
tap("Podcasts")
wait(lambda: media_state(3), "radio still playing in Podcasts")
adb("shell", "input", "keyevent", "KEYCODE_SLEEP")
wait(lambda: media_state(3), "screen-off playback")
media_command("pause", 2)
media_command("play", 3)
adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
adb("shell", "wm", "dismiss-keyguard")
print("Upgrade, native play/pause, radio playback, audio tab navigation and screen-off playback verified")

tap("News Briefs")
tap("Play Latest News")
wait(lambda: (media_state(3) or "").find("Daily Tech") >= 0, "latest bulletin queue playing", 75)
media_command("pause", 2)
media_command("play", 3)
print("Play Latest News opened a live publisher bulletin and responds to MediaSession controls")

tap("Podcasts")
tap("NASA’s Curious Universe", 65)
tap("Play episode", 55)
wait(lambda: media_state(3), "podcast playback", 65)
def position():
    match = re.search(r"position=(\d+)", media_state(3) or "")
    return int(match.group(1)) if match else None

before = position()
adb("shell", "cmd", "media_session", "dispatch", "fast-forward")
if before is not None and before < 15_000:
    wait(lambda: (position() or 0) >= before + 20_000, "podcast position after native seek")
print("Podcast episode discovery, playback and native seek command verified")
