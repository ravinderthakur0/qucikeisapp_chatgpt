#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/.local/share/quickies-android-sdk}}"
manager="$sdk/cmdline-tools/latest/bin/sdkmanager"
if [[ ! -x "$manager" ]]; then
  scratch="$(mktemp -d)"
  trap 'rm -rf -- "$scratch"' EXIT
  curl --fail --silent --show-error --location --retry 3 \
    https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip \
    --output "$scratch/android-tools.zip"
  printf '%s  %s\n' 004febf4fc1c08a429c3a8bb9811ce5b48c69652 "$scratch/android-tools.zip" | sha1sum --check
  unzip -q "$scratch/android-tools.zip" -d "$scratch"
  mkdir -p "$sdk/cmdline-tools"
  mv "$scratch/cmdline-tools" "$sdk/cmdline-tools/latest"
fi

"$manager" --sdk_root="$sdk" --licenses < <(yes) >/dev/null
if [[ "${1:-}" == signing ]]; then
  "$manager" --sdk_root="$sdk" 'build-tools;36.0.0'
  exit 0
fi
"$manager" --sdk_root="$sdk" 'platforms;android-36.1' 'build-tools;36.0.0'
if [[ ! -e "$root/local.properties" ]]; then
  printf 'sdk.dir=%s\n' "$sdk" > "$root/local.properties"
fi
