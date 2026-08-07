from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import pandas as pd


PROJECT_ROOT = Path(__file__).resolve().parents[1]


def test_end_to_end_demo_uses_frozen_model(tmp_path: Path) -> None:
    subprocess.run(
        [
            sys.executable,
            "scripts/run_inference_demo.py",
            "--output-dir",
            str(tmp_path),
        ],
        cwd=PROJECT_ROOT,
        check=True,
    )

    input_frame = pd.read_csv(PROJECT_ROOT / "examples/sample_raw_features.csv")
    predictions = pd.read_csv(tmp_path / "purchase_predictions.csv")
    summary = json.loads(
        (tmp_path / "purchase_predictions.csv.summary.json").read_text(
            encoding="utf-8"
        )
    )

    assert len(predictions) == len(input_frame)
    assert not predictions.duplicated(["user_id", "item_id"]).any()
    assert predictions["purchase_probability"].between(0, 1).all()
    assert predictions["predicted_purchase"].isin([0, 1]).all()
    assert set(predictions["model_version"]) == {
        "xgboost_undersampling_7d_v1"
    }
    assert summary["input_rows"] == len(input_frame)
    assert summary["output_rows"] == len(input_frame)
    assert summary["test_set_used"] is False
