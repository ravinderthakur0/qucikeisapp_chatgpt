import re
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
    print(adb("logcat", "-d", "-t", "100", "-s", "AndroidRuntime:E", "RadioPlaybackService:W"))
    raise RuntimeError("Timed out waiting for " + description)


def launch():
    adb("shell", "am", "start", "-n", PACKAGE + "/com.example.MainActivity")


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
launch()
tap("Live Radio")
tap("Add station")
tap("Station name")
adb("shell", "input", "text", "Quickies%sSmoke%sStation")
tap("HTTPS stream or playlist URL")
adb("shell", "input", "text", "https://stream.radioparadise.com/aac-128")
adb("shell", "input", "keyevent", "KEYCODE_BACK")
tap("Verify and save")
tap("Add Quickies Smoke Station to favourites", 40)
adb("shell", "am", "force-stop", PACKAGE)

assert "Success" in adb("install", "-r", str(Path("current/Quickies.apk")))
launch()
tap("Live Radio")
wait(lambda: find("News Briefs"), "audio section buttons")
tap("Favourites")
wait(lambda: find("Remove Quickies Smoke Station from favourites"), "existing radio favourite after upgrade")
tap("Play Quickies Smoke Station", 40)
wait(lambda: media_state(3), "playing radio", 65)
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
adb("shell", "cmd", "media_session", "dispatch", "fast-forward")
wait(lambda: media_state(3), "podcast remains playing after seek")
print("Podcast episode discovery, playback and native seek command verified")
