"""
Download the trained KAVACH sensitivity classifier (DistilBERT v2)
from this repository's GitHub Release and unpack it into
models/distilbert_router_v2.

Usage (from the project root, with the venv's Python):
    python scripts/download_model.py
    python scripts/download_model.py --zip path/to/distilbert_router_v2.zip

An existing model folder is never overwritten. The download is
checked against a fixed SHA-256 before anything is unpacked.
"""

import argparse
import hashlib
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "models" / "distilbert_router_v2"

RELEASE_TAG = "model-v2"
ZIP_NAME = "distilbert_router_v2.zip"
URL = (
    "https://github.com/Git-gautham/LLM_Router/releases/download/"
    f"{RELEASE_TAG}/{ZIP_NAME}"
)
SHA256 = "358059999e70721358320e988508cdc1889b33ebf5b00e654bdd0c35d35cdd7e"
SIZE_BYTES = 247_204_017
REQUIRED = ["config.json", "model.safetensors", "tokenizer.json", "tokenizer_config.json"]


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, dest: Path) -> None:
    print(f"Downloading {url}")
    with urllib.request.urlopen(url) as response, dest.open("wb") as out:
        total = int(response.headers.get("Content-Length") or SIZE_BYTES)
        done = 0
        while True:
            chunk = response.read(1024 * 1024)
            if not chunk:
                break
            out.write(chunk)
            done += len(chunk)
            print(f"\r  {done / 1e6:7.1f} / {total / 1e6:.1f} MB", end="", flush=True)
    print()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--zip", type=Path, help="use a zip you already have")
    args = parser.parse_args()

    if (TARGET / "config.json").is_file() and (TARGET / "model.safetensors").is_file():
        print(f"Model already present at {TARGET}; nothing to do.")
        return 0

    if TARGET.exists() and any(TARGET.iterdir()):
        print(
            f"{TARGET} exists but has no complete model (for example only "
            "training checkpoints). Not touching it. Move it aside and run "
            "this script again."
        )
        return 1

    free = shutil.disk_usage(ROOT).free
    if free < 2 * SIZE_BYTES:
        print(f"Not enough free disk space: need ~{2 * SIZE_BYTES / 1e6:.0f} MB, have {free / 1e6:.0f} MB.")
        return 1

    # models/ is not in git, so it does not exist in a fresh clone.
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / "models") as tmp:
        tmp = Path(tmp)
        zip_path = args.zip
        if zip_path is None:
            zip_path = tmp / ZIP_NAME
            try:
                download(URL, zip_path)
            except Exception as exc:  # noqa: BLE001
                print(f"Download failed: {exc}")
                print(f"Download {URL} by hand and run: python scripts/download_model.py --zip <file>")
                return 1

        actual = sha256_of(zip_path)
        if actual != SHA256:
            print(f"SHA-256 mismatch.\n  expected {SHA256}\n  got      {actual}")
            return 1
        print("SHA-256 OK")

        unpack = tmp / "unpacked"
        with zipfile.ZipFile(zip_path) as archive:
            names = set(archive.namelist())
            missing = [n for n in REQUIRED if n not in names]
            if missing:
                print(f"Zip is missing: {', '.join(missing)}")
                return 1
            for name in REQUIRED:
                archive.extract(name, unpack)

        TARGET.mkdir(parents=True, exist_ok=True)
        for name in REQUIRED:
            shutil.move(str(unpack / name), str(TARGET / name))

    print(f"Model installed at {TARGET}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
