import pathlib
import re
import subprocess
import time
import xml.etree.ElementTree as ET

package = "com.aistudio.quickiesnews.krxvpz"
output = pathlib.Path("ui-output")
output.mkdir(exist_ok=True)


def adb(*args):
    return subprocess.check_output(["adb", *args], timeout=25)


def find(label, click=False, timeout=50):
    label = label.replace("’", "'")
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            adb("shell", "uiautomator", "dump", "/sdcard/quickies-ui.xml")
            xml = adb("shell", "cat", "/sdcard/quickies-ui.xml")
            (output / "last-screen.xml").write_bytes(xml)
            nodes = ET.fromstring(xml)
            for node in nodes.iter("node"):
                values = [node.get(field, "").replace("’", "'") for field in ("text", "content-desc", "resource-id")]
                if label in values or label in values[0].split("\n"):
                    if click:
                        x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
                        adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
                    print(("Selected " if click else "Verified ") + label, flush=True)
                    return
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError, ET.ParseError):
            pass
        time.sleep(.4)
    raise AssertionError(f"Cannot find {label!r}")


def screenshot(name):
    (output / (name + ".png")).write_bytes(adb("exec-out", "screencap", "-p"))


def launch():
    adb("shell", "am", "start", "-W", "-n", f"{package}/com.example.MainActivity")
    find("Profile")


def back():
    adb("shell", "input", "keyevent", "4")


try:
    print(adb("install", "previous/Quickies.apk").decode())
    launch()
    adb("shell", "am", "force-stop", package)
    print(adb("install", "-r", "current/Quickies.apk").decode())
    launch()
    find("Profile", True)
    find("Refresh feed")
    print(adb("uninstall", package).decode())
    print(adb("install", "current/Quickies.apk").decode())
    launch()
    find("Local", True)
    find("Use my location")
    find("Use my location", True)
    find("Don’t allow", True)
    find("Choose your region")
    screenshot("03-region-picker")
    find("Manitoba", True)
    find("🌾 Manitoba")
    adb("shell", "am", "force-stop", package)
    launch()
    find("🌾 Manitoba")
    find("Profile", True)
    find("Guest reader")
    find("Theme")
    find("Refresh feed")
    screenshot("01-profile")
    find("Preferences", True)
    find("Local news region")
    find("Manitoba, Canada")
    find("Manage feed categories")
    screenshot("04-preferences")
    find("Research instructions", True)
    find("Managed by Quickies", True)
    screenshot("05-research-instructions")
    back()
    find("Manage feed categories", True)
    find("Feed categories")
    screenshot("06-feed-categories")
    back()
    find("Developer diagnostics", True)
    find("RSS & Application")
    screenshot("07-diagnostics")
    back()
    back()
    find("About Quickies", True)
    find("Radio providers")
    screenshot("08-about")
    back()
    find("Refresh feed", True)
    time.sleep(.7)
    screenshot("02-refresh-feed")
    find("Live Radio", True)
    find("All")
    find("News", True)
    screenshot("09-radio")
finally:
    screenshot("last-screen")
    (output / "android.log").write_bytes(adb("logcat", "-d", "-s", "AndroidRuntime:E"))
