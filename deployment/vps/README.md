# Production VPS (tuntas.inkode.co.id)

Tuntas runs on a single Ubuntu 24.04 VPS (`ubuntu@149.41.200.65`, 2 CPU, 3.6 GB RAM + 4 GB swap) with Docker Compose,
behind Caddy for HTTPS. The `Deploy` workflow (`.github/workflows/deploy.yml`) builds the image on GitHub, pushes it
to `ghcr.io/arifnurdiansyah92/tuntas` and rolls it out here over SSH.

## How a deploy works

1. A push to `tuntas` that changes the app (Markdown, `docs/` and `.impeccable/` are ignored), or
   `gh workflow run Deploy --ref tuntas`, starts the workflow.
2. `build` builds `docker/Dockerfile` and pushes `:<commit sha>` and `:latest` (layer cache in GitHub Actions), and the
   WhatsApp QR gateway (`services/wa-gateway`) as `ghcr.io/arifnurdiansyah92/tuntas-wa-gateway`.
3. `deploy` copies `docker-compose.production.yaml` and this folder's `compose.override.yaml`, `Caddyfile` and
   `deploy.sh` to `/opt/tuntas`, logs the server in to GHCR with the run's token, runs
   `deploy.sh <image> <gateway image>` and logs out.
4. `deploy.sh` pulls the image, runs `db:tuntas_prepare` (creates the database on the first run, migrates after),
   restarts `rails` and `sidekiq`, starts Caddy, and waits until `rails` is healthy (the job fails otherwise). When
   `.env` sets `WHATSAPP_WEB_GATEWAY_SECRET` it also rolls out `wa-gateway` and waits for it (docs/whatsapp-qr.md).

## Server layout (`/opt/tuntas`)

| File | Source |
|---|---|
| `.env` | Created once on the server (secrets generated there, `chmod 600`); never in git. `TUNTAS_DOMAIN` lists the Caddy sites, comma separated; `FRONTEND_URL` is the main one. |
| `docker-compose.production.yaml`, `compose.override.yaml`, `Caddyfile`, `deploy.sh` | Copied from the repo by each deploy. |
| `.deployed-image` | The image the last successful deploy rolled out. |
| `.deployed-gateway-image` | The WhatsApp QR gateway image the last successful deploy rolled out (rollbacks reuse it). |

Docker volumes hold the data: `postgres_data`, `storage_data` (attachments), `redis_data`, `caddy_data` (certificates).
Back up the first two. `postgres_data` also holds `tuntas_whatsapp_web`, the WhatsApp QR gateway's database with the
linked numbers' WhatsApp logins: treat its backups as secrets.

## GitHub secrets

`VPS_HOST`, `VPS_USER`, `VPS_SSH_KEY` (a key only for this workflow, in `~ubuntu/.ssh/authorized_keys`) and
`VPS_KNOWN_HOSTS` (`ssh-keyscan` of the host, so the job never trusts an unknown host).

## Everyday commands (on the server)

```bash
cd /opt/tuntas
alias dc='docker compose -f docker-compose.production.yaml -f compose.override.yaml'
dc ps                      # status
dc logs -f rails           # logs (also sidekiq, caddy)
./deploy.sh "$(cat .deployed-image)"   # redeploy the current image; pass another tag to roll back
dc exec rails bundle exec rails c       # console
```

## DNS

The same Caddy also serves `idfmleague.id` (IDFM League, deployed on its own to `/opt/idfm`), which joins the `tuntas_default` network
as `idfm`, and `jangkau.inkode.co.id` (Jangkau, `/opt/jangkau`), as `jangkau`. After changing the `Caddyfile`, run `dc exec caddy caddy reload --config /etc/caddy/Caddyfile`: a deploy copies it but does not reload.

`tuntasai.id` (main) and `tuntas.inkode.co.id` are `A` records to `149.41.200.65`, proxied by Cloudflare (orange cloud).
Keep the second: the playfast.id widget, its ticket integration and the mobile app still use it. Caddy still holds a
Let's Encrypt certificate for the origin, so Cloudflare's SSL mode can be Full (strict). The Caddyfile trusts
Cloudflare's address ranges for the visitor IP (`CF-Connecting-IP`); update them if Cloudflare publishes new ones.
`jangkau.inkode.co.id` is an `A` record too, but DNS only, because Cloudflare refuses uploads above 100 MB.
