# Elevate in-app updates

## How it works

1. The phone calls `GET /app/version` on your API host.
2. If `versionCode` is higher than the installed build, Elevate offers Download.
3. The APK is fetched from `url` (usually `/app/download/elevate-X.Y.Z.apk`), verified with `sha256`, then installed over the existing app (same `applicationId` + signing key).

## Publish a new build

```bash
cd app
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols

# Prefer the arm64 APK for modern phones.
# This deletes any previous APK in server/releases/ and keeps only the new one.
../scripts/publish-apk.sh \
  build/app/outputs/flutter-apk/app-arm64-v8a-release.apk

# Ship via git (APK is tracked — one file at a time)
git add server/releases/
git commit -m "Release Elevate $(grep '^version:' pubspec.yaml | awk '{print $2}')"
git push

# On the VPS:
#   cd ~/pesa_tracker && git pull && pm2 restart pesa-api
```

Bump `version:` in `app/pubspec.yaml` (e.g. `1.1.3+13`) before every store/OTA release. `versionCode` after `+` must always increase.

## Manifest fields (`server/releases/version.json`)

| Field | Meaning |
| --- | --- |
| `version` | Display name (`1.1.3`) |
| `versionCode` | Integer compared by the app |
| `url` | Absolute download URL |
| `sha256` | Hex digest of the APK |
| `size` | Bytes (optional) |
| `notes` | Shown in the update dialog |

## Endpoints

- `GET /app/version` → JSON above
- `GET /app/download/<file>.apk` → APK bytes
- `GET /health` → includes `appVersion` / `appVersionCode` when published
