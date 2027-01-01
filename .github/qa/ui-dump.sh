#!/usr/bin/env bash
# Usage: ui-dump.sh <remote_path_for_fallback> <local_path>
#
# Writes the current accessibility tree to <local_path>. Prefers the
# self-instrumented TreeDump helper (no waitForIdle, so it also works while
# video, audio or a recording timer is updating the screen every second).
# Falls back to `uiautomator dump` when the helper is not installed/built.
set -u

REMOTE="${1:?remote path}"
LOCAL="${2:?local path}"
PKG=com.church.recordmod.uitree
HELPER_XML=/sdcard/Android/data/com.church.recordmod.uitree/files/qadump.xml

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APK="$ROOT/ui-tree-dump.apk"

if [ ! -f "$APK" ]; then
  (
    export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
    timeout 180 bash "$ROOT/.github/qa/build-ui-helper.sh" "$APK"
  ) >> /tmp/ui-tree-dump-build.log 2>&1 || true
  if [ ! -f "$APK" ]; then
    echo "UI_DUMP_HELPER_BUILD_FAILED $(tail -c 400 /tmp/ui-tree-dump-build.log 2>/dev/null | tr '\n' ' ')" >&2
  fi
fi

if ! adb shell pm path "$PKG" 2>/dev/null | grep -q '^package:'; then
  if [ -f "$APK" ]; then
    adb install -r "$APK" >/dev/null 2>&1 || true
  fi
fi

USED_HELPER=0
if adb shell pm path "$PKG" 2>/dev/null | grep -q '^package:'; then
  for attempt in 1 2; do
    adb shell rm -f "$HELPER_XML" >/dev/null 2>&1 || true
    timeout 25 adb shell am instrument -w "$PKG/.TreeDump" > /tmp/uitree-am.out 2>&1 || true
    timeout 15 adb exec-out cat "$HELPER_XML" > /tmp/uitree-helper.xml 2>/dev/null || true
    if grep -q '<hierarchy' /tmp/uitree-helper.xml 2>/dev/null \
       && grep -q '<node' /tmp/uitree-helper.xml 2>/dev/null \
       && ! grep -q 'error="' /tmp/uitree-helper.xml 2>/dev/null; then
      cp /tmp/uitree-helper.xml "$LOCAL"
      USED_HELPER=1
      break
    fi
    echo "UI_DUMP_HELPER_RETRY attempt=$attempt am=$(tr '\n' ' ' < /tmp/uitree-am.out 2>/dev/null | tail -c 220) xml=$(head -c 160 /tmp/uitree-helper.xml 2>/dev/null | tr '\n' ' ')" >&2
    sleep 1
  done
fi

if [ "$USED_HELPER" -ne 1 ]; then
  adb shell rm -f "$REMOTE" >/dev/null 2>&1 || true
  timeout 25 adb shell uiautomator dump "$REMOTE" >/dev/null 2>&1 || true
  timeout 15 adb exec-out cat "$REMOTE" > /tmp/uitree-fallback.xml 2>/dev/null || true
  if grep -q '<hierarchy' /tmp/uitree-fallback.xml 2>/dev/null; then
    cp /tmp/uitree-fallback.xml "$LOCAL"
  else
    : > "$LOCAL"
  fi
fi

[ -s "$LOCAL" ]
