"""Existing classifier-provider boundary, backed by the lazy ViT adapter."""
from typing import Protocol

from .waste_vision import get_vision_classifier


class WasteClassifier(Protocol):
    def classify(self, image_bytes: bytes, manual_category: str | None = None) -> dict: ...


def get_classifier() -> WasteClassifier:
    """Return the process-wide classifier; model weights load on first use."""
    return get_vision_classifier()
