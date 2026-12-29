#!/usr/bin/env bash
# Start the KAVACH backend (127.0.0.1:8000) and frontend (127.0.0.1:5173)
# on macOS/Linux. Logs go to logs/; stop with ./stop-kavach.sh
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd)"

[ -x venv/bin/python ] || { echo "No venv found. Run ./setup.sh first."; exit 1; }
[ -d frontend/node_modules ] || { echo "Frontend packages missing. Run ./setup.sh first."; exit 1; }
if [ ! -f models/distilbert_router_v2/config.json ] && [ ! -f models/distilbert_router/checkpoint-24/config.json ]; then
  echo "Classifier missing. Run: venv/bin/python scripts/download_model.py"; exit 1
fi

# Load .env: values already set in the shell win, empty values are skipped.
if [ -f .env ]; then
  while IFS='=' read -r name value; do
    [[ "$name" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*$ ]] || continue
    name="${BASH_REMATCH[1]}"
    value="$(echo "$value" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e "s/^[\"']//" -e "s/[\"']$//")"
    if [ -n "$value" ] && [ -z "${!name:-}" ]; then export "$name=$value"; fi
  done < .env
fi

if ! curl -fsS --max-time 3 http://127.0.0.1:11434/api/tags >/dev/null 2>&1; then
  echo "Starting Ollama..."
  nohup ollama serve >"$ROOT/ollama.log" 2>&1 &
fi

mkdir -p logs
nohup venv/bin/python -m uvicorn backend.main:app --host 127.0.0.1 --port 8000 >logs/backend.log 2>&1 &
echo $! > logs/backend.pid
# Run Vite directly (not through npm) so the saved PID is the server itself
# and stop-kavach.sh can stop it.
cd frontend
nohup node node_modules/vite/bin/vite.js --host 127.0.0.1 >"$ROOT/logs/frontend.log" 2>&1 &
echo $! > "$ROOT/logs/frontend.pid"
cd "$ROOT"

wait_http() {
  for _ in $(seq 1 60); do curl -fsS --max-time 3 "$1" >/dev/null 2>&1 && return 0; sleep 1; done
  return 1
}
echo "Waiting for KAVACH services..."
wait_http http://127.0.0.1:8000/api/health || { echo "Backend did not start; see logs/backend.log"; exit 1; }
wait_http http://127.0.0.1:5173 || { echo "Frontend did not start; see logs/frontend.log"; exit 1; }

echo "KAVACH is running at http://127.0.0.1:5173 (stop with ./stop-kavach.sh)"
if command -v open >/dev/null; then open http://127.0.0.1:5173
elif command -v xdg-open >/dev/null; then xdg-open http://127.0.0.1:5173 >/dev/null 2>&1 || true
fi
