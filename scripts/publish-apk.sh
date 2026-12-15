#!/usr/bin/env bash
# Publish a release APK for in-app updates.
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
  # Prefer pubspec.yaml version: name+code
  SPEC="$ROOT/app/pubspec.yaml"
  RAW="$(grep -E '^version:' "$SPEC" | head -1 | awk '{print $2}')"
  VERSION="${VERSION:-${RAW%%+*}}"
  CODE="${CODE:-${RAW##*+}}"
fi

NAME="elevate-${VERSION}.apk"
DEST="$RELEASES/$NAME"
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
  "notes": "Elevate $VERSION"
}
EOF

echo "Published $NAME"
echo "  version=$VERSION code=$CODE size=$SIZE"
echo "  sha256=$SHA"
echo "  manifest=$RELEASES/version.json"
echo "Restart / reload pesa-api so clients can see /app/version."
