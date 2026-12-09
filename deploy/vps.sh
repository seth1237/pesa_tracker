#!/usr/bin/env bash
# Deploy Elevate sync API ONLY (Postgres + Node) behind nginx.
# Does not build or host the Flutter Android app — phones install the APK separately.
# Domain: pesa.codewithseth.co.ke
set -euo pipefail

DOMAIN="${DOMAIN:-pesa.codewithseth.co.ke}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ $EUID -ne 0 ]]; then
  echo "Run as root: sudo bash deploy/vps.sh"
  exit 1
fi

echo "==> Checking Docker"
command -v docker >/dev/null || { echo "Install Docker first."; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "Need docker compose plugin."; exit 1; }

if [[ ! -f .env ]]; then
  echo "==> Creating .env"
  DB_PASSWORD="$(openssl rand -hex 24)"
  cat > .env <<EOF
DB_PASSWORD=${DB_PASSWORD}
SYNC_TOKEN=
EOF
  chmod 600 .env
  echo "Wrote .env (DB password generated)."
else
  echo "==> Using existing .env"
fi

# Ensure required vars are set
# shellcheck disable=SC1091
set -a
source .env
set +a
if [[ -z "${DB_PASSWORD:-}" || "$DB_PASSWORD" == "replace_with_long_random_password" ]]; then
  echo "Set a strong DB_PASSWORD in $ROOT/.env"
  exit 1
fi

echo "==> Building and starting containers"
docker compose up -d --build

echo "==> Waiting for /health on localhost:3010"
for i in $(seq 1 30); do
  if curl -fsS http://127.0.0.1:3010/health >/dev/null 2>&1; then
    echo "API is up."
    break
  fi
  if [[ $i -eq 30 ]]; then
    echo "API did not become healthy. Check: docker compose logs api"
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

if command -v certbot >/dev/null; then
  echo "==> Requesting / renewing TLS certificate"
  certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos \
    --register-unsafely-without-email --redirect || \
    certbot --nginx -d "$DOMAIN" --redirect
else
  echo "certbot not found. Install with: apt install -y certbot python3-certbot-nginx"
  echo "Then run: certbot --nginx -d $DOMAIN"
fi

echo
echo "Done (server only — no mobile app on this host)."
echo "  Health: https://$DOMAIN/health"
echo "On the phone, set Elevate server address to: https://$DOMAIN"
