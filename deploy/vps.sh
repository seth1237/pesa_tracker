#!/usr/bin/env bash
# Deploy Elevate sync API with PM2 (+ Postgres via Docker) behind nginx.
# Does not build or host the Flutter app.
# Domain: pesa.codewithseth.co.ke
set -euo pipefail

DOMAIN="${DOMAIN:-pesa.codewithseth.co.ke}"
PORT="${PORT:-3010}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ $EUID -ne 0 ]]; then
  echo "Run as root: sudo bash deploy/vps.sh"
  exit 1
fi

command -v pm2 >/dev/null || { echo "Install PM2 first: npm i -g pm2"; exit 1; }
command -v docker >/dev/null || { echo "Install Docker (for Postgres only)."; exit 1; }
command -v node >/dev/null || { echo "Install Node.js first."; exit 1; }

if [[ ! -f .env ]]; then
  echo "==> Creating .env"
  DB_PASSWORD="$(openssl rand -hex 24)"
  cat > .env <<EOF
DB_PASSWORD=${DB_PASSWORD}
DATABASE_URL=postgres://postgres:${DB_PASSWORD}@127.0.0.1:5433/pesa
SYNC_TOKEN=
PORT=${PORT}
HOST=127.0.0.1
EOF
  chmod 600 .env
  echo "Wrote .env"
else
  echo "==> Using existing .env"
  # Ensure DATABASE_URL exists for PM2
  # shellcheck disable=SC1091
  set -a
  source .env
  set +a
  if [[ -z "${DATABASE_URL:-}" ]]; then
    if [[ -z "${DB_PASSWORD:-}" ]]; then
      echo "Set DB_PASSWORD and DATABASE_URL in .env"
      exit 1
    fi
    echo "DATABASE_URL=postgres://postgres:${DB_PASSWORD}@127.0.0.1:5433/pesa" >> .env
    echo "PORT=${PORT}" >> .env
    echo "HOST=127.0.0.1" >> .env
  fi
fi

# shellcheck disable=SC1091
set -a
source .env
set +a

if [[ -z "${DB_PASSWORD:-}" || "$DB_PASSWORD" == "replace_with_long_random_password" ]]; then
  echo "Set a strong DB_PASSWORD in $ROOT/.env"
  exit 1
fi

echo "==> Stopping old Docker API container (if any)"
docker compose stop api 2>/dev/null || true
docker compose rm -f api 2>/dev/null || true

echo "==> Starting Postgres (Docker)"
docker compose up -d db

echo "==> Waiting for Postgres on 127.0.0.1:5433"
for i in $(seq 1 40); do
  if docker compose exec -T db pg_isready -U postgres -d pesa >/dev/null 2>&1; then
    echo "Postgres is up."
    break
  fi
  if [[ $i -eq 40 ]]; then
    echo "Postgres did not become ready. Check: docker compose logs db"
    exit 1
  fi
  sleep 1
done

echo "==> Installing Node deps"
cd "$ROOT/server"
npm ci --omit=dev

echo "==> Starting pesa-api with PM2"
pm2 delete pesa-api 2>/dev/null || true
PORT="$PORT" HOST=127.0.0.1 pm2 start ecosystem.config.cjs --update-env
pm2 save
cd "$ROOT"

echo "==> Waiting for /health on localhost:${PORT}"
for i in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    echo "API is up under PM2."
    break
  fi
  if [[ $i -eq 30 ]]; then
    echo "API did not become healthy. Check: pm2 logs pesa-api"
    exit 1
  fi
  sleep 1
done

echo "==> Installing nginx site for $DOMAIN"
install -m 644 deploy/nginx-pesa.codewithseth.co.ke.conf \
  "/etc/nginx/sites-available/$DOMAIN"
ln -sfn "/etc/nginx/sites-available/$DOMAIN" "/etc/nginx/sites-enabled/$DOMAIN"
nginx -t
systemctl reload nginx

echo "==> Checking DNS for $DOMAIN"
if dig +short A "$DOMAIN" | grep -Eq '^[0-9.]+$'; then
  if command -v certbot >/dev/null; then
    echo "==> Requesting / renewing TLS certificate"
    certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos \
      --register-unsafely-without-email --redirect || true
  fi
else
  echo "DNS A record missing. After it propagates: certbot --nginx -d $DOMAIN"
fi

echo
echo "Done. PM2 process: pesa-api"
echo "  pm2 list"
echo "  pm2 logs pesa-api"
echo "  curl -fsS http://127.0.0.1:${PORT}/health"
echo "  https://$DOMAIN/health"
