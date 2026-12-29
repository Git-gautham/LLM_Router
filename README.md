# KAVACH: Privacy-Aware LLM Router

KAVACH is an intelligent routing layer for LLM requests. It decides whether a prompt should be processed locally, sent to a cloud model (after the user confirms), or blocked based on risk. The project combines a React/Vite interface, FastAPI backend, trained sensitivity classifier, deterministic security detectors, risk engine, and policy engine to minimize sensitive-data leakage.

## Why this project exists

Large language models are useful for many tasks, but sending confidential, internal, or personal information to external services can create privacy, compliance, and security risks. This router adds a safety control layer before any LLM request is sent.

It evaluates:

- text sensitivity (`Public`, `Internal`, `Confidential`, `Secret`)
- personally identifiable information (PII)
- credential and secret patterns
- code snippets and structured data indicators
- risk score and routing policy

## Features

- DistilBERT-based sensitivity classifier for prompt classification
- PII detection for emails, phone numbers, SSNs, and similar patterns
- Secret detection for API keys, tokens, and credentials
- Code detection to flag code-heavy inputs
- Risk scoring to rank the danger level of a request
- Policy-driven routing decisions:
  - `BLOCK` for secrets or high-risk content
  - `LOCAL` for confidential/internal or PII-heavy content
  - `CLOUD` for clearly public requests
- Interactive command-line interface (`python router.py`) for text and document analysis
- React/Vite chat interface with named chat history
- Image, webcam, and document attachments
- PDF/image OCR and TXT, DOCX, and XLSX extraction
- Combined scanning of the user question and attached file
- Risk and routing metadata shown for every assistant response
- Markdown-rendered assistant responses with headings, lists, tables, links,
  inline code, and code blocks
- Explicit user confirmation before any cloud request
- Local LLM integration through Ollama

## Project structure

```text
LLM_Router/
├── app/
│   ├── cloud_llm.py           # OpenRouter adapter (only after user confirmation)
│   └── local_llm.py           # Local Ollama integration (qwen2.5:3b)
├── backend/
│   └── main.py                # FastAPI API
├── datasets/                  # Dataset building, qwen labelling, merging
├── detectors/                 # PII, secret and code detectors
├── frontend/                  # React/Vite UI
├── ml/
│   ├── predict.py             # DistilBERT inference
│   ├── train_distilbert.py    # Training pipeline
│   └── RESULTS_v2.md          # Metrics of the current model
├── models/                    # Trained classifier (downloaded, not in git)
├── policy/policy_engine.py    # Routing policy
├── preprocessing/             # Document/OCR extraction and features
├── risk/risk_engine.py        # Risk scoring
├── scripts/download_model.py  # Fetches the trained classifier
├── router.py                  # Routing orchestration + command-line app
├── setup.ps1 / setup.sh       # One-step setup (Windows / macOS, Linux)
├── start-kavach.ps1 / .sh     # Start backend + frontend
├── stop-kavach.ps1 / .sh      # Stop them
├── .env.example               # Optional settings (cloud key)
└── requirements.txt
```

## How it works

The router follows this flow for both text and file requests:

1. Accepts a user question and optional document or image
2. Extracts and normalizes text from the attachment if needed
3. Combines the user question and extracted content
4. Runs deterministic detectors for PII, secrets, and code over the combined input
5. Classifies the text using the trained DistilBERT model
6. Calculates a risk score from the sensitivity label and detected indicators
7. Applies a policy decision:
   - `BLOCK`: do not process the request
   - `LOCAL`: keep processing on-device
   - `CLOUD`: route to a cloud LLM when safe
8. Returns the final result and response handling

## Quick start

### Windows (PowerShell)

```powershell
git clone https://github.com/Git-gautham/LLM_Router.git
cd LLM_Router
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\setup.ps1
.\start-kavach.ps1
```

### macOS / Linux

```bash
git clone https://github.com/Git-gautham/LLM_Router.git
cd LLM_Router
chmod +x setup.sh start-kavach.sh stop-kavach.sh
./setup.sh
./start-kavach.sh
```

The browser opens at `http://127.0.0.1:5173`. Stop everything with
`.\stop-kavach.ps1` (Windows) or `./stop-kavach.sh` (macOS/Linux).

## What setup does

`setup.ps1` / `setup.sh` can be run again at any time; each step skips what is
already done.

1. Checks free disk space.
2. Checks for Python 3.10+ (3.11 recommended), Node.js 20.19+, Ollama and
   Tesseract OCR. If one is missing it asks before installing it (winget on
   Windows, Homebrew on macOS, the official Ollama installer on Linux), or
   prints the download link.
3. Creates `venv` and installs `requirements.txt` (on Linux, CPU-only PyTorch
   to avoid the multi-GB CUDA download).
4. Installs the frontend packages (`npm ci`).
5. Starts Ollama if needed and pulls `qwen2.5:3b`.
6. Downloads the trained classifier from the GitHub Release `model-v2`
   (`scripts/download_model.py`, SHA-256 checked) into
   `models/distilbert_router_v2`. An existing model is never overwritten.
7. Creates `.env` from `.env.example` if there is none.
8. Prints a final check of what is OK and what is missing.

Options: `-Yes` / `--yes` installs missing tools without asking;
`-NoInstall` / `--no-install` never installs system tools; `-SkipOllamaPull`
(Windows) skips the Ollama model download.

## Requirements

| | |
|---|---|
| OS | Windows 10/11, macOS, or Linux |
| Python | 3.10+ (3.11 recommended) |
| Node.js | 20.19+ |
| Ollama | any recent version, with `qwen2.5:3b` |
| Tesseract OCR | optional; needed for images and scanned PDFs |
| Disk | about 6 GB free for a first setup (Python packages ~2.5 GB, Ollama model ~2 GB, classifier ~0.3 GB, frontend ~0.4 GB) |
| RAM | 8 GB minimum; 16 GB recommended (qwen2.5:3b and the classifier both run on CPU) |
| GPU | not needed |

Cloud answers are optional. They need an OpenRouter API key in `.env`
(see [Optional cloud routing](#optional-cloud-routing)).

## Running KAVACH

The web app consists of:

- FastAPI backend at `http://127.0.0.1:8000` (API docs at `/docs`)
- React/Vite frontend at `http://127.0.0.1:5173`

`start-kavach.ps1` opens a backend and a frontend terminal, waits for both and
opens the browser. `start-kavach.sh` runs both in the background with logs in
`logs/`. Both load settings from `.env`.

### Manual start

```powershell
# backend, from the project root (venv active)
python -m uvicorn backend.main:app --reload --host 127.0.0.1 --port 8000

# frontend, in a second terminal
cd frontend
npm run dev -- --host 127.0.0.1
```

### Command-line app

```bash
python router.py
```

It asks for a question and an optional document path, then prints the
sensitivity, risk score, routing decision and response.

Assistant responses are rendered as Markdown in the web interface, so
structured answers such as tables, numbered steps, emphasis, links, and code
examples display as formatted content instead of raw Markdown syntax.

## Troubleshooting

| Problem | Fix |
|---|---|
| `running scripts is disabled on this system` | Run `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` in that PowerShell window first. |
| A tool was installed but setup still says it is missing | Close and reopen the terminal (so PATH is refreshed), then run setup again. |
| `Ollama is not responding on port 11434` | Start the Ollama app (or `ollama serve`) and rerun setup. |
| Classifier download fails | Download `distilbert_router_v2.zip` from the repository's Releases page (tag `model-v2`) and run `python scripts/download_model.py --zip <path to zip>`. |
| `models/distilbert_router_v2 exists but has no complete model` | It holds only training checkpoints. Move the folder aside and run the download script again. |
| Backend or frontend did not start | Read the backend/frontend terminal (Windows) or `logs/backend.log` / `logs/frontend.log`. Port 8000 or 5173 may already be in use: run the stop script. |
| Images or scanned PDFs return no text | Install Tesseract OCR (setup offers it). |
| "Cloud routing is not configured" | Put your key in `.env` as `OPENROUTER_API_KEY=...` and restart KAVACH. |
| `npm ci` fails | Setup falls back to `npm install`. Delete `frontend/node_modules` to force a clean reinstall. |
| Answers are slow | Normal on CPU: local answers from `qwen2.5:3b` can take 10–60 s. |

### Supported attachments

The web app accepts:

- PDF, TXT, DOCX, and XLSX documents
- PNG and JPG/JPEG images
- Webcam photos

Images and scanned PDFs use OCR when needed. The question and extracted attachment text are scanned together, so sensitive information typed in the question cannot bypass PII or secret detection.

### Optional cloud routing

Public, low-risk prompts may be classified as `CLOUD`. KAVACH never sends them
to a cloud provider automatically. The response first shows a **Proceed to
cloud** button. Only after the user selects it does the backend make a cloud
request.

The initial adapter uses OpenRouter's OpenAI-compatible API. Configure it in
`.env` (created by setup from `.env.example`) before starting KAVACH:

```text
OPENROUTER_API_KEY=your-key
```

The adapter defaults to `liquid/lfm-3-1.7b:free` and tries
`google/gemma-4-26b-a4b-it:free` and `nvidia/nemotron-3.5-lightning:free` as
fallbacks. Set `OPENROUTER_MODEL` or `OPENROUTER_FALLBACK_MODELS` in
`.env` to override those defaults. Do not commit the API key.
Free model availability and rate limits can change, so verify them before
relying on a free tier.

Other providers worth considering are Google's Gemini API free tier, Groq's
developer free tier, and Hugging Face Inference Providers. Each requires its
own API key, quotas, and adapter; OpenRouter is the provider currently wired
into KAVACH.

## Training the model

The released classifier (`model-v2`) was trained as follows; metrics are in
[ml/RESULTS_v2.md](ml/RESULTS_v2.md) (test accuracy 0.861, macro-F1 0.864).
Retraining needs the generated datasets in `datasets/processed/`, which are not
in git (they contain personal data). Rebuild them first:

```bash
python datasets/build_sensitivity_dataset.py      # base splits + review queue
python datasets/label_with_qwen.py --limit 0      # label the queue with Ollama (hours; resumable)
python datasets/merge_dataset.py                  # merge qwen labels into the splits
python ml/train_distilbert.py                     # ~3 h on CPU, ~2 GB free disk needed
```

`train_distilbert.py` writes the model and test reports to
`models/distilbert_router_v2/`. `ml/predict.py` and the backend load that
folder when it contains a `config.json`, otherwise the older
`models/distilbert_router/checkpoint-24`. To switch back to an older model,
rename `models/distilbert_router_v2` and restart the backend.

## Current status

This project is a working prototype for privacy-aware LLM routing. It includes:

- local document/text analysis
- risk-aware classification and routing policy
- local model inference and local LLM answers through Ollama
- optional cloud answers through OpenRouter, sent only after the user confirms

## Example policy behavior

- `Public` text with no sensitive markers -> `CLOUD`
- `Internal` or `Confidential` content -> `LOCAL`
- PII detected -> `LOCAL`
- Secret or credential pattern detected -> `BLOCK`

## Notes

- The model is designed to detect sensitivity level, not to guarantee general-purpose redaction.
- The policy layer is intentionally conservative and favors local processing when uncertainty exists.
- For production use, consider adding stronger validation, logging, audit trails, and cloud provider integration.

## License

This project does not currently declare a license file. If you intend to distribute or reuse it publicly, add a suitable open-source license before sharing outside your immediate team.
