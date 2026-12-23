#!/usr/bin/env bash
set -euo pipefail
apk="${1:?Pass a signed APK}"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
bin="${BUILD_TOOLS:-$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)}"
report="$("$bin/apksigner" verify --verbose --min-sdk-version 23 --print-certs "$apk")"
for n in 1 2 3; do
  if ! grep -Eq "^Verified using v$n scheme .*: true$" <<<"$report"; then
    echo "ERROR: APK failed v$n signing scheme check:" >&2
    echo "$report" >&2
    exit 1
  fi
done
if ! grep -Fxiq "Number of signers: 1" <<<"$report" || grep -Fq "Signer #2" <<<"$report"; then
  echo "ERROR: expected exactly 1 signer:" >&2
  echo "$report" >&2
  exit 1
fi
if grep -Fiq "proof-of-rotation" <<<"$report"; then
  echo "ERROR: v3 signing rotation/lineage detected:" >&2
  echo "$report" >&2
  exit 1
fi
expected=66280b273e979dda66da5fa96d3d1db9f04fdf075cde35e85ff034a7e1cac1aa
if ! grep -Eiq "^(Signer #1|V3\.0 Signer:) certificate SHA-256 digest: $expected$" <<<"$report"; then
  echo "ERROR: unexpected signer certificate SHA-256:" >&2
  echo "$report" >&2
  exit 1
fi
props="$(dirname "$0")/../../church-tv-mod/logosbox_version.properties"
code="$(sed -n 's/^versionCode=//p' "$props")"
name="$(sed -n 's/^versionName=//p' "$props")"
if [[ -x "$bin/aapt" ]]; then
  info="$("$bin/aapt" dump badging "$apk")"
else
  info="$("$bin/aapt2" dump badging "$apk")"
fi
if ! grep -Fq "package: name='yonsei_church.yonsei.tv.mod' versionCode='$code' versionName='$name'" <<<"$info"; then
  echo "ERROR: unexpected package/version metadata (expected $name / $code):" >&2
  grep -m1 '^package:' <<<"$info" >&2 || true
  exit 1
fi
echo "Verified LogosOn $name ($code) with original signing certificate and v1/v2/v3"
