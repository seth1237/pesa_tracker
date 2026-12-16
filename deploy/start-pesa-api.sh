#!/usr/bin/env bash
# Run on the VPS from the repo root (as root):
#   cd ~/pesa_tracker && bash deploy/start-pesa-api.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

command -v pm2 >/dev/null || { echo "Install PM2: npm i -g pm2"; exit 1; }
command -v node >/dev/null || { echo "Install Node.js first."; exit 1; }

if [[ ! -f .env ]]; then
  echo "Missing .env — create it first (see .env.example) or run: bash deploy/vps.sh"
  exit 1
fi

# shellcheck disable=SC1091
set -a
source .env
set +a

if [[ -z "${DATABASE_URL:-}" ]]; then
  echo "DATABASE_URL missing in .env"
  exit 1
fi

# Default 3012 — 3010 is already taken on this VPS. Override with PORT=... if needed.
PORT="${PORT:-3012}"
HOST="${HOST:-127.0.0.1}"
export PORT HOST DATABASE_URL SYNC_TOKEN NODE_ENV=production

# Postgres via Docker if compose is present
if [[ -f docker-compose.yml ]] && command -v docker >/dev/null; then
  echo "==> Ensuring Postgres is up"
  docker compose up -d db --remove-orphans
  for i in $(seq 1 40); do
    if docker compose exec -T db pg_isready -U postgres >/dev/null 2>&1; then
      echo "Postgres ready."
      break
    fi
    sleep 1
  done
fi

echo "==> Installing server deps"
cd "$ROOT/server"
if [[ -f package-lock.json ]]; then
  npm ci --omit=dev
else
  npm install --omit=dev
fi

echo "==> Quick node boot test"
if ! PORT="$PORT" HOST="$HOST" DATABASE_URL="$DATABASE_URL" \
  node -e "require('./server.js'); setTimeout(()=>process.exit(0), 800)" 2>/tmp/pesa-boot.err; then
  echo "Server failed to load. Last errors:"
  tail -40 /tmp/pesa-boot.err || true
  exit 1
fi

echo "==> Starting pesa-api on :${PORT}"
pm2 delete pesa-api 2>/dev/null || true
PORT="$PORT" HOST="$HOST" DATABASE_URL="$DATABASE_URL" SYNC_TOKEN="${SYNC_TOKEN:-}" \
  SMTP_HOST="${SMTP_HOST:-}" SMTP_PORT="${SMTP_PORT:-587}" \
  SMTP_USER="${SMTP_USER:-}" SMTP_PASS="${SMTP_PASS:-}" \
  SMTP_FROM="${SMTP_FROM:-}" SYSTEM_FROM_NAME="${SYSTEM_FROM_NAME:-ElevateApp}" \
  PUBLIC_BASE="${PUBLIC_BASE:-https://pesa.codewithseth.co.ke}" \
  NODE_ENV=production \
  pm2 start ecosystem.config.cjs --update-env
pm2 save

echo "==> Health check http://127.0.0.1:${PORT}/health"
ok=0
for i in $(seq 1 25); do
  if out=$(curl -fsS "http://127.0.0.1:${PORT}/health" 2>/dev/null); then
    echo "$out"
    ok=1
    break
  fi
  sleep 1
done

if [[ "$ok" -ne 1 ]]; then
  echo "Health check failed. Recent logs:"
  pm2 logs pesa-api --lines 40 --nostream || true
  exit 1
fi

echo
pm2 list | grep -E 'pesa-api|│ id' || pm2 list
echo
echo "Local:   curl -fsS http://127.0.0.1:${PORT}/health"
echo "Public:  curl -fsS https://pesa.codewithseth.co.ke/health"
echo "Version: curl -fsS https://pesa.codewithseth.co.ke/app/version"
echo "If public fails, update nginx proxy_pass to 127.0.0.1:${PORT} and reload."
