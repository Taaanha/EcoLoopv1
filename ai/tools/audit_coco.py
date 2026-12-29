"""Audit COCO instance datasets without modifying source files."""
from __future__ import annotations

import argparse
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

from PIL import Image, UnidentifiedImageError


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def audit(annotation_path: Path, image_root: Path) -> dict[str, Any]:
    data = json.loads(annotation_path.read_text(encoding="utf-8"))
    images = data.get("images", [])
    annotations = data.get("annotations", [])
    categories = data.get("categories", [])
    image_by_id = {item["id"]: item for item in images if "id" in item}
    ann_per_image: Counter[int] = Counter()
    class_instances: Counter[str] = Counter({item.get("name", str(item["id"])): 0 for item in categories})
    class_images: dict[str, set[int]] = defaultdict(set)
    invalid_polygon_annotations: list[int] = []
    unsupported_segmentation_annotations: list[int] = []
    missing_image_annotations: list[int] = []

    category_name = {item["id"]: item.get("name", str(item["id"])) for item in categories}
    for ann in annotations:
        image_id = ann.get("image_id")
        category_id = ann.get("category_id")
        if image_id not in image_by_id:
            missing_image_annotations.append(ann.get("id", -1))
        else:
            ann_per_image[image_id] += 1
        label = category_name.get(category_id, f"unknown:{category_id}")
        class_instances[label] += 1
        if image_id in image_by_id:
            class_images[label].add(image_id)
        seg = ann.get("segmentation")
        if isinstance(seg, list):
            if not seg or any(not isinstance(poly, list) or len(poly) < 6 or len(poly) % 2 for poly in seg):
                invalid_polygon_annotations.append(ann.get("id", -1))
        elif not isinstance(seg, dict):
            invalid_polygon_annotations.append(ann.get("id", -1))
        else:
            # RLE can be valid, but this project baseline currently trains from polygons.
            unsupported_segmentation_annotations.append(ann.get("id", -1))

    missing_images: list[str] = []
    corrupt_images: list[str] = []
    empty_images: list[str] = []
    image_hashes: dict[str, list[str]] = defaultdict(list)
    present_images = 0
    for item in images:
        relative = item.get("file_name")
        if not relative:
            missing_images.append(f"image_id={item.get('id')}: missing file_name")
            continue
        path = image_root / relative
        if not path.is_file():
            missing_images.append(relative)
            continue
        present_images += 1
        try:
            with Image.open(path) as image:
                image.verify()
            if ann_per_image[item.get("id")] == 0:
                empty_images.append(relative)
            image_hashes[sha256(path)].append(relative)
        except (UnidentifiedImageError, OSError, ValueError) as exc:
            corrupt_images.append(f"{relative}: {type(exc).__name__}")

    duplicates = [paths for paths in image_hashes.values() if len(paths) > 1]
    ids = [item.get("id") for item in images]
    annotation_ids = [item.get("id") for item in annotations]
    observed_counts = [class_instances[name] for name in category_name.values()]
    positive_counts = [count for count in observed_counts if count > 0]
    return {
        "annotation_file": str(annotation_path),
        "image_root": str(image_root),
        "images_declared": len(images),
        "images_present_and_readable": present_images - len(corrupt_images),
        "annotations": len(annotations),
        "categories": categories,
        "duplicate_image_ids": len(ids) - len(set(ids)),
        "duplicate_annotation_ids": len(annotation_ids) - len(set(annotation_ids)),
        "missing_images": missing_images,
        "corrupt_images": corrupt_images,
        "images_without_annotations": empty_images,
        "annotations_with_missing_image_reference": missing_image_annotations,
        "invalid_polygon_annotations": invalid_polygon_annotations,
        "rle_or_other_non_polygon_annotations": unsupported_segmentation_annotations,
        "class_instance_counts": dict(sorted(class_instances.items())),
        "class_image_counts": {label: len(ids) for label, ids in sorted(class_images.items())},
        "class_balance": {
            "classes": len(category_name),
            "classes_without_instances": [name for name in category_name.values() if class_instances[name] == 0],
            "min_nonzero_instances": min(positive_counts) if positive_counts else 0,
            "max_instances": max(positive_counts) if positive_counts else 0,
            "max_to_min_nonzero_ratio": (max(positive_counts) / min(positive_counts)) if positive_counts else None,
        },
        "exact_duplicate_image_groups": duplicates,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("annotations", type=Path)
    parser.add_argument("images_root", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    result = audit(args.annotations, args.images_root)
    payload = json.dumps(result, indent=2, ensure_ascii=False) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(payload, encoding="utf-8")
    print(payload, end="")


if __name__ == "__main__":
    main()
