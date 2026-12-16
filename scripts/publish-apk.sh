#!/usr/bin/env bash
# Publish one release APK for in-app updates (replaces any previous APK).
# Usage: ./scripts/publish-apk.sh path/to/app-arm64-v8a-release.apk [version] [versionCode]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APK="${1:?APK path required}"
VERSION="${2:-}"
CODE="${3:-}"
RELEASES="$ROOT/server/releases"
mkdir -p "$RELEASES"

if [[ ! -f "$APK" ]]; then
  echo "APK not found: $APK" >&2
  exit 1
fi

if [[ -z "$VERSION" || -z "$CODE" ]]; then
  SPEC="$ROOT/app/pubspec.yaml"
  RAW="$(grep -E '^version:' "$SPEC" | head -1 | awk '{print $2}')"
  VERSION="${VERSION:-${RAW%%+*}}"
  CODE="${CODE:-${RAW##*+}}"
fi

NAME="elevate-${VERSION}.apk"
DEST="$RELEASES/$NAME"

# Only one build at a time — drop every previous APK in releases/.
echo "==> Removing old APKs in $RELEASES"
find "$RELEASES" -maxdepth 1 -type f \( -name '*.apk' -o -name '*.aab' \) -print -delete

cp -f "$APK" "$DEST"
SHA="$(sha256sum "$DEST" | awk '{print $1}')"
SIZE="$(stat -c%s "$DEST")"
PUBLIC_BASE="${PUBLIC_BASE:-https://pesa.codewithseth.co.ke}"

cat > "$RELEASES/version.json" <<EOF
{
  "version": "$VERSION",
  "versionCode": $CODE,
  "url": "$PUBLIC_BASE/app/download/$NAME",
  "sha256": "$SHA",
  "size": $SIZE,
  "notes": "Elevate $VERSION — Partners invites + email, Rooms, biometrics, new brand"
}
EOF

echo "Published $NAME (only APK in releases/)"
echo "  version=$VERSION code=$CODE size=$SIZE"
echo "  sha256=$SHA"
echo "  manifest=$RELEASES/version.json"
echo "Commit server/releases/ then git push so the VPS can git pull the build."
echo "Reload: pm2 restart pesa-api"
