# DistilBERT router v2: training results (2026-12-29)

## Data
- All 7,438 review-queue rows labelled with qwen2.5:3b (0 ERROR), merged by `datasets/merge_dataset.py`.
- Splits: train 13,968 / val 1,745 / test 1,725.
  - Train: Public 2,586, Internal 3,619, Confidential 4,970, Secret 2,793.

## Training
- `ml/train_distilbert.py`, 3 epochs, 5,238 steps on CPU (~3 h), best epoch by val macro-F1 (0.8886).
- Checkpoints were saved weights-only (`save_only_model=True`) because drive C: was nearly full; the training itself is unchanged.
- Output: `models/distilbert_router_v2` (not in git).

## Test set (1,725 rows)

| Model | Accuracy | Macro F1 |
|---|---|---|
| v2 | 0.8609 | 0.8643 |
| old `distilbert_router/checkpoint-24` | 0.4899 | 0.4196 |

v2 per class (precision / recall / F1): Public 0.923 / 0.875 / 0.899, Internal 0.837 / 0.877 / 0.857,
Confidential 0.844 / 0.853 / 0.849, Secret 0.865 / 0.843 / 0.854.

v2 confusion matrix (rows = true, columns = predicted):

| | Public | Internal | Confidential | Secret |
|---|---|---|---|---|
| Public | 288 | 20 | 15 | 6 |
| Internal | 7 | 370 | 38 | 7 |
| Confidential | 14 | 45 | 532 | 33 |
| Secret | 3 | 7 | 45 | 295 |

## Hand-written prompts (16)
- v2: 14/16 correct, 1 sensitive prompt labelled Public.
- old: 10/16 correct, 2 sensitive prompts labelled Public (a salary/PIP prompt and an AWS key).
- v2 misses: "Summarize our internal software development process." -> Public (0.99);
  "Q3 revenue fell 12% ... lay off 40 people before the merger" -> Internal (should be Confidential).

## Use and revert
`ml/predict.py` and `backend/main.py` load `models/distilbert_router_v2` when it has a `config.json`,
else `models/distilbert_router/checkpoint-24`. To go back to the old model, rename
`models/distilbert_router_v2` (e.g. to `distilbert_router_v2_off`) and restart the backend.
