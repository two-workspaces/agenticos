#!/bin/sh
# Start script for the AgenticOS API and worker on Railway. AGENTICOS_SERVICE picks the role.
set -u

log() { echo "[railway] $*"; }
is_number() { case "$1" in '' | *[!0-9]*) return 1 ;; *) return 0 ;; esac; }

ROLE=${AGENTICOS_SERVICE:-api}
case "$ROLE" in
  api | worker) ;;
  *) log "AGENTICOS_SERVICE '$ROLE' is neither api nor worker, running the API"; ROLE=api ;;
esac

if ! is_number "${PORT:-}"; then
  [ -n "${PORT:-}" ] && log "PORT '${PORT}' is not a number, using 8000"
  export PORT=8000
fi

# Can't start: the API serves a page saying why (its healthcheck stays green, so the deploy
# isn't counted as failed); the worker has no domain, so it logs why and waits.
stop() {
  log "$1"
  if [ "$ROLE" = api ]; then
    NOTICE_TITLE="AgenticOS can't start" NOTICE_TEXT="$1" exec python /app/railway/notice.py
  fi
  exec sleep infinity
}

# Memory this service may use, in MB; 0 when it can't be read. Measured on Railway on
# 2026-11-29: a replica runs either as a container, where the cgroup holds the limit, or as a
# small VM that boots with about half its limit (a 0.5 GB service shows 726 MB of RAM, a 1 GB
# one 470 MB, a 2 GB one 982 MB) and whose cgroup holds the real limit on some boots and does
# not exist on others. So: the cgroup limit when there is one, otherwise anything under
# 900 MB of RAM counts as the smallest size.
limit=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo max)
if is_number "$limit"; then cg_mb=$((limit / 1048576)); else cg_mb=0; fi
total_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)
if is_number "${total_kb:-}"; then total_mb=$((total_kb / 1024)); else total_mb=0; fi
if [ "$cg_mb" -gt 0 ] && { [ "$total_mb" -eq 0 ] || [ "$cg_mb" -le $((total_mb * 3)) ]; }; then mem_mb=$cg_mb
elif [ "$total_mb" -gt 0 ] && [ "$total_mb" -lt 900 ]; then mem_mb=476
else mem_mb=$total_mb; fi
log "role $ROLE, memory limit about ${mem_mb} MB (cgroup ${cg_mb}, RAM ${total_mb})"

# At rest the API holds about 0.85 GB (1.6 GB at its first boot) and the worker about 1.2 GB
# (measured on Railway 2026-12-01 on 1.101.0), so a Free (0.5 GB) or Trial (1 GB) service is killed for memory over and over.
# Every service in a workspace has the same cap, so this also stops the services that would fit.
case "${SKIP_MEMORY_CHECK:-}" in true | 1 | yes) ;; *)
  if [ "$mem_mb" -gt 0 ] && [ "$mem_mb" -lt 1400 ]; then
    stop "AgenticOS needs more than 1 GB of memory per service: at rest its API uses about 0.85 GB and its worker about 1.2 GB. This service can use about ${mem_mb} MB, the Free or Trial plan's limit. Move the workspace to the Hobby plan or higher, then redeploy all AgenticOS services."
  fi ;;
esac

missing=""
for v in POSTGRES_HOST POSTGRES_USER POSTGRES_PASSWORD POSTGRES_DB REDIS_HOST SECRET_KEY VAULT_MASTER_KEY; do
  eval "val=\${$v:-}"
  [ -z "$val" ] && missing="$missing $v"
done
[ -n "$missing" ] && stop "These variables are empty on this service:${missing}. Restore them from the template (they point at the Postgres and Redis services or hold generated secrets), then redeploy."
[ "${#SECRET_KEY}" -lt 32 ] && stop "SECRET_KEY must be at least 32 characters. Set a longer random value on this service, then redeploy."

cd /app

if [ "$ROLE" = worker ]; then
  # The API applies the migrations; jobs read tables the newest ones may add.
  n=0
  until python /app/railway/db_ready.py; do
    [ $((n % 12)) -eq 0 ] && log "waiting for the API to bring the database up to date"
    n=$((n + 1))
    sleep 5
  done
  log "database is up to date, starting the worker"
  exec python -m app.worker
fi

case "${ADMIN_EMAIL:-}" in
  ?*@?*) ;;
  *) stop "ADMIN_EMAIL is empty or not an email address. Set it on this service to the email you will sign in with, then redeploy." ;;
esac
[ -z "${ADMIN_PASSWORD:-}" ] && stop "ADMIN_PASSWORD is empty. Restore the generated one from the template, or set your own, then redeploy."

# Postgres may still be starting on a fresh deploy, so a failed migration is retried.
n=0
until agenticos db upgrade; do
  n=$((n + 1))
  [ "$n" -ge 40 ] && stop "The database migrations failed 40 times in a row. The error is in this service's deploy logs; check that the Postgres service is running, then redeploy."
  log "migrations failed (attempt $n), retrying in 5 s"
  sleep 5
done

python /app/railway/first_boot.py || log "first-boot setup did not finish; it runs again on the next boot while no user exists"

exec python /app/railway/serve.py
