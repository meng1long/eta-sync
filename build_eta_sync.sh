#!/bin/sh
set -e
APP=/data/local/tmp/eta/eta_sync_app
BUILD=$APP/build
OUT=$APP/out
LK=/data/local/tmp/eta/relaymodule/deps
JAVAC=/usr/lib/jvm/java-25-openjdk-arm64/bin/javac
JAVA=/usr/lib/jvm/java-25-openjdk-arm64/bin/java
AAPT2=/usr/bin/aapt2
ZIPALIGN=/usr/bin/zipalign
APKSIGNER=/usr/bin/apksigner

echo "[1/7] javac..."
rm -rf "$BUILD/classes"; mkdir -p "$BUILD/classes"
"$JAVAC" -source 8 -target 8 -encoding UTF-8 -cp "$LK/android.jar" \
  -d "$BUILD/classes" "$APP/src/io/github/etasync/MainActivity.java" 2>&1 | grep -v 'bootstrap class path\|^Note:' || true
ls -la "$BUILD/classes/io/github/etasync/"

echo "[2/7] D8..."
CLASS_FILES=$(find "$BUILD/classes" -name '*.class' | sort)
echo "$CLASS_FILES"
# shellcheck disable=SC2086
"$JAVA" -cp "$LK/r8.jar" com.android.tools.r8.D8 \
  --min-api 21 --lib "$LK/android.jar" --output "$BUILD" \
  $CLASS_FILES 2>&1 | tail -10
ls -la "$BUILD/classes.dex"

echo "[3/7] aapt2 link..."
mkdir -p "$BUILD/apk"
python3 -c "import zipfile; zipfile.ZipFile('$BUILD/apk/res.zip','w').close()"
"$AAPT2" link -I "$LK/android.jar" --manifest "$APP/AndroidManifest.xml" \
  -R "$BUILD/apk/res.zip" --min-sdk-version 21 --target-sdk-version 30 \
  -o "$BUILD/unsigned.apk"

echo "[4/7] add classes.dex (ZIP_STORED)..."
python3 - <<PY
import zipfile
src = '$BUILD/unsigned.apk'
with zipfile.ZipFile(src, 'a') as z:
    zi = zipfile.ZipInfo('classes.dex')
    zi.compress_type = zipfile.ZIP_STORED
    zi.external_attr = 0o644 << 16
    with open('$BUILD/classes.dex', 'rb') as f:
        z.writestr(zi, f.read())
with zipfile.ZipFile(src) as z:
    for i in z.infolist():
        print(' ', i.filename, i.file_size, i.compress_type)
PY

echo "[5/7] zipalign..."
"$ZIPALIGN" -f -p 4 "$BUILD/unsigned.apk" "$OUT/eta_sync_aligned.apk"

echo "[6/7] apksigner sign..."
cp "$OUT/eta_sync_aligned.apk" "$OUT/eta_sync.apk"
"$APKSIGNER" sign --ks /data/local/tmp/eta/eta-share/k.jks --ks-key-alias k \
  --ks-pass pass:123456 --key-pass pass:123456 \
  --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true \
  "$OUT/eta_sync.apk" 2>&1 | tail -10

echo "[7/7] verify..."
"$APKSIGNER" verify --verbose "$OUT/eta_sync.apk" 2>&1 | tail -25
ls -lh "$OUT/eta_sync.apk"
