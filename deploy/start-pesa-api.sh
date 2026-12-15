#!/usr/bin/env bash
# Run on the VPS from the repo root (as root):
#   cd ~/pesa_tracker && bash deploy/start-pesa-api.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
PORT="${PORT:-3010}"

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

# Postgres via Docker if compose is present
if [[ -f docker-compose.yml ]] && command -v docker >/dev/null; then
  echo "==> Ensuring Postgres is up"
  docker compose up -d db
  for i in $(seq 1 40); do
    if docker compose exec -T db pg_isready -U postgres >/dev/null 2>&1; then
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

echo "==> Starting pesa-api on :${PORT}"
pm2 delete pesa-api 2>/dev/null || true
PORT="$PORT" HOST=127.0.0.1 NODE_ENV=production \
  pm2 start ecosystem.config.cjs --update-env
pm2 save

echo "==> Health check"
for i in $(seq 1 20); do
  if curl -fsS "http://127.0.0.1:${PORT}/health"; then
    echo
    break
  fi
  sleep 1
done

echo
echo "PM2: pesa-api"
pm2 list | grep -E 'pesa-api|name' || pm2 list
echo
echo "Public: curl -fsS https://pesa.codewithseth.co.ke/health"
echo "Version: curl -fsS https://pesa.codewithseth.co.ke/app/version"
