#!/usr/bin/env bash
set -euo pipefail
umask 077

: "${PLAY_UPLOAD_KEYSTORE_B64:?Configure the dedicated Play upload keystore secret}"
: "${PLAY_UPLOAD_KEYSTORE_PASSWORD:?Configure the dedicated Play upload keystore password}"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
keystore="$scratch/play-upload.p12"
printf '%s' "$PLAY_UPLOAD_KEYSTORE_B64" | base64 --decode > "$keystore"
unset PLAY_UPLOAD_KEYSTORE_B64
keytool -exportcert -alias upload -keystore "$keystore" -storetype PKCS12 \
  -storepass:env PLAY_UPLOAD_KEYSTORE_PASSWORD -file "$scratch/local.der" >/dev/null
python3 - "$root/.github/play-upload-certificate.pem" "$scratch/pinned.der" <<'PY_CERT'
import ssl, sys
from pathlib import Path
Path(sys.argv[2]).write_bytes(ssl.PEM_cert_to_DER_cert(Path(sys.argv[1]).read_text()))
PY_CERT
test "$(md5sum "$scratch/local.der" | cut -d ' ' -f 1)" = 18dbfa84110f496194a29eb151cbd494
test "$(sha1sum "$scratch/local.der" | cut -d ' ' -f 1)" = ac59d9237bb7a6669dd06d11ac4330b7e6406f39
cmp -s "$scratch/local.der" "$scratch/pinned.der" || {
  echo 'Play upload keystore certificate does not match the pinned public certificate.' >&2
  exit 1
}
# Exporting a certificate can also succeed for a public-only entry.
keytool -J-Duser.language=en -J-Duser.country=US -list -v -alias upload -keystore "$keystore" \
  -storetype PKCS12 -storepass:env PLAY_UPLOAD_KEYSTORE_PASSWORD > "$scratch/key-info"
grep -q '^Entry type: PrivateKeyEntry$' "$scratch/key-info"
expected="$(sha256sum "$scratch/local.der" | cut -d ' ' -f 1)"
printf 'Verified Play upload private-key entry and pinned public SHA-256 %s\n' "$expected"
if [[ $# -eq 0 ]]; then
  exit 0
fi

[[ $# -eq 2 && -s "$1" && ! -e "$2" ]]
approved="${APPROVED_PLAY_UPLOAD_SHA256:-}"
approved="${approved//:/}"
[[ "${approved,,}" == "$expected" ]] || {
  echo 'The approved Play Console upload fingerprint must match the pinned public certificate.' >&2
  exit 1
}

jarsigner -keystore "$keystore" -storetype PKCS12 -storepass:env PLAY_UPLOAD_KEYSTORE_PASSWORD \
  -signedjar "$scratch/Quickies.aab" "$1" upload
jarsigner -verify "$scratch/Quickies.aab"
keytool -printcert -rfc -jarfile "$scratch/Quickies.aab" > "$scratch/signers"
sed -n '/-----BEGIN CERTIFICATE-----/,/-----END CERTIFICATE-----/p' "$scratch/signers" > "$scratch/bundle.pem"
python3 - "$scratch/bundle.pem" "$scratch/pinned.der" <<'PY_CERT'
import ssl, sys
from pathlib import Path
assert ssl.PEM_cert_to_DER_cert(Path(sys.argv[1]).read_text()) == Path(sys.argv[2]).read_bytes()
PY_CERT
install -m 600 "$scratch/Quickies.aab" "$2"
