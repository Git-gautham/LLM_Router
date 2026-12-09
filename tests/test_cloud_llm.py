import os
import unittest
from unittest.mock import Mock, patch

from app.cloud_llm import ask_cloud_llm


class AskCloudLlmTests(unittest.TestCase):
    @patch.dict(os.environ, {"OPENROUTER_API_KEY": "test-key"}, clear=True)
    @patch("app.cloud_llm.requests.post")
    def test_404_model_falls_back_to_next_configured_model(self, post):
        unavailable = Mock(ok=False, status_code=404, text="model unavailable")
        success = Mock(
            ok=True,
            json=lambda: {"choices": [{"message": {"content": "answer"}}]},
        )
        post.side_effect = (unavailable, success)

        answer, model = ask_cloud_llm("hello")

        self.assertEqual(answer, "answer")
        self.assertEqual(model, "google/gemma-4-26b-a4b-it:free")
        self.assertEqual(post.call_count, 2)
