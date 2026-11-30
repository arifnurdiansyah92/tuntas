#!/usr/bin/env bash
# Rolls out a Tuntas image on the VPS: pull, prepare/migrate the database, restart rails + sidekiq, keep Caddy up.
# Usage (in /opt/tuntas): ./deploy.sh [image]   default ghcr.io/arifnurdiansyah92/tuntas:latest
set -euo pipefail
cd "$(dirname "$0")"
export TUNTAS_IMAGE="${1:-ghcr.io/arifnurdiansyah92/tuntas:latest}"
compose() { docker compose -f docker-compose.production.yaml -f compose.override.yaml "$@"; }

echo "Deploying $TUNTAS_IMAGE"
compose pull rails sidekiq
compose up -d --no-build postgres redis
# Creates and seeds the database on the first run, migrates on later ones.
compose run --rm --no-deps rails bundle exec rails db:tuntas_prepare
compose up -d --no-build --remove-orphans rails sidekiq caddy

for _ in $(seq 1 40); do
  status=$(docker inspect -f '{{.State.Health.Status}}' "$(compose ps -q rails)" 2>/dev/null || echo starting)
  [ "$status" = healthy ] && break
  sleep 5
done
compose ps
[ "$status" = healthy ] || { echo "rails is $status"; compose logs --tail 80 rails; exit 1; }
echo "$TUNTAS_IMAGE" > .deployed-image
docker image prune -f --filter "until=168h" >/dev/null
echo "Deployed $TUNTAS_IMAGE"
