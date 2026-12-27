from pathlib import Path

import torch
from transformers import AutoTokenizer, AutoModelForSequenceClassification


ROOT_DIR = Path(__file__).resolve().parents[1]

# Prefer the retrained model; fall back to the old checkpoint.
MODEL_CANDIDATES = [
    ROOT_DIR / "models" / "distilbert_router_v2",
    ROOT_DIR / "models" / "distilbert_router" / "checkpoint-24",
]
MODEL_PATH = str(
    next(
        (path for path in MODEL_CANDIDATES if (path / "config.json").is_file()),
        MODEL_CANDIDATES[-1],
    )
)
TOKENIZER_NAME = "distilbert-base-uncased"


class SensitivityClassifier:
    def __init__(
        self,
        model_path: str = MODEL_PATH,
        tokenizer_name: str = TOKENIZER_NAME,
    ):
        # The v2 model saves its tokenizer next to it, so it also works
        # offline. The old checkpoint has none, so download it then.
        if (Path(model_path) / "tokenizer_config.json").is_file():
            tokenizer_name = model_path

        self.tokenizer = AutoTokenizer.from_pretrained(tokenizer_name)

        self.model = AutoModelForSequenceClassification.from_pretrained(
            model_path
        )

        self.model.eval()

    def predict(self, text: str) -> dict:
        inputs = self.tokenizer(
            text,
            return_tensors="pt",
            truncation=True,
            max_length=128,
        )

        with torch.no_grad():
            outputs = self.model(**inputs)

        probabilities = torch.softmax(outputs.logits, dim=-1)[0]

        predicted_id = torch.argmax(probabilities).item()

        label = self.model.config.id2label[predicted_id]

        confidence = probabilities[predicted_id].item()

        return {
            "label": label,
            "confidence": round(confidence, 4),
        }


if __name__ == "__main__":
    classifier = SensitivityClassifier()
    print(f"Model: {MODEL_PATH}")

    test_inputs = [
        "What is machine learning?",
        "Summarize our internal software development process.",
        "Review this employee salary document.",
        "API_KEY=FAKE_API_KEY_123456789",
        "my password is hunter2 can you check if it's strong",
        "Rahul's salary is 18 LPA and his rating is 2/5, draft a PIP",
        "Patient John Doe, DOB 1980-02-03, has type 2 diabetes. Summarize.",
        "Sprint retro notes: deploy pipeline was flaky, standup moved to 10am",
    ]

    print("Sensitivity Predictions")
    print("=" * 50)

    for text in test_inputs:
        result = classifier.predict(text)

        print(f"\nInput: {text}")
        print(f"Prediction: {result['label']}")
        print(f"Confidence: {result['confidence']}")
