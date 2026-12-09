#!/usr/bin/env bash
# Free disk on the VPS: drop Flutter/Android build junk. Backend-only host.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "==> Before"
df -h / | tail -1
du -sh app server . 2>/dev/null || true

echo "==> Stopping any half-started compose stack (ok if none)"
docker compose down 2>/dev/null || true

echo "==> Removing Flutter / Android build artifacts"
rm -rf \
  app/build \
  app/.dart_tool \
  app/.flutter-plugins-dependencies \
  app/android/.gradle \
  app/android/app/build \
  app/android/.idea \
  app/.idea \
  .idea \
  ..env.example.swp \
  .env.example.swp \
  2>/dev/null || true

# Optional: the whole mobile tree is not needed on a backend-only VPS.
if [[ "${REMOVE_APP_TREE:-0}" == "1" ]]; then
  echo "==> Removing app/ (mobile project) entirely"
  rm -rf app
fi

echo "==> Docker prune (unused images/containers only)"
docker system prune -f

echo "==> After"
df -h / | tail -1
du -sh . app server 2>/dev/null || du -sh . server 2>/dev/null || true
echo "Done. Next: bash deploy/vps.sh"
