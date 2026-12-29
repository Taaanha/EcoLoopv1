import json
from pathlib import Path
from zipfile import ZipFile

from PIL import Image

from ai.tools.audit_coco import audit
from ai.tools.train_maskrcnn import make_split
from ai.tools.safe_extract import extract


def test_audit_reports_counts_missing_corrupt_duplicates_and_bad_polygons(tmp_path: Path):
    images = tmp_path / "images"
    images.mkdir()
    Image.new("RGB", (16, 12), "white").save(images / "ok.jpg")
    (images / "bad.jpg").write_bytes(b"not an image")
    (images / "duplicate.jpg").write_bytes((images / "ok.jpg").read_bytes())
    annotations = {
        "images": [
            {"id": 1, "file_name": "ok.jpg"},
            {"id": 2, "file_name": "duplicate.jpg"},
            {"id": 3, "file_name": "bad.jpg"},
            {"id": 4, "file_name": "missing.jpg"},
        ],
        "categories": [{"id": 7, "name": "Plastic"}],
        "annotations": [
            {"id": 10, "image_id": 1, "category_id": 7, "segmentation": [[1, 1, 8, 1, 8, 8]]},
            {"id": 11, "image_id": 2, "category_id": 7, "segmentation": [[1, 1, 4]]},
            {"id": 12, "image_id": 99, "category_id": 7, "segmentation": []},
        ],
    }
    annotation_path = tmp_path / "instances.json"
    annotation_path.write_text(json.dumps(annotations), encoding="utf-8")

    report = audit(annotation_path, images)

    assert report["images_declared"] == 4
    assert report["annotations"] == 3
    assert report["missing_images"] == ["missing.jpg"]
    assert report["corrupt_images"] == ["bad.jpg: UnidentifiedImageError"]
    assert report["invalid_polygon_annotations"] == [11, 12]
    assert report["annotations_with_missing_image_reference"] == [12]
    assert report["exact_duplicate_image_groups"] == [["ok.jpg", "duplicate.jpg"]]
    assert report["class_instance_counts"] == {"Plastic": 3}
    assert report["class_balance"]["min_nonzero_instances"] == 3
    assert report["class_balance"]["max_to_min_nonzero_ratio"] == 1.0


def test_split_is_reproducible_and_keeps_exact_duplicates_together(tmp_path: Path):
    root = tmp_path / "images"
    root.mkdir()
    Image.new("RGB", (8, 8), "red").save(root / "a.jpg")
    (root / "b.jpg").write_bytes((root / "a.jpg").read_bytes())
    Image.new("RGB", (8, 8), "blue").save(root / "c.jpg")
    Image.new("RGB", (8, 8), "green").save(root / "d.jpg")
    data = {"images": [
        {"id": 1, "file_name": "a.jpg"}, {"id": 2, "file_name": "b.jpg"},
        {"id": 3, "file_name": "c.jpg"}, {"id": 4, "file_name": "d.jpg"},
    ]}
    ratios = {"train": 0.5, "validation": 0.25, "test": 0.25}

    first = make_split(data, root, seed=17, ratios=ratios)
    second = make_split(data, root, seed=17, ratios=ratios)

    assert first == second
    assert set(first["train"]) | set(first["validation"]) | set(first["test"]) == {1, 2, 3, 4}
    assert sum(1 in first[name] for name in first) == 1
    assert any({1, 2}.issubset(first[name]) for name in first)


def test_safe_extract_rejects_traversal_and_existing_files(tmp_path: Path):
    malicious = tmp_path / "bad.zip"
    with ZipFile(malicious, "w") as zipped:
        zipped.writestr("../escape.txt", "no")
    try:
        extract(malicious, tmp_path / "out")
    except ValueError as exc:
        assert "unsafe ZIP member" in str(exc)
    else:
        raise AssertionError("archive traversal must be rejected")

    good = tmp_path / "good.zip"
    with ZipFile(good, "w") as zipped:
        zipped.writestr("dataset/label.txt", "ok")
    destination = tmp_path / "existing"
    destination.mkdir()
    (destination / "keep.txt").write_text("existing", encoding="utf-8")
    try:
        extract(good, destination)
    except FileExistsError:
        pass
    else:
        raise AssertionError("non-empty destination must not be overwritten")
