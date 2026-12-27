"""
Merge the qwen-labelled review rows into the train/val/test splits.

Usage (from the project root):
    python datasets/merge_dataset.py

Reads:
    datasets/processed/sensitivity_dataset_{train,val,test}.csv
    datasets/processed/review_queue_qwen.csv
Writes:
    datasets/processed/merged/sensitivity_dataset_{train,val,test}.csv

It works with however many rows qwen has labelled so far, so it can be
re-run after more labelling. The PII/secret safety rule from
label_with_qwen.py is applied here too, so rows saved by an unfinished
labelling run are also checked.
"""

import hashlib
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from detectors.pii_detector import detect_pii
from detectors.secret_detector import detect_secrets

PROCESSED = ROOT / "datasets" / "processed"
QWEN_FILE = PROCESSED / "review_queue_qwen.csv"
MERGED_DIR = PROCESSED / "merged"

LABELS = ["Public", "Internal", "Confidential", "Secret"]
SPLITS = ["train", "val", "test"]


def final_label(row: pd.Series) -> str | None:
    raw = str(row.get("qwen_label_raw", row.get("qwen_label", "")))
    if raw not in LABELS:
        return None  # ERROR or not labelled yet

    text = str(row["text"])

    if detect_secrets(text)["has_secret"]:
        return "Secret"

    # PII Shield marked these rows as containing PII.
    source_has_pii = row.get("source") == "pii_shield" and row.get("label") == "Confidential"

    if raw == "Public" and (source_has_pii or detect_pii(text)["has_pii"]):
        return "Confidential"

    return raw


def split_for(text_hash: str) -> str:
    """Stable 80/10/10 split: a row always lands in the same split."""
    bucket = int(hashlib.sha256(str(text_hash).encode()).hexdigest(), 16) % 10
    return "test" if bucket == 0 else "val" if bucket == 1 else "train"


def main() -> None:
    base = {
        split: pd.read_csv(PROCESSED / f"sensitivity_dataset_{split}.csv", encoding="utf-8-sig")
        for split in SPLITS
    }

    qwen = pd.read_csv(QWEN_FILE, encoding="utf-8-sig")
    qwen["label"] = qwen.apply(final_label, axis=1)
    skipped = qwen["label"].isna().sum()
    qwen = qwen.dropna(subset=["label"]).copy()
    qwen["source"] = qwen["source"].astype(str) + "_qwen"
    qwen["split"] = qwen["text_hash"].map(split_for)

    # Never let the same text appear in two splits.
    existing = set()
    for frame in base.values():
        existing |= set(frame["text"].astype(str).str.casefold())
    qwen = qwen[~qwen["text"].astype(str).str.casefold().isin(existing)]

    MERGED_DIR.mkdir(parents=True, exist_ok=True)
    columns = ["text", "label", "source"]

    print(f"qwen rows used: {len(qwen):,} (skipped, not labelled or ERROR: {skipped:,})\n")

    for split in SPLITS:
        merged = pd.concat(
            [base[split][columns], qwen.loc[qwen["split"] == split, columns]],
            ignore_index=True,
        ).sample(frac=1, random_state=42)

        out = MERGED_DIR / f"sensitivity_dataset_{split}.csv"
        merged.to_csv(out, index=False, encoding="utf-8-sig")

        print(f"{split}: {len(merged):,} rows -> {out}")
        print(merged["label"].value_counts().reindex(LABELS, fill_value=0).to_string(), "\n")


if __name__ == "__main__":
    main()
