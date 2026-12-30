#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

SRC_M="ExodusPatch.m"
[[ -f "Sources/ExodusPatch.m" ]] && SRC_M="Sources/ExodusPatch.m"
IPA="Exodus_v26.12.26-AppAssassin_patched.ipa"
[[ -f "input/Exodus_v26.12.26-AppAssassin_patched.ipa" ]] && IPA="input/Exodus_v26.12.26-AppAssassin_patched.ipa"
if [[ ! -f "$IPA" ]] && compgen -G "ipa.part.*" >/dev/null; then
  cat ipa.part.[a-z] > "$IPA"
  echo "reassembled $IPA from chunks"
fi

OUT="build/ipa/Exodus-Custom.ipa"
WORK="work_resign"
DYLIB="build/libExodusCustom.dylib"
BUNDLE_ID="exodus-movement.exodus"

mkdir -p build/ipa
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "SDK: $SDK  SRC: $SRC_M  IPA: $IPA"

xcrun -sdk iphoneos clang \
  -arch arm64 -isysroot "$SDK" -miphoneos-version-min=16.0 \
  -fobjc-arc -fvisibility=hidden -dynamiclib \
  -framework Foundation -framework UIKit -framework Security \
  -Wl,-undefined,dynamic_lookup \
  -o "$DYLIB" "$SRC_M"
codesign -f -s - "$DYLIB"

python3 patch_ipa.py "$IPA" -o "$OUT" --dylib-file "$DYLIB"

rm -rf "$WORK"; mkdir -p "$WORK"
unzip -q -o "$OUT" -d "$WORK"
APP="$WORK/Payload/exodus.app"

find "$APP/Frameworks" -maxdepth 2 \( -name '*.dylib' -o -name '*.framework' \) -print0 \
  | while IFS= read -r -d '' item; do
      codesign -f -s - --generate-entitlement-der "$item"
    done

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
