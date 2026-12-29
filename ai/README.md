# EcoLoop waste AI data and training

This directory holds dataset provenance, taxonomy, reproducible preparation tools, and model training/inference code. Original archives and generated data stay local and are excluded from Git.

## Initial segmentation baseline

The candidate baseline is TorchVision Mask R-CNN with a ResNet-50 FPN backbone, fine-tuned on eligible COCO polygon datasets. It is selected because it accepts the datasets' native instance masks and keeps the existing PyTorch/FastAPI stack. Training and inference are separate from the existing ViT classifier; the ViT endpoint and Flutter flow remain intact. CPU-only inference and training may be slow. No full training run should be treated as production-ready without held-out evaluation.

The TorchVision implementation is BSD-3-Clause. Its default COCO checkpoint has no separate license declaration in the TorchVision weight metadata, and the COCO terms require users of its images to follow Flickr terms. For that reason, the checkpoint is recorded as a candidate but not downloaded or used until its applicable terms are reviewed. The training CLI requires an explicit license-review flag before it will request pretrained weights.

The existing `watersplash/waste-classification` model card does not declare a license and links to a Kaggle training dataset without stating its terms. The existing app integration is preserved, but the model and its training-data licensing need review before weight redistribution or commercial deployment. Its reported 98% accuracy remains a publisher claim and has not been independently verified by EcoLoop.

Dataset-native labels and IDs must remain intact in source annotations. `taxonomy.json` defines canonical EcoLoop labels and explicit flags; mappings that are missing or ambiguous require human review. Image-level classification data must never be converted into fake masks.

## Dataset root and access

Expected root: `E:\EcoLoop\ai\datasets\`.

`inventory.json` and `attribution.csv` record source, version, license, access state, checksum, split provenance, and audit status. TACO v0.2 is downloaded and audited (715 images, 2,152 instances). A partial TACO v1.0 archive remains locally, but its expected size/checksum have not been met; it is not extracted or audited and must not be treated as usable data. BWISD, WasteSegCluster, and BDWaste are held because Mendeley Data's official file-list API returned HTTP 401 without an authenticated session. ZeroWaste is CC BY-NC 4.0 and excluded pending a confirmed noncommercial-only project scope. TrashCan is held because its official lab page does not state a license and related dataset documentation says commercial use needs JAMSTEC permission; it is also an underwater domain mismatch. No access control or license acceptance is bypassed.

## Current hardware

Last inspection: 12 logical CPU threads, 8 GiB RAM, 132.09 GiB free on E:, PyTorch CPU-only, no CUDA GPU. A one-image, one-epoch smoke test from random initialization completed in 16.8 seconds. That projects to roughly 13 hours for five epochs over the 571-image v0.2 training split, or 28 hours for 1,200 images if v1.0 has 1,500 images; this linear estimate excludes validation and overhead and needs confirmation after v1.0 audit. The 8 GiB host is a development CPU, not a practical full training box. No cloud GPU or paid service is started automatically.

## Planned application integration

Keep `POST /api/waste/classify` as the existing classification contract. Add a separately tested `POST /api/waste/segment` only after a useful model has been trained and evaluated. It should return each instance's source label, canonical label (when defensible), score, box, mask/polygon, and manual-review flag. Flutter should render results within the current photo submission flow and retain manual confirmation. The segmentation model must not write directly to the database or silently choose the existing persisted category.

See `datasets/inventory.json` for the recorded acquisition and audit status. Model and dataset files are not committed. No full model training or held-out evaluation has been completed; the one-image smoke test only exercised the training code.

## Installation and commands

Use the existing project virtual environment from the repository root:

```powershell
.\.venv\Scripts\python.exe -m pip install -r ai\requirements.txt
```

For the already acquired TACO v0.2 snapshot, verify the official byte count and MD5, extract into a new directory, and audit the COCO annotations without modifying the source:

```powershell
.\.venv\Scripts\python.exe -m ai.tools.verify_archive ai\datasets\raw\TACO\v0.2\TACO.zip --expected-bytes 1110286487 --expected-md5 5c674548402b142d5a27a1f7b6a653f3
.\.venv\Scripts\python.exe -m ai.tools.safe_extract ai\datasets\raw\TACO\v0.2\TACO.zip ai\datasets\raw\TACO\v0.2\extracted
.\.venv\Scripts\python.exe -m ai.tools.audit_coco ai\datasets\raw\TACO\v0.2\extracted\TACO\data\annotations.json ai\datasets\raw\TACO\v0.2\extracted\TACO\data --output ai\datasets\audits\TACO-v0.2-coco-audit.json
```

`train_maskrcnn.py` writes a deterministic 80/10/10 split only when the source has no official split, groups identical image files into one split, and records source annotation SHA-256. A one-image training smoke test is not a valid model or evaluation. The default five-epoch CPU run is estimated at about 13 hours on the old v0.2 training split. The pretrained COCO checkpoint is not cleared for use; `--pretrained` is refused unless `--confirm-pretrained-license` is also passed after the terms have actually been reviewed. Run `evaluate_maskrcnn.py` against the untouched test split to get COCO box/mask mAP and per-class precision/recall; never evaluate on the training subset.
