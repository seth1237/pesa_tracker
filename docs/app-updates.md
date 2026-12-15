# Elevate in-app updates

## How it works

1. The phone calls `GET /app/version` on your API host.
2. If `versionCode` is higher than the installed build, Elevate offers Download.
3. The APK is fetched from `url` (usually `/app/download/elevate-X.Y.Z.apk`), verified with `sha256`, then installed over the existing app (same `applicationId` + signing key).

## Publish a new build

```bash
cd app
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols

# Prefer the arm64 APK for modern phones
../scripts/publish-apk.sh \
  build/app/outputs/flutter-apk/app-arm64-v8a-release.apk

# Deploy server/releases/ to the VPS and reload PM2
```

Bump `version:` in `app/pubspec.yaml` (e.g. `1.1.3+13`) before every store/OTA release. `versionCode` after `+` must always increase.

## Manifest fields (`server/releases/version.json`)

| Field | Meaning |
| --- | --- |
| `version` | Display name (`1.1.2`) |
| `versionCode` | Integer compared by the app |
| `url` | Absolute download URL |
| `sha256` | Hex digest of the APK |
| `size` | Bytes (optional) |
| `notes` | Shown in the update dialog |

## Endpoints

- `GET /app/version` → JSON above
- `GET /app/download/<file>.apk` → APK bytes
- `GET /health` → includes `appVersion` / `appVersionCode` when published
