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
fi

if ! adb shell pm path "$PKG" 2>/dev/null | grep -q '^package:'; then
  if [ -f "$APK" ]; then
    adb install -r "$APK" >/dev/null 2>&1 || true
  fi
fi

USED_HELPER=0
if adb shell pm path "$PKG" 2>/dev/null | grep -q '^package:'; then
  adb shell rm -f "$HELPER_XML" >/dev/null 2>&1 || true
  timeout 25 adb shell am instrument -w "$PKG/.TreeDump" >/dev/null 2>&1 || true
  timeout 15 adb exec-out cat "$HELPER_XML" > "$LOCAL" 2>/dev/null || true
  if [ -s "$LOCAL" ] && grep -q '<hierarchy' "$LOCAL"; then
    USED_HELPER=1
  fi
fi

if [ "$USED_HELPER" -ne 1 ]; then
  adb shell rm -f "$REMOTE" >/dev/null 2>&1 || true
  timeout 25 adb shell uiautomator dump "$REMOTE" >/dev/null 2>&1 || true
  timeout 15 adb exec-out cat "$REMOTE" > "$LOCAL" 2>/dev/null || true
fi

[ -s "$LOCAL" ]
