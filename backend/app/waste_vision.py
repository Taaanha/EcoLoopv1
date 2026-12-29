"""Lazy Hugging Face ViT adapter for waste photos.

Weights are downloaded on the first classification request into the standard
Hugging Face cache. The module keeps one model bundle for the lifetime of the
FastAPI process.
"""
from __future__ import annotations

from contextlib import nullcontext
from dataclasses import dataclass
from io import BytesIO
from threading import Lock
from typing import Any, Callable

from PIL import Image, UnidentifiedImageError

MODEL_ID = "watersplash/waste-classification"
SUPPORTED_PIL_FORMATS = {"JPEG", "PNG", "WEBP"}
CONFIDENCE_THRESHOLD = 0.70

# Keep model labels visible separately from the app's current category values.
MODEL_TO_ECOLOOP = {
    "biological": "Organic",
    "brown-grass": "Organic",
    "plastic": "Recyclable",
    "paper": "Recyclable",
    "cardboard": "Recyclable",
    "metal": "Recyclable",
    "trash": "Non-recyclable",
}


class InvalidImageError(ValueError):
    pass


class UnsupportedImageError(ValueError):
    pass


class ModelUnavailableError(RuntimeError):
    pass


def map_model_category(label: str) -> str | None:
    """Return only defensible mappings; special items stay unmapped for review."""
    return MODEL_TO_ECOLOOP.get(label.strip().casefold())


@dataclass
class ModelBundle:
    processor: Any
    model: Any
    torch: Any


def _load_huggingface_bundle() -> ModelBundle:
    try:
        import torch
        from transformers import AutoImageProcessor, AutoModelForImageClassification

        # from_pretrained uses and populates Hugging Face's regular local cache.
        processor = AutoImageProcessor.from_pretrained(MODEL_ID)
        model = AutoModelForImageClassification.from_pretrained(MODEL_ID)
        model.eval()
        return ModelBundle(processor=processor, model=model, torch=torch)
    except Exception as exc:
        raise ModelUnavailableError(
            "The waste vision model could not be loaded. Check that torch and "
            "transformers are installed and that Hugging Face is reachable on "
            "the first request."
        ) from exc


class VisionTransformerClassifier:
    def __init__(
        self,
        loader: Callable[[], ModelBundle] = _load_huggingface_bundle,
        confidence_threshold: float = CONFIDENCE_THRESHOLD,
    ):
        self._loader = loader
        self._confidence_threshold = confidence_threshold
        self._bundle: ModelBundle | None = None
        self._load_lock = Lock()
        self._inference_lock = Lock()

    def _get_bundle(self) -> ModelBundle:
        if self._bundle is None:
            with self._load_lock:
                if self._bundle is None:
                    self._bundle = self._loader()
        return self._bundle

    @staticmethod
    def _decode_image(image_bytes: bytes) -> Image.Image:
        try:
            with Image.open(BytesIO(image_bytes)) as probe:
                if probe.format not in SUPPORTED_PIL_FORMATS:
                    raise UnsupportedImageError("Upload a JPEG, PNG, or WebP image.")
                probe.verify()
            with Image.open(BytesIO(image_bytes)) as image:
                return image.convert("RGB")
        except UnsupportedImageError:
            raise
        except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError) as exc:
            raise InvalidImageError("The uploaded file is not a valid supported image.") from exc

    def classify(self, image_bytes: bytes, manual_category: str | None = None) -> dict:
        image = self._decode_image(image_bytes)
        try:
            bundle = self._get_bundle()
            with self._inference_lock:
                inputs = bundle.processor(images=image, return_tensors="pt")
                inference_context = getattr(bundle.torch, "inference_mode", nullcontext)
                with inference_context():
                    logits = bundle.model(**inputs).logits
                    probabilities = bundle.torch.softmax(logits, dim=-1)[0]
                if hasattr(probabilities, "tolist"):
                    probabilities = probabilities.tolist()
                index = max(range(len(probabilities)), key=probabilities.__getitem__)
                confidence = float(probabilities[index])
                label_map = bundle.model.config.id2label
                label = str(label_map.get(index, label_map.get(str(index), f"class_{index}")))
        except ModelUnavailableError:
            raise
        except Exception as exc:
            raise ModelUnavailableError("Waste image inference failed. Please retry or choose a category manually.") from exc

        mapped = map_model_category(label)
        return {
            "mode": "vision_transformer",
            "model": MODEL_ID,
            "model_category": label,
            "confidence": round(confidence, 6),
            "ecoloop_category": mapped,
            "mapping_status": "mapped" if mapped else "unmapped_manual_choice_required",
            "requires_manual_confirmation": mapped is None or confidence < self._confidence_threshold,
            "manual_category": manual_category,
            "message": "Model prediction is advisory. Review the category before saving.",
        }


_classifier: VisionTransformerClassifier | None = None
_classifier_lock = Lock()


def get_vision_classifier() -> VisionTransformerClassifier:
    global _classifier
    if _classifier is None:
        with _classifier_lock:
            if _classifier is None:
                _classifier = VisionTransformerClassifier()
    return _classifier


def set_vision_classifier_for_testing(classifier: VisionTransformerClassifier | None) -> None:
    """Replace/reset process singleton in unit tests."""
    global _classifier
    with _classifier_lock:
        _classifier = classifier
