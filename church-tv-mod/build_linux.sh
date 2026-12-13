#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "$0")" && pwd)"
BASE="$PWD/work"
mkdir -p "$BASE"
BASE="$(cd "$BASE" && pwd)"
APP="$BASE/original.apk"
APKTOOL="$BASE/apktool.jar"
DECODE="$BASE/decoded"
OUT="$BASE/church_tv_mod_pip_background_recording.apk"
EXPECTED_APK="75717f9d41fa9aaaa67c801d0a05756998dea7b48f386270d519bb0beaede2ea"
EXPECTED_APKTOOL="dbf930b076c6b9be08d57c449cacefc3bdd6b71ebd59b3066fc0e1f5b14f9423"
echo "$EXPECTED_APK  $APP" | sha256sum -c -
echo "$EXPECTED_APKTOOL  $APKTOOL" | sha256sum -c -
java -jar "$APKTOOL" d -f -o "$DECODE" "$APP"
python3 "$ROOT/patch.py" "$DECODE"
if [[ -x "$BASE/iconenv/bin/python" ]]; then
  "$BASE/iconenv/bin/python" "$ROOT/render_icons.py" "$DECODE"
else
  python3 "$ROOT/render_icons.py" "$DECODE"
fi
SDK="$ANDROID_HOME"
if [[ ! -d "$SDK/build-tools" ]]; then echo "SDK missing at $SDK" >&2;exit 1;fi
BUILD_TOOLS="$(find "$SDK/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)"
ANDROID_JAR="$(find "$SDK/platforms" -name android.jar | sort -V | tail -n 1)"
[[ -f "$ANDROID_JAR" ]] || { echo 'android.jar not found' >&2; exit 1; }
if [[ -n "${GRADLE:-}" ]]; then
  "$GRADLE" -p "$ROOT/wear" copyPhoneWearLibraries
else
  "$ROOT/wear/gradlew" -p "$ROOT/wear" copyPhoneWearLibraries
fi
WEAR_LIBS="$ROOT/wear/build/phone-wear-libraries"
WEAR_JAR="$BASE/phone-wear.jar"
WEAR_SYMBOLS="$BASE/wear-resource-java"
cp -R "$ROOT/android-res/." "$DECODE/res/"
python3 "$ROOT/wear/phone-deps.py" stage "$WEAR_LIBS" "$DECODE" "$WEAR_JAR"
java -jar "$APKTOOL" b "$DECODE" -o "$BASE/unsigned.apk"
python3 "$ROOT/wear/phone-deps.py" symbols "$WEAR_LIBS" "$BASE/unsigned.apk" "$ANDROID_JAR" "$BUILD_TOOLS/aapt2" "$WEAR_SYMBOLS" "$DECODE"
mkdir -p "$BASE/classes" "$BASE/dex"
find "$ROOT/src" "$ROOT/wear/src/shared/java" "$WEAR_SYMBOLS" -name '*.java' -print0 |
  xargs -0 javac -source 8 -target 8 -encoding UTF-8 -cp "$ANDROID_JAR:$WEAR_JAR" -d "$BASE/classes"
jar cf "$BASE/classes.jar" -C "$BASE/classes" .
"$BUILD_TOOLS/d8" --min-api 21 --lib "$ANDROID_JAR" --output "$BASE/dex" "$BASE/classes.jar" "$WEAR_JAR"
test -s "$BASE/dex/classes.dex"
# Mod code + libraries (Media3, Wear) can exceed one dex: ship dex/classes.dex, classes2.dex, ... as classes2.dex, classes3.dex, ...
rm -f "$BASE"/classes[0-9]*.dex
n=2
while IFS= read -r dex; do cp "$dex" "$BASE/classes$n.dex"; n=$((n+1)); done < <(find "$BASE/dex" -maxdepth 1 -name 'classes*.dex' | sort -V)
zip -d "$BASE/unsigned.apk" 'META-INF/*' || true
zip -j "$BASE/unsigned.apk" "$BASE"/classes[0-9]*.dex
"$BUILD_TOOLS/zipalign" -f -p 4 "$BASE/unsigned.apk" "$BASE/aligned.apk"
KEYSTORE="$BASE/church-mod-signing.jks"
if [[ ! -f "$KEYSTORE" ]];then
  keytool -genkeypair -noprompt -keystore "$KEYSTORE" -storepass 'changeit-recmod' -keypass 'changeit-recmod' -alias recmod -keyalg RSA -keysize 3072 -validity 10950 -dname 'CN=Local Church App Mod, OU=Personal Use, O=User, C=KR'
fi
"$BUILD_TOOLS/apksigner" sign --ks "$KEYSTORE" --ks-key-alias recmod --ks-pass 'pass:changeit-recmod' --key-pass 'pass:changeit-recmod' --out "$OUT" "$BASE/aligned.apk"
"$BUILD_TOOLS/apksigner" verify --verbose --print-certs "$OUT"
[[ -f "$OUT" ]] || exit 1
ls -l "$OUT"
echo "APK_READY=$OUT"
