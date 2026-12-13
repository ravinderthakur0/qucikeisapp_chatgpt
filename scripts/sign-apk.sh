#!/usr/bin/env bash
set -euo pipefail
umask 077

: "${APK_KEYSTORE_B64:?Configure the APK_KEYSTORE_B64 repository secret}"
: "${APK_KEYSTORE_PASSWORD:?Configure the APK_KEYSTORE_PASSWORD repository secret}"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Set ANDROID_HOME}}"
signer="$sdk/build-tools/36.0.0/apksigner"
keystore="$(mktemp)"
trap 'rm -f -- "$keystore"' EXIT
printf '%s' "$APK_KEYSTORE_B64" | base64 --decode > "$keystore"
unset APK_KEYSTORE_B64

mkdir -p release-output
"$signer" sign --ks "$keystore" --ks-key-alias androiddebugkey \
  --ks-pass env:APK_KEYSTORE_PASSWORD --out release-output/Quickies.apk \
  release-input/app/build/outputs/apk/release/app-release-unsigned.apk
unset APK_KEYSTORE_PASSWORD

"$signer" verify --verbose --print-certs release-output/Quickies.apk > release-output/signature.txt
actual="$(awk '/^Signer #1 certificate SHA-256 digest:/ {print $NF}' release-output/signature.txt)"
expected="$(tr -d '[:space:]' < .github/apk-signing-certificate.sha256)"
test -n "$actual" && test "$actual" = "$expected"
"$sdk/build-tools/36.0.0/aapt2" dump badging release-output/Quickies.apk | sed -n '1p' > release-output/application.txt
grep -q "name='com.aistudio.quickiesnews.krxvpz'" release-output/application.txt

expected_build="$(( 10000 + GITHUB_RUN_NUMBER ))"
grep -Fq "versionCode='$expected_build'" release-output/application.txt

cp -R release-input/verification release-output/
(
  cd release-output
  sha256sum Quickies.apk > Quickies.apk.sha256
  zip -qr verification.zip verification signature.txt application.txt
)
