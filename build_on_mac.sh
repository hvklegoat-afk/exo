#!/bin/bash
set -euo pipefail

# Runs on a macOS GitHub Actions runner (Xcode 15+, arm64 SDK).
# Compiles the arm64 dylib, injects it into the decrypted Exodus IPA,
# ad-hoc signs every nested item and app bundle, and repacks.
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

IPA="input/Exodus_v26.12.26-AppAssassin_patched.ipa"
OUT="build/ipa/Exodus-Custom.ipa"
WORK="work_resign"
DYLIB="build/libExodusCustom.dylib"
BUNDLE_ID="exodus-movement.exodus"

mkdir -p build/ipa
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "SDK: $SDK"

# 1. arm64 injection dylib.
xcrun -sdk iphoneos clang \
  -arch arm64 -isysroot "$SDK" -miphoneos-version-min=16.0 \
  -fobjc-arc -fvisibility=hidden -dynamiclib \
  -framework Foundation -framework UIKit -framework Security \
  -Wl,-undefined,dynamic_lookup \
  -o "$DYLIB" Sources/ExodusPatch.m
codesign -f -s - "$DYLIB"

# 2. Strip old signature, add LC_LOAD_WEAK_DYLIB, embed our dylib.
python3 patch_ipa.py "$IPA" -o "$OUT" --dylib-file "$DYLIB"

# 3. Ad-hoc sign all nested code and the app bundle with original entitlements.
rm -rf "$WORK"; mkdir -p "$WORK"
unzip -q -o "$OUT" -d "$WORK"
APP="$WORK/Payload/exodus.app"

find "$APP/Frameworks" -maxdepth 2 \( -name '*.dylib' -o -name '*.framework' \) -print0 \
  | while IFS= read -r -d '' item; do
      codesign -f -s - --generate-entitlement-der "$item"
    done

# Fallback to minimal entitlements if codesign rejects a restricted capability.
if ! codesign -f -s - --entitlements entitlements.plist --generate-entitlement-der "$APP" 2>"$WORK/cs.err"; then
  echo "full entitlements rejected; using minimal set:" >&2
  cat "$WORK/cs.err" >&2
  cat > "$WORK/min.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>application-identifier</key>
    <string>VK5Q293EVL.${BUNDLE_ID}</string>
    <key>get-task-allow</key>
    <false/>
</dict>
</plist>
PLIST
  codesign -f -s - --entitlements "$WORK/min.plist" --generate-entitlement-der "$APP"
fi

codesign --verify --deep --strict "$APP"
python3 inspect_macho.py "$APP/exodus" | grep -E 'cputype|cryptid|header end|libExodusCustom|asignpatch'

rm -f "$OUT"
(cd "$WORK" && zip -q -0 -r -y "$OUT" Payload)
echo "FINAL: $OUT"
ls -lh "$OUT"
