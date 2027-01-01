#!/usr/bin/env bash
# Builds the tiny self-instrumented UI tree dump helper APK used by the
# emulator QA scripts. Output defaults to <repo>/ui-tree-dump.apk.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/ui-tree-dump.apk}"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"

JAVAC="$(command -v javac 2>/dev/null || true)"
if [ -z "$JAVAC" ]; then
  for d in "${JAVA_HOME_17_X64:-}" "${JAVA_HOME:-}" /usr/lib/jvm/* /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/*; do
    if [ -n "$d" ] && [ -x "$d/bin/javac" ]; then JAVAC="$d/bin/javac"; break; fi
  done
fi
[ -n "$JAVAC" ] || { echo "javac not found" >&2; exit 1; }
PATH="$(dirname "$JAVAC"):$PATH"
export PATH

find_tools() {
  BT="$(find "$SDK/build-tools" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -n 1)"
  AJ="$(find "$SDK/platforms" -name android.jar 2>/dev/null | sort -V | tail -n 1)"
}

find_tools
if [ -z "${BT:-}" ] || [ -z "${AJ:-}" ]; then
  yes | "$SDK/cmdline-tools/latest/bin/sdkmanager" --licenses >/dev/null 2>&1 || true
  "$SDK/cmdline-tools/latest/bin/sdkmanager" "platforms;android-35" "build-tools;35.0.0" >/dev/null
  find_tools
fi
[ -n "$BT" ] && [ -d "$BT" ] || { echo "Android build-tools not found under $SDK" >&2; exit 1; }
[ -n "$AJ" ] && [ -f "$AJ" ] || { echo "android.jar not found under $SDK" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/src/com/church/recordmod/uitree" "$WORK/classes" "$WORK/dex" "$WORK/res"

cp "$ROOT/.github/qa/uitree/TreeDump.java" "$WORK/src/com/church/recordmod/uitree/TreeDump.java"
cp "$ROOT/.github/qa/uitree/AndroidManifest.xml" "$WORK/AndroidManifest.xml"
cp -R "$ROOT/.github/qa/uitree/res/." "$WORK/res/"

javac -source 8 -target 8 -encoding UTF-8 -cp "$AJ" -d "$WORK/classes" \
  "$WORK/src/com/church/recordmod/uitree/TreeDump.java"
jar cf "$WORK/classes.jar" -C "$WORK/classes" .
"$BT/d8" --min-api 21 --lib "$AJ" --output "$WORK/dex" "$WORK/classes.jar"
test -s "$WORK/dex/classes.dex"

"$BT/aapt2" compile --dir "$WORK/res" -o "$WORK/res.zip"
"$BT/aapt2" link -o "$WORK/unsigned.apk" -I "$AJ" \
  --manifest "$WORK/AndroidManifest.xml" -R "$WORK/res.zip" --auto-add-overlay
python3 - "$WORK/unsigned.apk" "$WORK/dex/classes.dex" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], 'a') as apk:
    apk.write(sys.argv[2], 'classes.dex')
PY
"$BT/zipalign" -f -p 4 "$WORK/unsigned.apk" "$WORK/aligned.apk"
keytool -genkeypair -noprompt -keystore "$WORK/qa.jks" -storepass qapass123 \
  -keypass qapass123 -alias qa -keyalg RSA -keysize 2048 -validity 3650 \
  -dname 'CN=LogosON QA, OU=QA, O=QA, C=KR' >/dev/null 2>&1
"$BT/apksigner" sign --ks "$WORK/qa.jks" --ks-key-alias qa \
  --ks-pass pass:qapass123 --key-pass pass:qapass123 --out "$OUT" "$WORK/aligned.apk"
"$BT/apksigner" verify "$OUT"
ls -l "$OUT"
