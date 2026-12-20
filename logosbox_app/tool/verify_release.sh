#!/usr/bin/env bash
set -euo pipefail
apk="${1:?Pass a signed APK}"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
bin="${BUILD_TOOLS:-$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)}"
report="$("$bin/apksigner" verify --verbose --print-certs "$apk")"
for n in 1 2 3; do
  grep -Eq "^Verified using v$n scheme .*: true$" <<<"$report"
done
expected=66280b273e979dda66da5fa96d3d1db9f04fdf075cde35e85ff034a7e1cac1aa
grep -Fxiq "Signer #1 certificate SHA-256 digest: $expected" <<<"$report"
props="$(dirname "$0")/../../church-tv-mod/logosbox_version.properties"
code="$(sed -n 's/^versionCode=//p' "$props")"
name="$(sed -n 's/^versionName=//p' "$props")"
info="$("$bin/aapt" dump badging "$apk")"
grep -Fq "package: name='yonsei_church.yonsei.tv.mod' versionCode='$code' versionName='$name'" <<<"$info"
echo "Verified LogosOn $name ($code) with original signing certificate and v1/v2/v3"
