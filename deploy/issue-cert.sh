#!/usr/bin/env bash
# Retry Let's Encrypt for pesa.codewithseth.co.ke once DNS is visible worldwide.
set -euo pipefail
DOMAIN="${DOMAIN:-pesa.codewithseth.co.ke}"

echo "==> Public DNS check"
for resolver in 8.8.8.8 1.1.1.1; do
  ip="$(dig +short A "$DOMAIN" @"$resolver" | head -1)"
  echo "  @$resolver -> ${ip:-NONE}"
  if [[ -z "$ip" ]]; then
    echo "DNS not ready at $resolver. Wait a few minutes and retry."
    exit 1
  fi
done

echo "==> HTTP challenge path (must be reachable from the internet)"
curl -fsSI -H "Host: $DOMAIN" "http://127.0.0.1/" | head -5 || true

echo "==> Requesting certificate"
certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos \
  --register-unsafely-without-email --redirect

echo "==> Verify"
curl -fsS "https://$DOMAIN/health"
echo
