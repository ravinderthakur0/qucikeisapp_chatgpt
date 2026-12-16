#!/usr/bin/env bash
set -euo pipefail
pkg=com.aistudio.quickiesnews.krxvpz
apk=signed-candidate/Quickies.apk
prior="$RUNNER_TEMP/quickies-previous.apk"
baseline=quickies-admob-demo-10057
if [[ "$GITHUB_REF" == refs/heads/codex/quickies-android-briefing ]]; then
    baseline=quickies-final-test-10062
elif [[ "$GITHUB_REF" == refs/heads/codex/quickies-daily-ui ]]; then
    baseline=quickies-android-test-10076
fi
curl --silent --show-error --fail --location --retry 2 \
  "https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/$baseline/Quickies.apk" -o "$prior"
adb install "$prior"
adb shell am start -n "$pkg/com.example.MainActivity"
wait_for_text() {
    local expected=$1
    for ((check=0; check<15; check++)); do
        if adb shell uiautomator dump /sdcard/quickies-window.xml >/dev/null &&
            [[ "$(adb shell cat /sdcard/quickies-window.xml)" == *"$expected"* ]]; then return 0; fi
        sleep 4
    done
    adb shell cat /sdcard/quickies-window.xml | head -c 5000
    return 1
}
adb shell am force-stop "$pkg"
adb install -r "$apk"
adb shell am start -n "$pkg/com.example.MainActivity"
wait_for_text "Good "
adb exec-out screencap -p > "$RUNNER_TEMP/quickies-daily-android.png"
echo 'Upgrade installed and Quickies Daily appeared on the guest feed.'
link=$(python3 - <<'PY'
from base64 import urlsafe_b64encode
from hashlib import sha256
from urllib.parse import urlencode
url = "https://example.com/news"
id = urlsafe_b64encode(sha256(url.encode()).digest()).decode().rstrip("=")
print("https://quickies.online/article/" + id + "?" + urlencode(
    {"url": url, "title": "Quickies shared article check", "publisher": "Example"}))
PY
)
adb shell am force-stop "$pkg"
adb shell am start -W -a android.intent.action.VIEW -d "'$link'" -n "$pkg/com.example.MainActivity"
wait_for_text "Quickies shared article check"
link=${link/article+check/article+check+again}
adb shell am start -W -a android.intent.action.VIEW -d "'$link'" -n "$pkg/com.example.MainActivity"
wait_for_text "Quickies shared article check again"
echo 'Cold and warm article link routing passed.'

if [[ "$GITHUB_REF" == refs/heads/codex/quickies-daily-ui ]]; then
    DAILY_WEATHER_REGRESSION=reader python3 scripts/check-daily-ui.py
fi
