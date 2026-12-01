#!/bin/sh
# Start script for the AgenticOS web app on Railway.
set -u

log() { echo "[railway] $*"; }
is_number() { case "$1" in '' | *[!0-9]*) return 1 ;; *) return 0 ;; esac; }
notice() {
  log "$1"
  NOTICE_TITLE="AgenticOS can't start" NOTICE_TEXT="$1" exec bun /app/railway-notice.mjs
}

if ! is_number "${PORT:-}"; then
  [ -n "${PORT:-}" ] && log "PORT '${PORT}' is not a number, using 3000"
  export PORT=3000
fi
# Listen on IPv4 (Railway's healthcheck) and IPv6 (its private network).
export HOSTNAME=::
export NODE_ENV=production

# The web app itself fits a small plan, but every service in a workspace has the same cap and
# the API and worker don't (see railway-entrypoint.sh). A notice here is what someone opening
# the address sees, instead of a sign-in page that can't reach its API.
limit=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo max)
if is_number "$limit"; then cg_mb=$((limit / 1048576)); else cg_mb=0; fi
total_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)
if is_number "${total_kb:-}"; then total_mb=$((total_kb / 1024)); else total_mb=0; fi
if [ "$cg_mb" -gt 0 ] && { [ "$total_mb" -eq 0 ] || [ "$cg_mb" -le $((total_mb * 3)) ]; }; then mem_mb=$cg_mb
elif [ "$total_mb" -gt 0 ] && [ "$total_mb" -lt 900 ]; then mem_mb=476
else mem_mb=$total_mb; fi
log "memory limit about ${mem_mb} MB (cgroup ${cg_mb}, RAM ${total_mb})"
case "${SKIP_MEMORY_CHECK:-}" in true | 1 | yes) ;; *)
  if [ "$mem_mb" -gt 0 ] && [ "$mem_mb" -lt 1400 ]; then
    notice "AgenticOS needs more than 1 GB of memory per service: at rest its API uses about 0.85 GB and its worker about 1.2 GB. This workspace's services can use about ${mem_mb} MB, the Free or Trial plan's limit. Move the workspace to the Hobby plan or higher, then redeploy all AgenticOS services."
  fi ;;
esac

case "${BACKEND_URL:-}" in
  http://* | https://*) ;;
  *) notice "BACKEND_URL is missing or is not an http address. Restore it on this service (the template points it at the API's private address) and redeploy." ;;
esac
case "${PUBLIC_API_URL:-}" in
  http://* | https://*) ;;
  *) notice "PUBLIC_API_URL is missing or is not an http address. Set it to the API service's public https address and redeploy." ;;
esac

exec bun server.js
