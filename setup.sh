#!/usr/bin/env bash
# KAVACH one-step setup for macOS and Linux.
#
#   chmod +x setup.sh start-kavach.sh stop-kavach.sh
#   ./setup.sh            # asks before installing any system tool
#   ./setup.sh --yes      # installs missing tools without asking
#   ./setup.sh --no-install
#
# Safe to run again: each step skips what is already there.
set -euo pipefail

cd "$(dirname "$0")"
ROOT="$(pwd)"
OLLAMA_MODEL="qwen2.5:3b"
VENV_PY="$ROOT/venv/bin/python"
MODEL_CFG="$ROOT/models/distilbert_router_v2/config.json"
OLD_MODEL_CFG="$ROOT/models/distilbert_router/checkpoint-24/config.json"
YES=0
NO_INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --yes|-y) YES=1 ;;
    --no-install) NO_INSTALL=1 ;;
    *) echo "Unknown option: $arg"; exit 2 ;;
  esac
done

step() { printf '\n\033[36m== %s\033[0m\n' "$1"; }
ok()   { printf '  \033[32mOK\033[0m   %s\n' "$1"; }
warn() { printf '  \033[33mWARN\033[0m %s\n' "$1"; }
die()  { printf '\n\033[31mSETUP STOPPED: %s\033[0m\n' "$1"; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
OS="$(uname -s)"

confirm() {  # confirm "question"
  [ "$NO_INSTALL" = 1 ] && return 1
  [ "$YES" = 1 ] && return 0
  read -r -p "  $1 [y/N] " answer
  [[ "$answer" =~ ^([yY]|[yY][eE][sS])$ ]]
}

ollama_up() { curl -fsS --max-time 3 http://127.0.0.1:11434/api/tags >/dev/null 2>&1; }
ollama_has_model() { curl -fsS --max-time 3 http://127.0.0.1:11434/api/tags 2>/dev/null | grep -q "\"name\":\"$OLLAMA_MODEL\""; }

echo "KAVACH setup in $ROOT"

# ---------------------------------------------------------------
step "Disk space"
need=0
[ -x "$VENV_PY" ] || need=$((need + 2500))
[ -d frontend/node_modules ] || need=$((need + 400))
{ [ -f "$MODEL_CFG" ] || [ -f "$OLD_MODEL_CFG" ]; } || need=$((need + 600))
ollama_has_model || need=$((need + 2000))
free=$(df -Pm "$ROOT" | awk 'NR==2 {print $4}')
[ "$free" -ge "$need" ] || die "Only ${free} MB free, setup may need up to ${need} MB."
ok "${free} MB free (up to ${need} MB may be needed)"

# ---------------------------------------------------------------
step "Python 3.10+"
PY=""
for cand in python3.11 python3.12 python3.10 python3; do
  if have "$cand" && "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' 2>/dev/null; then
    PY="$cand"; break
  fi
done
if [ -z "$PY" ] && [ ! -x "$VENV_PY" ]; then
  if [ "$OS" = Darwin ] && have brew && confirm "Python 3.11 is missing. Install it with Homebrew?"; then
    brew install python@3.11 && PY=python3.11
  fi
fi
[ -n "$PY" ] || [ -x "$VENV_PY" ] || die "Python 3.10+ is required (3.11 recommended): https://www.python.org/downloads/ (Linux: sudo apt install python3.11 python3.11-venv)"
ok "${PY:-existing venv}"

# ---------------------------------------------------------------
step "Node.js 20.19+"
node_ok() {
  have node || return 1
  node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>20||(a===20&&b>=19)?0:1)'
}
if ! node_ok; then
  if [ "$OS" = Darwin ] && have brew && confirm "Node.js 20.19+ is missing. Install node with Homebrew?"; then
    brew install node
  fi
fi
node_ok || die "Node.js 20.19 or newer is required: https://nodejs.org/"
ok "node $(node --version)"

# ---------------------------------------------------------------
step "Ollama (local LLM)"
if ! have ollama; then
  if [ "$OS" = Darwin ] && have brew && confirm "Ollama is missing. Install it with Homebrew?"; then
    brew install ollama
  elif [ "$OS" = Linux ] && confirm "Ollama is missing. Run the official installer (curl https://ollama.com/install.sh | sh, uses sudo)?"; then
    curl -fsSL https://ollama.com/install.sh | sh
  fi
fi
have ollama || die "Ollama is required: https://ollama.com/download"
ok "ollama found"

# ---------------------------------------------------------------
step "Tesseract OCR (optional: images and scanned PDFs)"
if have tesseract; then
  ok "tesseract found"
elif [ "$OS" = Darwin ] && have brew && confirm "Tesseract is missing. Install it with Homebrew?"; then
  brew install tesseract && ok "tesseract installed"
else
  warn "No OCR. Install later with: brew install tesseract  |  sudo apt install tesseract-ocr"
fi

# ---------------------------------------------------------------
step "Python virtual environment"
if [ -x "$VENV_PY" ]; then
  ok "venv already exists"
else
  "$PY" -m venv venv || die "Could not create the venv (Linux: sudo apt install python3-venv)."
  ok "venv created"
fi

step "Python packages (requirements.txt)"
"$VENV_PY" -m pip install --upgrade pip --quiet
if [ "$OS" = Linux ] && ! "$VENV_PY" -c 'import torch' 2>/dev/null; then
  # The default Linux torch wheel bundles CUDA (several GB); KAVACH runs on CPU.
  torch_pin=$(grep -E '^torch==' requirements.txt || echo torch)
  "$VENV_PY" -m pip install "$torch_pin" --index-url https://download.pytorch.org/whl/cpu \
    || warn "CPU-only torch not available; the default (larger) wheel will be used."
fi
"$VENV_PY" -m pip install -r requirements.txt || die "pip install failed; read the error above."
ok "packages installed"

# ---------------------------------------------------------------
step "Frontend packages"
if [ -d frontend/node_modules ]; then
  ok "frontend/node_modules already exists (delete it to reinstall)"
else
  (cd frontend && { npm ci || { warn "npm ci failed; trying npm install"; npm install; }; }) \
    || die "npm could not install the frontend packages."
  ok "frontend packages installed"
fi

# ---------------------------------------------------------------
step "Ollama service and model $OLLAMA_MODEL"
if ! ollama_up; then
  echo "  starting 'ollama serve' in the background (log: ollama.log)..."
  nohup ollama serve >"$ROOT/ollama.log" 2>&1 &
  for _ in $(seq 1 30); do ollama_up && break; sleep 1; done
fi
ollama_up || die "Ollama is not responding on port 11434. Start it and run setup again."
if ollama_has_model; then
  ok "$OLLAMA_MODEL already pulled"
else
  ollama pull "$OLLAMA_MODEL" || die "ollama pull $OLLAMA_MODEL failed."
  ok "$OLLAMA_MODEL pulled"
fi

# ---------------------------------------------------------------
step "Trained sensitivity classifier"
if [ -f "$MODEL_CFG" ] || [ -f "$OLD_MODEL_CFG" ]; then
  ok "classifier present"
else
  "$VENV_PY" scripts/download_model.py || die "Could not install the classifier (see above)."
fi

# ---------------------------------------------------------------
step "Settings (.env)"
if [ -f .env ]; then
  ok ".env already exists (left unchanged)"
else
  cp .env.example .env
  ok ".env created from .env.example (add OPENROUTER_API_KEY to enable cloud answers)"
fi

# ---------------------------------------------------------------
step "Final check"
failed=0
check() {  # check "name" required(1/0) command...
  local name="$1" required="$2"; shift 2
  if "$@" >/dev/null 2>&1; then ok "$name"
  elif [ "$required" = 1 ]; then printf '  \033[31mMISSING\033[0m %s\n' "$name"; failed=1
  else warn "$name not set up"; fi
}
check "Python venv" 1 test -x "$VENV_PY"
check "Python packages" 1 "$VENV_PY" -c "import fastapi, uvicorn, torch, transformers, ollama, pymupdf, pytesseract, docx, openpyxl"
check "Frontend packages" 1 test -d frontend/node_modules
check "Ollama running" 1 ollama_up
check "Ollama $OLLAMA_MODEL" 1 ollama_has_model
check "Classifier model" 1 bash -c "[ -f '$MODEL_CFG' ] || [ -f '$OLD_MODEL_CFG' ]"
check "Tesseract OCR (optional)" 0 have tesseract
check "Cloud key (optional)" 0 grep -Eq '^\s*OPENROUTER_API_KEY\s*=\s*\S+' .env

[ "$failed" = 0 ] || die "Some required parts are missing (see above)."
printf '\n\033[32mSetup complete. Start KAVACH with: ./start-kavach.sh\033[0m\n'
