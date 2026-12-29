"""Train a reproducible TorchVision Mask R-CNN baseline on COCO polygons."""
from __future__ import annotations

import argparse
import hashlib
import json
import random
import time
from collections import defaultdict
from pathlib import Path
from typing import Any

import numpy as np
import torch
from PIL import Image, ImageDraw
from torch.utils.data import DataLoader, Dataset
from torchvision.models.detection import MaskRCNN_ResNet50_FPN_Weights, maskrcnn_resnet50_fpn
from torchvision.models.detection.faster_rcnn import FastRCNNPredictor
from torchvision.models.detection.mask_rcnn import MaskRCNNPredictor
from torchvision.transforms.functional import to_tensor


def file_hash(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def make_split(data: dict[str, Any], image_root: Path, seed: int, ratios: dict[str, float]) -> dict[str, list[int]]:
    """Create a deterministic split that keeps exact duplicate files together."""
    if abs(sum(ratios.values()) - 1.0) > 1e-8:
        raise ValueError("split ratios must sum to 1")
    images = data["images"]
    hash_groups: dict[str, list[int]] = defaultdict(list)
    for item in images:
        path = image_root / item["file_name"]
        hash_groups[file_hash(path)].append(item["id"])
    groups = list(hash_groups.values())
    random.Random(seed).shuffle(groups)
    names = list(ratios)
    totals = {name: 0 for name in names}
    target = {name: len(images) * ratios[name] for name in names}
    output: dict[str, list[int]] = {name: [] for name in names}
    for group in groups:
        remaining = [name for name in names if totals[name] < target[name]]
        destination = min(remaining or names, key=lambda name: totals[name] / max(target[name], 1))
        output[destination].extend(group)
        totals[destination] += len(group)
    for values in output.values():
        values.sort()
    return output


class CocoPolygonDataset(Dataset):
    def __init__(self, data: dict[str, Any], root: Path, image_ids: list[int], max_images: int | None = None):
        self.data = data
        self.root = root
        self.image_ids = image_ids[:max_images] if max_images else image_ids
        self.images = {item["id"]: item for item in data["images"]}
        self.annotations: dict[int, list[dict[str, Any]]] = defaultdict(list)
        for ann in data["annotations"]:
            if not ann.get("iscrowd", 0):
                self.annotations[ann["image_id"]].append(ann)
        category_ids = sorted(item["id"] for item in data["categories"])
        self.category_map = {category_id: index + 1 for index, category_id in enumerate(category_ids)}

    def __len__(self) -> int:
        return len(self.image_ids)

    def __getitem__(self, index: int):
        image_id = self.image_ids[index]
        meta = self.images[image_id]
        path = self.root / meta["file_name"]
        with Image.open(path) as source:
            image = source.convert("RGB")
        width, height = image.size
        masks, boxes, labels = [], [], []
        for ann in self.annotations.get(image_id, []):
            segmentation = ann.get("segmentation")
            if not isinstance(segmentation, list):
                continue
            mask_image = Image.new("1", (width, height), 0)
            painter = ImageDraw.Draw(mask_image)
            for polygon in segmentation:
                if isinstance(polygon, list) and len(polygon) >= 6 and len(polygon) % 2 == 0:
                    painter.polygon(list(zip(polygon[0::2], polygon[1::2])), fill=1)
            mask = np.asarray(mask_image, dtype=np.uint8)
            if not mask.any():
                continue
            x, y, box_width, box_height = ann["bbox"]
            x1, y1 = max(0.0, x), max(0.0, y)
            x2, y2 = min(float(width), x + box_width), min(float(height), y + box_height)
            if x2 <= x1 or y2 <= y1:
                continue
            masks.append(mask)
            boxes.append([x1, y1, x2, y2])
            labels.append(self.category_map[ann["category_id"]])
        if masks:
            mask_tensor = torch.as_tensor(np.stack(masks), dtype=torch.uint8)
            box_tensor = torch.as_tensor(boxes, dtype=torch.float32)
            label_tensor = torch.as_tensor(labels, dtype=torch.int64)
        else:
            mask_tensor = torch.zeros((0, height, width), dtype=torch.uint8)
            box_tensor = torch.zeros((0, 4), dtype=torch.float32)
            label_tensor = torch.zeros((0,), dtype=torch.int64)
        target = {
            "boxes": box_tensor,
            "labels": label_tensor,
            "masks": mask_tensor,
            "image_id": torch.tensor(image_id),
            "area": (box_tensor[:, 2] - box_tensor[:, 0]) * (box_tensor[:, 3] - box_tensor[:, 1]),
            "iscrowd": torch.zeros((len(labels),), dtype=torch.int64),
        }
        return to_tensor(image), target


def collate(batch):
    return tuple(zip(*batch))


def build_model(num_classes: int, min_size: int, max_size: int, pretrained: bool = True):
    model = maskrcnn_resnet50_fpn(
        weights=MaskRCNN_ResNet50_FPN_Weights.DEFAULT if pretrained else None,
        weights_backbone=None,
        min_size=min_size,
        max_size=max_size,
    )
    box_features = model.roi_heads.box_predictor.cls_score.in_features
    model.roi_heads.box_predictor = FastRCNNPredictor(box_features, num_classes)
    mask_features = model.roi_heads.mask_predictor.conv5_mask.in_channels
    model.roi_heads.mask_predictor = MaskRCNNPredictor(mask_features, 256, num_classes)
    return model


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("annotations", type=Path)
    parser.add_argument("images_root", type=Path)
    parser.add_argument("--config", type=Path, default=Path("ai/configs/taco_maskrcnn_cpu_baseline.json"))
    parser.add_argument("--split-file", type=Path, default=Path("ai/datasets/splits/taco_seed20261225.json"))
    parser.add_argument("--output", type=Path, default=Path("ai/models/taco-maskrcnn-baseline.pt"))
    parser.add_argument("--max-train-images", type=int, help="Optional smoke-test cap; never use for final evaluation")
    parser.add_argument("--pretrained", action="store_true", help="Use the default TorchVision COCO checkpoint")
    parser.add_argument("--confirm-pretrained-license", action="store_true",
                        help="Confirm the model checkpoint's applicable dataset/model terms were reviewed")
    parser.add_argument("--epochs", type=int, help="Override configured epochs (useful for smoke tests)")
    args = parser.parse_args()
    if args.pretrained and not args.confirm_pretrained_license:
        parser.error("--pretrained requires --confirm-pretrained-license after reviewing model terms")
    config = json.loads(args.config.read_text(encoding="utf-8"))
    data = json.loads(args.annotations.read_text(encoding="utf-8"))
    ratios = config["split"]
    if args.split_file.exists():
        split_doc = json.loads(args.split_file.read_text(encoding="utf-8"))
        splits = split_doc["image_ids"]
        if split_doc["annotation_sha256"] != file_hash(args.annotations):
            raise ValueError("existing split file belongs to different annotations")
    else:
        splits = make_split(data, args.images_root, config["seed"], ratios)
        args.split_file.parent.mkdir(parents=True, exist_ok=True)
        args.split_file.write_text(json.dumps({
            "seed": config["seed"], "policy": "deterministic image-level split; exact duplicate files grouped",
            "annotation_sha256": file_hash(args.annotations), "image_ids": splits,
        }, indent=2) + "\n", encoding="utf-8")

    max_train_images = args.max_train_images or config.get("max_train_images")
    train_set = CocoPolygonDataset(data, args.images_root, splits["train"], max_train_images)
    train_loader = DataLoader(train_set, batch_size=config["batch_size"], shuffle=True,
                              num_workers=config["num_workers"], collate_fn=collate)
    category_ids = sorted(item["id"] for item in data["categories"])
    model = build_model(len(category_ids) + 1, config["min_image_size"], config["max_image_size"],
                        pretrained=args.pretrained)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    model.to(device)
    trainable = [parameter for parameter in model.parameters() if parameter.requires_grad]
    optimizer = torch.optim.SGD(trainable, lr=config["learning_rate"], momentum=0.9,
                                weight_decay=config["weight_decay"])
    history = []
    epochs = args.epochs if args.epochs is not None else config["epochs"]
    for epoch in range(epochs):
        model.train()
        started = time.monotonic()
        loss_total = 0.0
        for images, targets in train_loader:
            images = [image.to(device) for image in images]
            targets = [{key: value.to(device) for key, value in target.items()} for target in targets]
            losses = model(images, targets)
            loss = sum(losses.values())
            optimizer.zero_grad(set_to_none=True)
            loss.backward()
            optimizer.step()
            loss_total += float(loss.detach().cpu())
        history.append({"epoch": epoch + 1, "mean_loss": loss_total / max(1, len(train_loader)),
                        "seconds": round(time.monotonic() - started, 1)})
        print(json.dumps(history[-1]), flush=True)

    args.output.parent.mkdir(parents=True, exist_ok=True)
    torch.save({
        "state_dict": model.state_dict(),
        "category_ids": category_ids,
        "categories": data["categories"],
        "config": config,
        "epochs_run": epochs,
        "annotation_sha256": file_hash(args.annotations),
        "history": history,
        "device": str(device),
    }, args.output)
    print(f"saved {args.output}")


if __name__ == "__main__":
    main()
