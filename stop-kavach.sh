#!/usr/bin/env bash
# Stop the KAVACH backend and frontend started by ./start-kavach.sh
cd "$(dirname "$0")"
stopped=0
for svc in backend frontend; do
  pidfile="logs/$svc.pid"
  [ -f "$pidfile" ] || continue
  pid="$(cat "$pidfile")"
  if kill -0 "$pid" 2>/dev/null; then
    # Stop the process and its children (npm starts vite as a child).
    pkill -TERM -P "$pid" 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
    echo "Stopped $svc ($pid)"
    stopped=1
  fi
  rm -f "$pidfile"
done
[ "$stopped" = 1 ] || echo "No KAVACH processes were found."
