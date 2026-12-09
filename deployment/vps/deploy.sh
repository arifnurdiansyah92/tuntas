#!/usr/bin/env bash
# Rolls out a Tuntas image on the VPS: pull, prepare/migrate the database, restart rails + sidekiq, keep Caddy up.
# When .env sets WHATSAPP_WEB_GATEWAY_SECRET, the WhatsApp QR gateway (wa-gateway) is rolled out with it.
# Usage (in /opt/tuntas): ./deploy.sh [image] [gateway image]
#   defaults: ghcr.io/arifnurdiansyah92/tuntas:latest, the last deployed gateway image (else its :latest)
set -euo pipefail
cd "$(dirname "$0")"
export TUNTAS_IMAGE="${1:-ghcr.io/arifnurdiansyah92/tuntas:latest}"
export WA_GATEWAY_IMAGE="${2:-$(cat .deployed-gateway-image 2>/dev/null || echo ghcr.io/arifnurdiansyah92/tuntas-wa-gateway:latest)}"
compose() { docker compose -f docker-compose.production.yaml -f compose.override.yaml "$@"; }

services=(rails sidekiq)
with_gateway=false
if grep -q '^WHATSAPP_WEB_GATEWAY_SECRET=.' .env; then
  services+=(wa-gateway)
  with_gateway=true
fi

echo "Deploying $TUNTAS_IMAGE"
compose pull rails sidekiq
if $with_gateway; then
  echo "Deploying $WA_GATEWAY_IMAGE"
  # Its registry package may be private: a manual redeploy without a registry login reuses the image already here.
  compose pull wa-gateway || docker image inspect "$WA_GATEWAY_IMAGE" >/dev/null
fi
compose up -d --no-build postgres redis
# Creates and seeds the database on the first run, migrates on later ones.
compose run --rm --no-deps rails bundle exec rails db:tuntas_prepare
compose up -d --no-build --remove-orphans "${services[@]}" caddy

wait_healthy() {
  local service=$1 tries=$2 status=starting
  for _ in $(seq 1 "$tries"); do
    status=$(docker inspect -f '{{.State.Health.Status}}' "$(compose ps -q "$service")" 2>/dev/null || echo starting)
    [ "$status" = healthy ] && return 0
    sleep 5
  done
  echo "$service is $status"
  compose logs --tail 80 "$service"
  return 1
}

wait_healthy rails 40 || { compose ps; exit 1; }
# Recorded as soon as Rails is up, so "redeploy the current image" never rolls Rails back over a gateway problem.
echo "$TUNTAS_IMAGE" > .deployed-image
if $with_gateway; then
  wait_healthy wa-gateway 12 || { compose ps; exit 1; }
  echo "$WA_GATEWAY_IMAGE" > .deployed-gateway-image
fi
compose ps
docker image prune -f --filter "until=168h" >/dev/null
echo "Deployed $TUNTAS_IMAGE"
