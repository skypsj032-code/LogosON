#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
src=android/app/src/main/java/com/church/logosbox/logosbox_app
java com.sun.tools.javac.Main -source 17 -target 17 -d "$out" \
  "$src"/{CaptureJournal,SharedSegments,LiveAudioPlaylist,CapturePlan,PlaybackWindow,MediaPolicy,LiveRecordingPlaylist}.java test/live_storage_probe.java
java com.sun.tools.javac.Main -source 17 -target 17 -d "$out" "$src"/AdtsFrames.java test/adts_skip_probe.java
java -ea -cp "$out" com.church.logosbox.logosbox_app.AdtsSkipProbe
java -ea -cp "$out" com.church.logosbox.logosbox_app.LiveStorageProbe
java com.sun.tools.javac.Main -source 17 -target 17 -d "$out" "$src"/WorshipLabel.java test/worship_label_probe.java
java -ea -cp "$out" com.church.logosbox.logosbox_app.WorshipLabelProbe
python3 -m unittest tool/test_update_manifest.py
if [[ "${1:-}" == --java-only ]]; then exit 0; fi
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64 --build-name "$(sed -n 's/^versionName=//p' ../church-tv-mod/logosbox_version.properties)" --build-number "$(sed -n 's/^versionCode=//p' ../church-tv-mod/logosbox_version.properties)"
if [[ -n "${LOGOSBOX_KEYSTORE_PATH:-}" ]]; then
  bash tool/verify_release.sh build/app/outputs/flutter-apk/app-release.apk
fi
