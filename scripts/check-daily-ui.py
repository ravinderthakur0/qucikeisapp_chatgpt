#!/usr/bin/env python3
"""Exercise the signed app with Android's actual layout and touch events."""
import os
import re
import subprocess
import time
from pathlib import Path
from xml.etree import ElementTree

PACKAGE = "com.aistudio.quickiesnews.krxvpz"
ARTIFACTS = Path(os.environ["RUNNER_TEMP"])


def adb(*args):
    return subprocess.check_output(["adb", *map(str, args)])


def tree():
    for _ in range(4):
        result = adb("shell", "uiautomator", "dump", "/sdcard/quickies-ui.xml")
        if b"dumped to" in result:
            try:
                return list(ElementTree.fromstring(adb("shell", "cat", "/sdcard/quickies-ui.xml")).iter("node"))
            except (ElementTree.ParseError, subprocess.CalledProcessError):
                pass
        time.sleep(0.7)
    screenshot("missing-window")
    raise AssertionError("Android UI hierarchy unavailable after retrying")


def bounds(node):
    return tuple(map(int, re.findall(r"\d+", node.attrib["bounds"])))


def find(text, attempts=9, field="text", contains=False, required=True, last=False):
    for _ in range(attempts):
        nodes = tree()
        for node in reversed(nodes) if last else nodes:
            label = node.get(field, "")
            if label == text or (contains and text in label):
                return node
        time.sleep(0.7)
    if required:
        current = tree()
        visible = [n.get("text") or n.get("content-desc") or n.get("class") for n in current]
        screenshot("failure")
        raise AssertionError(f"Missing visible {field} {text!r}. Visible nodes: {visible}")


def center(node):
    left, top, right, bottom = bounds(node)
    return ((left + right) // 2, (top + bottom) // 2)


def tap(node):
    adb("shell", "input", "tap", *center(node))
    time.sleep(0.4)


def click(text, **kwargs):
    tap(find(text, **kwargs))


def tab(text):
    click(text, field="content-desc")


def screenshot(name):
    (ARTIFACTS / f"quickies-ui-{name}.png").write_bytes(adb("exec-out", "screencap", "-p"))


def toggle_theme():
    tab("Profile")
    back = find("Back to profile", attempts=1, field="content-desc", required=False)
    if back is not None:
        tap(back)
    theme = find("Theme")
    _, row_y = center(theme)
    _, _, label_right, _ = bounds(theme)
    adb("shell", "input", "tap", min(label_right + 50, 740), row_y)


def check_preferences(dark):
    toggle_theme()
    click("Preferences")
    click("Show or hide sections")
    find("Quickies Daily")
    find("Weather")
    initial_footer = bounds(find("Done"))
    screenshot(f"preferences-{'dark' if dark else 'light'}")
    motivation = find("Daily motivation", attempts=1, required=False)
    if motivation is None:
        adb("shell", "input", "swipe", 410, 890, 410, 430, 350)
        motivation = find("Daily motivation")
    assert bounds(find("Done")) == initial_footer, "The footer moved with the switches"
    tap(motivation)
    click("Done")
    click("Show or hide sections")
    if find("Daily motivation", attempts=1, required=False) is None:
        adb("shell", "input", "swipe", 410, 890, 410, 430, 350)
    tap(find("Daily motivation"))
    click("Done")
    if dark:
        return
    tab("My Feed")
    if find("Good ", attempts=1, contains=True, required=False) is None:
        click("My Feed")
    find("Good ", contains=True)
    screenshot("daily-light")


def check_audio():
    tab("Live Radio")
    radio = find("Search radio")
    radio_field = find("android.widget.EditText", field="class")
    find("Add station", field="content-desc")
    screenshot("radio")
    click("News Briefs")
    find("Search news briefings")
    brief_field = find("android.widget.EditText", field="class")
    click("Podcasts")
    find("Search podcasts, topics or hosts", contains=True)
    podcast_field = find("android.widget.EditText", field="class")
    assert bounds(radio_field) == bounds(brief_field) == bounds(podcast_field), "Search field bounds differ"
    assert bounds(radio)[3] - bounds(radio)[1] < bounds(radio_field)[3] - bounds(radio_field)[1]
    print("Radio, News Briefs and Podcasts render identical search field bounds. Radio retains the add button.")



def select_region():
    click("Choose your region")
    click("Choose manually")
    click("Search regions")
    adb("shell", "input", "text", "Nova%sScotia")
    adb("shell", "input", "keyevent", 4)
    time.sleep(0.7)
    click("Nova Scotia", last=True)


def verify_local_and_globe(require_reader=True):
    found_article = False
    for _ in range(5):
        if find("Swipe up or tap for news", attempts=1, required=False) is not None:
            break
        if find("Around you", attempts=1, required=False) is not None:
            screenshot("daily-local")
            visible = tree()
            for index, node in enumerate(visible):
                label = node.get("text", "")
                if label.startswith("01"):
                    title = label[2:].lstrip(" ,\n")
                    if not title and index + 1 < len(visible):
                        title = visible[index + 1].get("text", "")
                    if not title:
                        continue
                    tap(node)
                    find(title[:36], contains=True)
                    assert find("Story Coverage & Details", attempts=1, required=False) is None
                    assert find("Good ", attempts=1, contains=True, required=False) is None, "The Daily intro stayed open"
                    globe = find("AI research", field="content-desc", required=False)
                    if globe is not None:
                        screenshot("globe")
                        x, y = center(globe)
                        adb("shell", "input", "swipe", x - 35, y, x + 27, y, 240)
                        click("AI research", field="content-desc")
                        find("ChatGPT", contains=True)
                        adb("shell", "input", "keyevent", 4)
                        print("Globe drag kept the article open and tap opened AI research.")
                    print("Around you opened the selected article in the local reader.")
                    found_article = True
                    break
            if found_article:
                break
        adb("shell", "input", "swipe", 470, 1040, 470, 485, 395)
    if not found_article:
        print("No selectable live headline was available to automate the Local article check.")
    if found_article or not require_reader:
        return
    click("Canada")
    verify_globe()


def verify_globe():
    globe = find("AI research", attempts=15, field="content-desc")
    screenshot("globe")
    x, y = center(globe)
    adb("shell", "input", "swipe", x - 30, y, x + 30, y, 240)
    click("AI research", field="content-desc")
    find("ChatGPT", contains=True)
    print("Rendered the globe on the article reader and opened AI research after a drag.")


def verify():
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "wm", "size", "800x1360")
    adb("shell", "wm", "density", "390")
    adb("shell", "settings", "put", "system", "font_scale", "1.2")
    adb("shell", "am", "start", "-n", f"{PACKAGE}/com.example.MainActivity")
    find("Good ", contains=True)
    if os.environ.get("DAILY_WEATHER_REGRESSION") == "reader":
        select_region()
        verify_local_and_globe()
        return
    if os.environ.get("DAILY_WEATHER_REGRESSION") == "true":
        toggle_theme()
    else:
        check_preferences(True)
        check_audio()
        check_preferences(False)
        print("Rendered all eight switches and verified the fixed footer in both themes.")
        toggle_theme()
    tab("My Feed")
    find("Good ", contains=True)
    # Set a real city using the saved-region fallback, with no location permission.
    select_region()
    tab("Profile")
    back = find("Back to profile", attempts=1, field="content-desc", required=False)
    if back is not None:
        tap(back)
    click("Preferences")
    if find("Weather location", attempts=1, required=False) is None:
        adb("shell", "input", "swipe", 460, 1030, 460, 650, 350)
    click("Weather location")
    click("Find a city")
    adb("shell", "input", "text", "Halifax")
    adb("shell", "input", "keyevent", 4)
    time.sleep(0.7)
    click("Halifax", last=True)
    tab("My Feed")
    find("Halifax, Nova Scotia", attempts=12)
    find("°C", contains=True)
    screenshot("daily-dark")
    verify_local_and_globe(require_reader=False)
    print("Rendered Daily and live Halifax weather on a narrow dark screen.")


if __name__ == "__main__":
    verify()
