#!/usr/bin/env bash
# Local verification rig — runs the same checks as .github/workflows/ci.yml
# inside Docker, so nothing has to burn GitHub Actions minutes.
#
#   docker/rig/rig.sh setup             # build image, install gems + node modules, create test DBs
#   docker/rig/rig.sh rspec [args]      # rspec on the main test DB (single process)
#   docker/rig/rig.sh prspec [n] [paths] # suite (or paths) split across n parallel databases (default 6);
#                                       # failures are re-run once serially, only repeat failures count
#   docker/rig/rig.sh ci                # everything CI runs: eslint, vitest, zeitwerk, rubocop, full rspec
#   docker/rig/rig.sh run <cmd...>      # any command in the app container (RAILS_ENV=test)
#   docker/rig/rig.sh down              # stop services (named volumes keep gems/node_modules/DBs)
#
# Set RIG_SRC to mount a different source tree (default: this repository).
set -euo pipefail

RIG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$RIG_DIR/../.." && pwd)"
export RIG_SRC="${RIG_SRC:-$ROOT}"
COMPOSE=(docker compose -f "$RIG_DIR/compose.yaml")
DEFAULT_SHARDS=6

app() { "${COMPOSE[@]}" run --rm -T "$@"; }

shard_db() { if [ "$1" -eq 0 ]; then echo tuntas_test; else echo "tuntas_test_$1"; fi; }

prepare_db() {
  local i=$1
  # A bare schema, like CI: db:prepare would also seed rows the specs create themselves.
  app -e POSTGRES_DATABASE="$(shard_db "$i")" app bash -c \
    'bundle exec rails db:drop db:create db:schema:load >/dev/null'
}

cmd_setup() {
  local shards=${1:-$DEFAULT_SHARDS}
  "${COMPOSE[@]}" build app
  "${COMPOSE[@]}" up -d postgres redis
  app app bash -c 'bundle install --quiet && pnpm install --frozen-lockfile --reporter=silent'
  for ((i = 0; i < shards; i++)); do prepare_db "$i" & done
  wait
  # Build the test bundle once up front; parallel shards would otherwise race to autoBuild it.
  app app bin/vite build >/dev/null
  echo "rig ready: $shards test databases"
}

cmd_rspec() {
  "${COMPOSE[@]}" up -d postgres redis >/dev/null 2>&1
  app app bundle exec rspec "$@"
}

# Prints failures from the given JSON reports, writes their ids to tmp/rig/failed_ids, and exits 1 when any
# example failed or a shard produced no report.
summarize() {
  app app ruby -rjson -e '
    total = failed = pending = 0
    ids = []
    reports = ARGV.select { |f| File.size?(f) }
    reports.each do |f|
      s = JSON.parse(File.read(f))
      total += s["summary"]["example_count"]; failed += s["summary"]["failure_count"]; pending += s["summary"]["pending_count"]
      s["examples"].select { |e| e["status"] == "failed" }.each do |e|
        ids << e["id"]
        puts "rspec ./#{e["file_path"].delete_prefix("./")}:#{e["line_number"]} # #{e["full_description"]}"
      end
    end
    File.write("tmp/rig/failed_ids", ids.join("\n"))
    crashed = ARGV.size - reports.size
    puts "#{total} examples, #{failed} failures, #{pending} pending#{", #{crashed} shard(s) crashed (see tmp/rig/*.log)" if crashed.positive?}"
    exit(failed.zero? && crashed.zero? ? 0 : 1)
  ' "$@"
}

cmd_prspec() {
  local shards=${1:-$DEFAULT_SHARDS}
  shift || true
  local paths=("${@:-spec}")
  local out="$RIG_SRC/tmp/rig"
  "${COMPOSE[@]}" up -d postgres redis >/dev/null 2>&1
  rm -rf "$out" && mkdir -p "$out"
  # Greedy split by file size (a decent proxy for runtime), largest files first.
  (cd "$RIG_SRC" && find "${paths[@]}" -name '*_spec.rb' -printf '%s %p\n') | sort -rn |
    awk -v n="$shards" -v out="$out" '{
      best = 0; for (i = 1; i < n; i++) if (load[i] < load[best]) best = i
      load[best] += $1; print $2 > (out "/shard_" best ".files")
    }'
  local pids=() reports=()
  for ((i = 0; i < shards; i++)); do
    [ -s "$out/shard_$i.files" ] || continue
    reports+=("tmp/rig/shard_$i.json")
    app -e POSTGRES_DATABASE="$(shard_db "$i")" -e REDIS_URL="redis://redis:6379/$((i + 1))" app \
      bash -c "bundle exec rspec --no-color --format progress --format json --out tmp/rig/shard_$i.json \$(cat tmp/rig/shard_$i.files)" \
      >"$out/shard_$i.log" 2>&1 &
    pids+=($!)
  done
  for pid in "${pids[@]}"; do wait "$pid" || true; done
  summarize "${reports[@]}" && return 0
  [ -s "$out/failed_ids" ] || return 1
  # Re-run the failures once, alone: timing-sensitive examples can fail under the CPU load of parallel shards
  # (or a host clock step). Only examples that fail again count.
  echo "--- re-running $(grep -c . "$out/failed_ids") failed example(s) once, serially"
  app app bash -c "bundle exec rspec --no-color --format progress --format json --out tmp/rig/rerun.json \$(cat tmp/rig/failed_ids)" \
    >"$out/rerun.log" 2>&1 || true
  summarize tmp/rig/rerun.json
}

cmd_ci() {
  local status=0
  app app pnpm eslint || status=1
  app app bash -c 'TZ=UTC pnpm exec vitest run --no-cache --no-coverage' || status=1
  app app bundle exec rails zeitwerk:check || status=1
  app app bundle exec rubocop || status=1
  cmd_prspec "${1:-$DEFAULT_SHARDS}" || status=1
  return $status
}

case "${1:-}" in
  setup) shift; cmd_setup "$@" ;;
  rspec) shift; cmd_rspec "$@" ;;
  prspec) shift; cmd_prspec "$@" ;;
  ci) shift; cmd_ci "$@" ;;
  run) shift; "${COMPOSE[@]}" up -d postgres redis >/dev/null 2>&1; app app "$@" ;;
  down) "${COMPOSE[@]}" down ;;
  *) sed -n '2,13p' "$0"; exit 1 ;;
esac
