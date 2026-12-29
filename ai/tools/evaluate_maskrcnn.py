"""Evaluate a trained checkpoint on a COCO held-out split (box + mask AP)."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import torch
from pycocotools import mask as mask_utils
from pycocotools.coco import COCO
from pycocotools.cocoeval import COCOeval
from torch.utils.data import DataLoader

from ai.tools.train_maskrcnn import CocoPolygonDataset, build_model, collate


def encode_results(model, loader, device, labels_to_categories, score_threshold: float):
    rows = []
    model.eval()
    with torch.inference_mode():
        for images, targets in loader:
            outputs = model([image.to(device) for image in images])
            for output, target in zip(outputs, targets):
                image_id = int(target["image_id"])
                boxes = output["boxes"].cpu().numpy()
                labels = output["labels"].cpu().numpy()
                scores = output["scores"].cpu().numpy()
                masks = output["masks"].cpu().numpy()
                for box, label, score, mask in zip(boxes, labels, scores, masks):
                    category_id = labels_to_categories.get(int(label))
                    if category_id is None or float(score) < score_threshold:
                        continue
                    x1, y1, x2, y2 = [float(value) for value in box]
                    binary = np.asfortranarray((mask[0] >= 0.5).astype(np.uint8))
                    encoded = mask_utils.encode(binary)
                    encoded["counts"] = encoded["counts"].decode("ascii")
                    rows.append({
                        "image_id": image_id,
                        "category_id": category_id,
                        "bbox": [x1, y1, max(0.0, x2 - x1), max(0.0, y2 - y1)],
                        "score": float(score),
                        "segmentation": encoded,
                    })
    return rows


def summarize(coco: COCO, results: list[dict], split_name: str) -> dict:
    output = {"split": split_name, "predictions": len(results)}
    if not results:
        output["error"] = "The model returned no predictions at the configured score threshold."
        return output
    detections = coco.loadRes(results)
    by_class = {}
    for iou_type in ("bbox", "segm"):
        evaluator = COCOeval(coco, detections, iou_type)
        evaluator.evaluate()
        evaluator.accumulate()
        evaluator.summarize()
        output[iou_type] = {
            "mAP_50_95": float(evaluator.stats[0]),
            "mAP_50": float(evaluator.stats[1]),
            "mAP_75": float(evaluator.stats[2]),
            "AR_100": float(evaluator.stats[8]),
        }
        precision = evaluator.eval["precision"]  # IoU, recall, category, area, maxDet
        recall = evaluator.eval["recall"]
        for class_index, category_id in enumerate(evaluator.params.catIds):
            valid_precision = precision[0, :, class_index, 0, -1]
            valid_precision = valid_precision[valid_precision >= 0]
            value_precision = float(valid_precision.mean()) if valid_precision.size else 0.0
            value_recall = float(recall[0, class_index, 0, -1])
            entry = by_class.setdefault(str(category_id), {"name": coco.cats[category_id]["name"]})
            entry[f"{iou_type}_precision_at_iou_0_50"] = value_precision
            entry[f"{iou_type}_recall_at_iou_0_50"] = value_recall
    output["per_class"] = by_class
    return output


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("annotations", type=Path)
    parser.add_argument("images_root", type=Path)
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("split_file", type=Path)
    parser.add_argument("--split", choices=("validation", "test"), default="test")
    parser.add_argument("--score-threshold", type=float, default=0.001)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()

    data = json.loads(args.annotations.read_text(encoding="utf-8"))
    split_doc = json.loads(args.split_file.read_text(encoding="utf-8"))
    checkpoint = torch.load(args.checkpoint, map_location="cpu", weights_only=False)
    if checkpoint["annotation_sha256"] != split_doc["annotation_sha256"]:
        raise ValueError("checkpoint and split file refer to different annotations")
    dataset = CocoPolygonDataset(data, args.images_root, split_doc["image_ids"][args.split])
    loader = DataLoader(dataset, batch_size=1, shuffle=False, num_workers=0, collate_fn=collate)
    config = checkpoint["config"]
    model = build_model(len(checkpoint["category_ids"]) + 1, config["min_image_size"],
                        config["max_image_size"], pretrained=False)
    model.load_state_dict(checkpoint["state_dict"])
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    model.to(device)
    labels_to_categories = {index + 1: category_id for index, category_id in enumerate(checkpoint["category_ids"])}
    results = encode_results(model, loader, device, labels_to_categories, args.score_threshold)
    coco = COCO(str(args.annotations))
    report = summarize(coco, results, args.split)
    report["checkpoint"] = str(args.checkpoint)
    report["test_images"] = len(dataset)
    report["device"] = str(device)
    payload = json.dumps(report, indent=2, ensure_ascii=False) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(payload, encoding="utf-8")
    print(payload, end="")


if __name__ == "__main__":
    main()
