# User Behavior Analysis

## Project Overview

This project analyzes Taobao user behavior data, including page views, favorites, cart additions and purchases. It covers data quality, intermediate tables, feature engineering, model comparison, tuning, frozen inference, final test evaluation, SHAP interpretation and Tableau dashboards.

## Quick Start: Reuse the Frozen Model

The repository includes the frozen XGBoost model, its 120-feature contract, preprocessing parameters, validation utilities and a runnable example.

```bash
git clone git@github.com:nyx0109-collab/user-behavior-analysis.git
cd user-behavior-analysis
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r requirements-step8.txt
python3 scripts/run_inference_demo.py
```

Expected outputs:

```text
outputs/inference_demo/model_ready_features.csv
outputs/inference_demo/purchase_predictions.csv
outputs/inference_demo/purchase_predictions.csv.summary.json
```

Run all reusable-inference tests:

```bash
python3 -m pytest tests/test_step8_inference.py tests/test_end_to_end_inference.py -v
```

See [the five-minute reuse guide](docs/QUICKSTART.md) for the input contract, custom-data commands and limitations.

> Current boundary: the prediction interface accepts a user-item table containing the frozen 120 features. A five-column raw behavior log must first pass through Steps 1–5 feature engineering.

## Project Objectives

- Process and validate large-scale user behavior data;
- Build user, item, category, time and user-item features;
- Predict whether a user will purchase an item in the next seven days;
- Evaluate ranking, classification and explanation quality;
- Provide reproducible Tableau data sources and technical documentation.

## Data Fields

- `time`: behavior timestamp;
- `user_id`: user identifier;
- `item_id`: item identifier;
- `item_category`: item category identifier;
- `behavior_type`: 1=page view, 2=favorite, 3=cart, 4=purchase.

## Repository Structure

```text
config/      Frozen feature, preprocessing and inference specifications
data/        Raw and processed data; large reproducible files are ignored
docs/        Quick start, API, testing, code structure and branching guides
examples/    Small versioned inputs for reproducible demonstrations
models/      Frozen production model
notebooks/   Steps 1–7 exploration, features, training and tuning
outputs/     Generated outputs; normally not committed
reports/     Metrics, quality checks and analytical reports
scripts/     Steps 8–9 executable entry points and demo runner
sql/         DuckDB SQL extracted from the formal notebooks
src/         Reusable Python utilities
tests/       Validation and end-to-end automated tests
```

## Formal Model Contract

- Model: Step 6 XGBoost Baseline;
- Version: `xgboost_undersampling_7d_v1`;
- Input grain: `user_id + item_id`;
- Feature count: 120;
- Target: purchase within the next seven days;
- Frozen threshold: `0.9146966338157654`;
- Test data is not used to refit the model, select features or change the threshold.

## Documentation

- [Quick start](docs/QUICKSTART.md)
- [Inference API](docs/API.md)
- [Testing and acceptance](docs/TESTING.md)
- [Code structure](docs/CODE_STRUCTURE.md)
- [Branching workflow](docs/BRANCHING.md)
- [Detailed Step 8 guide](docs/step8_inference_guide.md)
