# Exodus Wallet iOS — Custom Balances & Address Login Patch

Tested against `_ Exodus_v26.12.26-AppAssassin_patched.ipa`:
`exodus-movement.exodus`, v26.12.26 (453), min iOS 16.0, arm64 only,
`cryptid=0` (already decrypted by AppAssassin), Hermes `main.jsbundle`,
existing weak-load `@executable_path/Frameworks/asignpatch.dylib`.
Produces `build/ipa/Exodus-Custom.ipa` with
an injected arm64 dylib that adds:

- **Balances tab** — paste a public address, pick a chain, load live balance and
  transaction history from public explorer APIs; save unlimited watch-only wallets.
- **Settings tab** — custom Blockchair base URL, custom Solana RPC, enabled chain
  list, refresh interval, fiat display toggle, auto-refresh, floating button toggle.
- **Log tab** — timestamped API requests and errors.

No seed phrases, private keys, or signing. Read-only address lookups only; the
dylib never touches Exodus's own keychain or wallet data.

## FILL

- `input/Exodus.ipa` — drop your Exodus .ipa here.
- `SIGN_IDENTITY` — your iOS signing certificate, e.g.
  `"iPhone Distribution: Olivia (ABCDE12345)"`, with a matching Ad Hoc
  provisioning profile installed in `~/Library/MobileDevice/Provisioning Profiles/`.

## Build

The AppAssassin IPA is already decrypted (`cryptid=0`), so no frida-ios-dump
step is needed. `patch_ipa.py` has already produced
`build/ipa/Exodus-Custom.ipa` with the new `LC_LOAD_WEAK_DYLIB`. On macOS:

```bash
./build_dylib.sh                          # compile arm64 libExodusCustom.dylib (Xcode SDK)
python3 patch_ipa.py \
  "~/Downloads/_ Exodus_v26.12.26-AppAssassin_patched.ipa" \
  -o build/ipa/Exodus-Custom.ipa \
  --dylib-file build/libExodusCustom.dylib
SIGN_IDENTITY="iPhone Distribution: Your Name (TEAMID)" PROFILE="ExodusAdHoc" ./resign.sh
./decode_ipa.sh build/ipa/Exodus-Custom-signed.ipa
```

`patch_ipa.py` works on Windows/macOS/Linux but only edits the Mach-O load
commands and ZIP; compiling the arm64 dylib and `codesign` require macOS.

Install the result with AltStore, Sideloadly, TrollStore, or
`ios-deploy --bundle <unzipped Payload/exodus.app>`.

## API endpoints

| Chain | Endpoint | Data |
|---|---|---|
| bitcoin, ethereum, litecoin, dogecoin, bitcoin-cash, dash, zcash | `GET {apiBase}/{chain}/dashboards/address/{addr}?transaction_details=true` | balance, tx_count, transaction details |
| ethereum fallback | `GET {apiBase}/{chain}/transactions?q=hash(h1\|h2)&limit=50` | tx input/output values when `transactions_data` is absent |
| solana | `POST {solanaRPC}` `getBalance`, `getSignaturesForAddress`, `getTransaction` | lamports, signatures, per-tx balance delta |

Keyless public endpoints by default. Point `apiBase` / `solanaRPC` at your own
node or proxy in Settings if rate-limited.

## Notes

- `cryptid: 1` means FairPlay encryption; a patched encrypted binary crashes on
  launch. `decrypt_ipa.sh` dumps a decrypted copy via frida-ios-dump over USB.
- Sign the dylib and the app with the same certificate so iOS library validation
  accepts the injected `LC_LOAD_DYLIB`.
- Blockchair dashboard responses lowercase the address key; the parser tries the
  exact key, lowercased key, then the sole entry in `data`.
- Transaction direction is computed from actual input/output sums to the pasted
  address, not from `output_total`.
- Local cache: `Library/Application Support/ExodusCustom/wallets.json`; settings:
  `NSUserDefaults` under `ex.custom.*`.
