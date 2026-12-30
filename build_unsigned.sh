#!/bin/bash
set -euo pipefail

# Builds an UNSIGNED patched IPA. No codesign -s anywhere; all existing
# signatures are removed so your own signer starts from a clean bundle.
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

OUT="build/ipa/Exodus-Custom-unsigned.ipa"
WORK="work_unsigned"
DYLIB="build/libExodusCustom.dylib"

mkdir -p build/ipa
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "SDK: $SDK  SRC: $SRC_M  IPA: $IPA"

xcrun -sdk iphoneos clang \
  -arch arm64 -isysroot "$SDK" -miphoneos-version-min=16.0 \
  -fobjc-arc -fvisibility=hidden -dynamiclib \
  -framework Foundation -framework UIKit -framework Security \
  -Wl,-undefined,dynamic_lookup \
  -o "$DYLIB" "$SRC_M"
codesign --remove-signature "$DYLIB" 2>/dev/null || true

python3 patch_ipa.py "$IPA" -o "$OUT" --dylib-file "$DYLIB"

rm -rf "$WORK"; mkdir -p "$WORK"
unzip -q -o "$OUT" -d "$WORK"
APP="$WORK/Payload/exodus.app"

find "$APP/Frameworks" -maxdepth 2 \( -name '*.dylib' -o -name '*.framework' \) -print0 \
  | while IFS= read -r -d '' item; do
      codesign --remove-signature "$item" 2>/dev/null || true
    done
codesign --remove-signature "$APP" 2>/dev/null || true

python3 inspect_macho.py "$APP/exodus" | grep -E 'cputype|cryptid|header end|libExodusCustom|asignpatch'

rm -f "$OUT"
(cd "$WORK" && zip -q -0 -r -y "$OUT" Payload)
echo "UNSIGNED IPA: $OUT"
ls -lh "$OUT"
