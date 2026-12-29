from contextlib import nullcontext
from io import BytesIO
from types import SimpleNamespace
import sys

import pytest
from PIL import Image

from app.waste_vision import (
    InvalidImageError,
    ModelBundle,
    UnsupportedImageError,
    VisionTransformerClassifier,
    _load_huggingface_bundle,
    map_model_category,
)


def png_bytes():
    buffer = BytesIO()
    Image.new("RGB", (12, 8), (25, 120, 40)).save(buffer, format="PNG")
    return buffer.getvalue()


class FakeTorch:
    inference_mode = staticmethod(nullcontext)

    @staticmethod
    def softmax(logits, dim):
        return logits


class FakeProcessor:
    def __call__(self, *, images, return_tensors):
        assert images.mode == "RGB"
        assert return_tensors == "pt"
        return {"pixels": "processed"}


class FakeModel:
    config = SimpleNamespace(id2label={0: "Biological", 1: "Plastic"})

    def eval(self):
        return self

    def __call__(self, **inputs):
        assert inputs == {"pixels": "processed"}
        return SimpleNamespace(logits=[[0.08, 0.92]])


def test_category_mapping_is_conservative_for_special_materials():
    assert map_model_category("Biological") == "Organic"
    assert map_model_category("Brown-grass") == "Organic"
    assert map_model_category("Plastic") == "Recyclable"
    assert map_model_category("Paper") == "Recyclable"
    assert map_model_category("Metal") == "Recyclable"
    assert map_model_category("Trash") == "Non-recyclable"
    for special in ("Battery", "Green-Glass", "White-Glass", "Clothes", "Shoes"):
        assert map_model_category(special) is None


def test_model_loads_once_and_returns_prediction_structure():
    calls = []

    def loader():
        calls.append("load")
        return ModelBundle(FakeProcessor(), FakeModel(), FakeTorch())

    classifier = VisionTransformerClassifier(loader=loader)
    first = classifier.classify(png_bytes())
    second = classifier.classify(png_bytes())
    assert calls == ["load"]
    assert first["model_category"] == "Plastic"
    assert first["confidence"] == pytest.approx(0.92)
    assert first["ecoloop_category"] == "Recyclable"
    assert first["mode"] == "vision_transformer"
    assert first["requires_manual_confirmation"] is False
    assert second == first


def test_huggingface_loader_uses_auto_classes_without_downloading(monkeypatch):
    calls = []

    class AutoImageProcessor:
        @classmethod
        def from_pretrained(cls, model_id):
            calls.append(("processor", model_id))
            return FakeProcessor()

    class AutoModelForImageClassification:
        @classmethod
        def from_pretrained(cls, model_id):
            calls.append(("model", model_id))
            return FakeModel()

    monkeypatch.setitem(sys.modules, "torch", FakeTorch())
    monkeypatch.setitem(sys.modules, "transformers", SimpleNamespace(
        AutoImageProcessor=AutoImageProcessor,
        AutoModelForImageClassification=AutoModelForImageClassification,
    ))
    bundle = _load_huggingface_bundle()
    assert isinstance(bundle.processor, FakeProcessor)
    assert isinstance(bundle.model, FakeModel)
    assert calls == [
        ("processor", "watersplash/waste-classification"),
        ("model", "watersplash/waste-classification"),
    ]


def test_low_confidence_and_unmapped_output_require_manual_choice():
    class LowConfidenceModel(FakeModel):
        config = SimpleNamespace(id2label={0: "Green-Glass", 1: "Plastic"})

        def __call__(self, **inputs):
            return SimpleNamespace(logits=[[0.55, 0.45]])

    classifier = VisionTransformerClassifier(
        loader=lambda: ModelBundle(FakeProcessor(), LowConfidenceModel(), FakeTorch())
    )
    prediction = classifier.classify(png_bytes())
    assert prediction["model_category"] == "Green-Glass"
    assert prediction["ecoloop_category"] is None
    assert prediction["requires_manual_confirmation"] is True


def test_invalid_and_unsupported_images_are_distinct():
    classifier = VisionTransformerClassifier(loader=lambda: pytest.fail("model should not load"))
    with pytest.raises(InvalidImageError):
        classifier.classify(b"not an image")
    buffer = BytesIO()
    Image.new("RGB", (3, 3)).save(buffer, format="GIF")
    with pytest.raises(UnsupportedImageError):
        classifier.classify(buffer.getvalue())
