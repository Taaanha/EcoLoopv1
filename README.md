# EcoLoop

EcoLoop is a climate intelligence demo for helping communities record waste diversion and food rescue, estimate climate impact, and explore local actions. It pairs a Python API and browser client with a Flutter mobile app. Estimates are educational and are not independently validated environmental measurements.

## Features

- Responsive browser dashboard and Flutter dashboard.
- Waste and food-rescue submissions, with optional waste-photo classification.
- Supabase email/password authentication, private user records and image storage when configured; a seeded SQLite demo fallback for local development.
- Climate impact summaries, monthly analytics, community activity, explainable recommendations, a Climate Action Twin, what-if simulation and privacy-threshold hotspot summaries.
- Pretrained ViT waste classification with an original model label, confidence and a separate conservative EcoLoop mapping. People confirm or correct categories before saving.

## Technology

- FastAPI, Python, SQLite demo fallback, Supabase Auth/Postgres/Storage.
- Flutter/Dart, Material 3, `supabase_flutter`, `image_picker`, `fl_chart`.
- Hugging Face Transformers and PyTorch for image classification.
- Browser client in `frontend/` and SQL migrations in `supabase/migrations/`.

## Architecture and workflow

```text
Browser / Flutter
       |  REST API (Flutter also uses Supabase Auth/Storage when configured)
       v
FastAPI: validation, climate calculations, classification, repository access
       |                         |
       +--> Supabase/Postgres     +--> local SQLite demo (only when Supabase is unset)
       +--> Hugging Face cached ViT weights (first classification request downloads)
```

For photo classification, the client sends an image to `POST /api/waste/classify`. FastAPI validates and preprocesses it, runs model inference in a worker thread, and returns the 12-class model prediction and confidence plus an optional EcoLoop mapping. Ambiguous labels (battery, glass, clothes, shoes) remain unmapped for manual choice. The existing waste form saves only after the user confirms or corrects the category.

## Screenshots

Screenshots are not included yet. Add reviewed, anonymized captures here before publication:

- Browser dashboard: _screenshot pending_
- Flutter dashboard: _screenshot pending_
- Waste photo confirmation: _screenshot pending_
- Climate Twin and analytics: _screenshot pending_

## Local setup

### Backend and browser

Use Python 3.11 or newer. From the repository root in PowerShell:

```powershell
py -3 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install torch --index-url https://download.pytorch.org/whl/cpu
python -m pip install -r backend\requirements.txt
Set-Location backend
python -m uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

Open `http://127.0.0.1:8000` for the browser app and `http://127.0.0.1:8000/docs` for the API. The first run without Supabase variables initializes and seeds the local SQLite demo database. The database and uploaded files are local runtime data and are ignored by Git. For a CUDA setup, install the PyTorch build appropriate for that machine from the official PyTorch instructions before installing the backend requirements.

### Supabase (optional)

Apply the SQL migrations in `supabase/migrations/` in filename order, enable email/password auth, and set `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` in the backend process environment. Use `backend/.env.example` as a placeholder reference; never put a service-role key in the mobile app or commit actual credentials. The server forwards the signed-in user's token to Supabase so database RLS policies remain in force. With server Supabase configuration enabled, SQLite is not used as a second source of truth.

Flutter compile-time values are supplied at launch (replace placeholders with your project values):

```powershell
Set-Location E:\EcoLoop\mobile
flutter pub get
# Chrome:
flutter run -d chrome `
  --dart-define=SUPABASE_URL=https://your-project.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_your_key `
  --dart-define=ECOLOOP_API_BASE_URL=http://127.0.0.1:8000
# Android emulator: use ECOLOOP_API_BASE_URL=http://10.0.2.2:8000
```

For a physical device, use the development computer's reachable LAN address for the API URL. Without Supabase compile-time configuration, the app runs in demo mode and should be paired with the SQLite-mode API.

## API and configuration

- `GET /health` reports the active persistence mode.
- `POST /api/waste/classify` accepts multipart field `image` (JPEG, PNG or WebP; up to 5 MB) and optional manual `category`.
- `POST /api/waste` and `POST /api/food-rescue` save through the active repository.
- Dashboard, analytics, community, climate, intelligence, hotspot and report routes are listed in the FastAPI source and Swagger at `/docs`.
- Flutter API base URL is centralized in the mobile app and can be overridden with `ECOLOOP_API_BASE_URL`.

## AI model attribution and licensing

The current classifier is [`watersplash/waste-classification`](https://huggingface.co/watersplash/waste-classification), a pretrained Vision Transformer with 12 published labels. EcoLoop uses Hugging Face `AutoImageProcessor` and `AutoModelForImageClassification`. Weights are downloaded on first inference into the Hugging Face cache (relocate it with `HF_HOME`) and are not stored in this repository. Internet access is needed for the first load unless the cache is already populated.

The model card does not declare a license and links to a Kaggle training dataset without stating its terms. Review the upstream model and training-data terms before redistributing weights or using them commercially. The model card's reported accuracy is a publisher claim; EcoLoop has not independently verified it. Predictions can be wrong and require user review.

## Dataset provenance

Dataset inventory and source/license/access notes are recorded in [`ai/datasets/inventory.json`](ai/datasets/inventory.json) and [`ai/datasets/attribution.csv`](ai/datasets/attribution.csv). Dataset archives, extracted data and generated training artifacts are intentionally excluded from Git.

| Dataset | Recorded terms | Current status |
|---|---|---|
| TACO v0.2 | CC BY 4.0 | Acquired from its [Zenodo record](https://zenodo.org/records/3354286), checksum/ZIP verified and annotation-audited. This is an audit result, not a trained or evaluated model. |
| TACO v1.0 | CC BY 4.0 | Official [Zenodo source](https://zenodo.org/records/3587843) recorded. The local archive is partial and unverified; do not use it as a complete dataset. |
| BWISD | CC BY 4.0 per source metadata | Not acquired; official Mendeley file access returned HTTP 401 without an authenticated session. |
| WasteSegCluster | CC BY 4.0 per source metadata | Not acquired; official Mendeley file access requires authentication. |
| BDWaste | CC BY 4.0 per source metadata | Not acquired; image-level classification labels only, no masks; official file access requires authentication. |
| ZeroWaste | CC BY-NC 4.0 | Not acquired; excluded pending confirmation the intended use is noncommercial. |
| TrashCan | Terms unclear; source notes permission may be required for commercial use | Not acquired; terms need confirmation and underwater imagery has limited fit for this project. |

See [`ai/README.md`](ai/README.md) for details. No dataset was used to claim application accuracy. No segmentation model or endpoint is implemented. The existing one-image, one-epoch random-initialization smoke run is not a trained model or evaluation.

## Tests

From the repository root, with the dependencies installed:

```powershell
Set-Location E:\EcoLoop\backend
..\.venv\Scripts\python.exe -m pytest -q --basetemp ..\.pytest_tmp
Set-Location E:\EcoLoop
.\.venv\Scripts\python.exe -m pytest -q ai\tests --basetemp .pytest_tmp\ai-release-tests
Set-Location mobile
flutter analyze --no-pub
flutter test --no-pub
```

Backend and AI tests mock model inference where appropriate; they do not require a model download. Flutter tests cover the current app and API client behavior. A configured Supabase project and test account are required for live authentication, database and storage verification. See the release audit for the latest results actually run.

## Current limitations and future work

- Climate factors are illustrative configuration values, not sourced scientific factors suitable for public impact claims.
- Live Supabase auth, Postgres, RLS and Storage require project setup and were not verified against a live account in this workspace.
- Model and training-data licensing needs upstream review; classification predictions are advisory.
- The TACO v1.0 local archive is incomplete and unverified. Several candidate datasets are inaccessible without authentication or have additional license gates.
- There is no implemented segmentation inference or segmentation endpoint. Training, held-out evaluation and segmentation integration are future work.
- CORS currently allows all origins in the FastAPI configuration; review and restrict this before a public hosted deployment.
- Screenshots and a project-level license file remain to be added before a polished public portfolio release.

## License

No project-level license has been selected or included yet. Until one is chosen, do not assume this repository's source code is available for reuse under a particular open-source license. Third-party model and dataset terms are separate.
