"""End-to-end tests for the unified inference pipeline.

Tests cover:
- Normal input predicts successfully
- CSV and Parquet produce consistent results
- Missing columns are rejected
- Duplicate primary keys are rejected
- NaN and infinity values are rejected
- Column order changes don't affect results
- Batch prediction matches one-shot prediction
- Output probabilities are in [0, 1]
- Same input produces same results (determinism)
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import pytest


PROJECT_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = PROJECT_ROOT / "scripts"
CONFIG_DIR = PROJECT_ROOT / "config"
EXAMPLES_DIR = PROJECT_ROOT / "examples"

sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import (  # noqa: E402
    KEY_COLUMNS,
    apply_preprocessing,
    load_json,
    load_model_bundle,
    validate_frame,
)


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def feature_columns() -> list[str]:
    return load_json(CONFIG_DIR / "feature_columns.json")


@pytest.fixture(scope="module")
def preprocessing() -> list[dict]:
    return load_json(CONFIG_DIR / "feature_preprocessing.json")


@pytest.fixture(scope="module")
def config() -> dict:
    return load_json(CONFIG_DIR / "inference_config.json")


@pytest.fixture(scope="module")
def model_bundle(config: dict):
    model_path = PROJECT_ROOT / config["model_file"]
    return load_model_bundle(model_path)


@pytest.fixture(scope="module")
def sample_raw_df(feature_columns: list[str]) -> pd.DataFrame:
    """Load the sample raw features from examples/."""
    return pd.read_csv(EXAMPLES_DIR / "sample_raw_features.csv")


@pytest.fixture(scope="module")
def sample_model_ready_df(
    sample_raw_df: pd.DataFrame,
    feature_columns: list[str],
    preprocessing: list[dict],
) -> pd.DataFrame:
    """Preprocessed model-ready version of the sample data."""
    return apply_preprocessing(
        sample_raw_df, feature_columns, preprocessing, "raw_features"
    )


# ---------------------------------------------------------------------------
# Test helpers
# ---------------------------------------------------------------------------

def _run_pipeline(
    tmp_path: Path,
    input_path: Path,
    output_name: str,
    input_stage: str = "raw_features",
    batch_size: int = 0,
) -> tuple[pd.DataFrame, dict]:
    """Run the inference pipeline and return (output_df, summary_dict)."""
    output_path = tmp_path / output_name
    cmd = [
        sys.executable,
        str(SCRIPTS_DIR / "run_inference_pipeline.py"),
        "--input",
        str(input_path),
        "--output",
        str(output_path),
        "--input-stage",
        input_stage,
        "--skip-consistency-check",
    ]
    if batch_size > 0:
        cmd.extend(["--batch-size", str(batch_size)])

    result = subprocess.run(
        cmd,
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, f"Pipeline failed: {result.stderr}"

    df = pd.read_csv(output_path) if output_path.suffix == ".csv" else pd.read_parquet(output_path)
    summary_path = output_path.with_suffix(output_path.suffix + ".summary.json")
    summary = json.loads(summary_path.read_text(encoding="utf-8"))
    return df, summary


def _write_test_data(
    df: pd.DataFrame,
    tmp_path: Path,
    name: str,
    fmt: str = "csv",
) -> Path:
    path = tmp_path / name
    if fmt == "csv":
        df.to_csv(path, index=False)
    else:
        df.to_parquet(path, index=False)
    return path


# ---------------------------------------------------------------------------
# 1. Normal input predicts successfully
# ---------------------------------------------------------------------------

class TestNormalPrediction:
    def test_raw_features_csv_pipeline(self, tmp_path: Path, sample_raw_df: pd.DataFrame):
        """Normal raw_features CSV input should produce valid predictions."""
        input_path = _write_test_data(sample_raw_df, tmp_path, "input.csv")
        output_df, summary = _run_pipeline(tmp_path, input_path, "predictions.csv")

        assert len(output_df) == len(sample_raw_df)
        assert "purchase_probability" in output_df.columns
        assert "predicted_purchase" in output_df.columns
        assert "model_version" in output_df.columns
        assert "decision_threshold" in output_df.columns
        assert summary["input_rows"] == len(sample_raw_df)
        assert summary["output_rows"] == len(sample_raw_df)

    def test_model_ready_pipeline(self, tmp_path: Path, sample_model_ready_df: pd.DataFrame):
        """model_ready input should also work."""
        input_path = _write_test_data(sample_model_ready_df, tmp_path, "input.csv")
        output_df, summary = _run_pipeline(
            tmp_path, input_path, "predictions.csv", input_stage="model_ready"
        )
        assert len(output_df) == len(sample_model_ready_df)
        assert summary["input_stage"] == "model_ready"


# ---------------------------------------------------------------------------
# 2. CSV and Parquet results are consistent
# ---------------------------------------------------------------------------

class TestFormatConsistency:
    def test_csv_parquet_consistent(
        self,
        tmp_path: Path,
        sample_raw_df: pd.DataFrame,
    ):
        """CSV and Parquet input should produce identical predictions."""
        csv_input = _write_test_data(sample_raw_df, tmp_path, "input.csv", "csv")
        parquet_input = _write_test_data(sample_raw_df, tmp_path, "input.parquet", "parquet")

        csv_out, _ = _run_pipeline(tmp_path, csv_input, "out_csv.csv")
        parquet_out, _ = _run_pipeline(tmp_path, parquet_input, "out_parquet.parquet")

        assert len(csv_out) == len(parquet_out)
        np.testing.assert_array_almost_equal(
            csv_out["purchase_probability"].values,
            parquet_out["purchase_probability"].values,
            decimal=6,
        )
        assert (csv_out["predicted_purchase"].values == parquet_out["predicted_purchase"].values).all()


# ---------------------------------------------------------------------------
# 3. Missing columns are rejected
# ---------------------------------------------------------------------------

class TestMissingColumns:
    def test_missing_features_rejected(self, tmp_path: Path, sample_raw_df: pd.DataFrame, feature_columns: list[str]):
        """Input with missing features should fail validation."""
        bad_df = sample_raw_df.drop(columns=feature_columns[:5])
        input_path = _write_test_data(bad_df, tmp_path, "bad_input.csv")

        output_path = tmp_path / "out.csv"
        result = subprocess.run(
            [
                sys.executable,
                str(SCRIPTS_DIR / "run_inference_pipeline.py"),
                "--input",
                str(input_path),
                "--output",
                str(output_path),
                "--input-stage",
                "raw_features",
                "--skip-consistency-check",
            ],
            cwd=PROJECT_ROOT,
            capture_output=True,
            text=True,
        )
        assert result.returncode != 0
        assert "缺少" in result.stderr or "missing" in result.stderr.lower()

    def test_missing_keys_rejected(self, tmp_path: Path, sample_raw_df: pd.DataFrame):
        """Input missing user_id/item_id should be rejected."""
        bad_df = sample_raw_df.drop(columns=["user_id"])
        input_path = _write_test_data(bad_df, tmp_path, "bad_input.csv")

        output_path = tmp_path / "out.csv"
        result = subprocess.run(
            [
                sys.executable,
                str(SCRIPTS_DIR / "run_inference_pipeline.py"),
                "--input",
                str(input_path),
                "--output",
                str(output_path),
                "--skip-consistency-check",
            ],
            cwd=PROJECT_ROOT,
            capture_output=True,
            text=True,
        )
        assert result.returncode != 0


# ---------------------------------------------------------------------------
# 4. Duplicate primary keys are rejected
# ---------------------------------------------------------------------------

class TestDuplicateKeys:
    def test_duplicate_keys_rejected(self, tmp_path: Path, sample_raw_df: pd.DataFrame):
        """Duplicate user_id-item_id pairs should be rejected."""
        dup_df = pd.concat([sample_raw_df, sample_raw_df.iloc[:5]], ignore_index=True)
        input_path = _write_test_data(dup_df, tmp_path, "dup_input.csv")

        output_path = tmp_path / "out.csv"
        result = subprocess.run(
            [
                sys.executable,
                str(SCRIPTS_DIR / "run_inference_pipeline.py"),
                "--input",
                str(input_path),
                "--output",
                str(output_path),
                "--skip-consistency-check",
            ],
            cwd=PROJECT_ROOT,
            capture_output=True,
            text=True,
        )
        assert result.returncode != 0
        assert "重复" in result.stderr or "duplicate" in result.stderr.lower()


# ---------------------------------------------------------------------------
# 5. NaN and infinity values are rejected
# ---------------------------------------------------------------------------

class TestNonFiniteValues:
    def test_nan_rejected(self, tmp_path: Path, sample_raw_df: pd.DataFrame, feature_columns: list[str]):
        """NaN values should be rejected."""
        bad_df = sample_raw_df.copy()
        bad_df.loc[0, feature_columns[0]] = np.nan
        input_path = _write_test_data(bad_df, tmp_path, "nan_input.csv")

        output_path = tmp_path / "out.csv"
        result = subprocess.run(
            [
                sys.executable,
                str(SCRIPTS_DIR / "run_inference_pipeline.py"),
                "--input",
                str(input_path),
                "--output",
                str(output_path),
                "--skip-consistency-check",
            ],
            cwd=PROJECT_ROOT,
            capture_output=True,
            text=True,
        )
        assert result.returncode != 0
        assert "空值" in result.stderr or "nan" in result.stderr.lower() or "finite" in result.stderr.lower()

    def test_inf_rejected(self, tmp_path: Path, sample_raw_df: pd.DataFrame, feature_columns: list[str]):
        """Infinity values should be rejected."""
        bad_df = sample_raw_df.copy()
        bad_df.loc[0, feature_columns[1]] = np.inf
        input_path = _write_test_data(bad_df, tmp_path, "inf_input.csv")

        output_path = tmp_path / "out.csv"
        result = subprocess.run(
            [
                sys.executable,
                str(SCRIPTS_DIR / "run_inference_pipeline.py"),
                "--input",
                str(input_path),
                "--output",
                str(output_path),
                "--skip-consistency-check",
            ],
            cwd=PROJECT_ROOT,
            capture_output=True,
            text=True,
        )
        assert result.returncode != 0


# ---------------------------------------------------------------------------
# 6. Column order changes don't affect results
# ---------------------------------------------------------------------------

class TestColumnOrder:
    def test_column_order_independent(
        self,
        tmp_path: Path,
        sample_raw_df: pd.DataFrame,
        feature_columns: list[str],
    ):
        """Shuffling feature columns should not change predictions."""
        # Shuffle columns
        rng = np.random.RandomState(123)
        shuffled_cols = KEY_COLUMNS + list(rng.permutation(feature_columns))
        shuffled_df = sample_raw_df[shuffled_cols]

        orig_input = _write_test_data(sample_raw_df, tmp_path, "orig.csv")
        shuffled_input = _write_test_data(shuffled_df, tmp_path, "shuffled.csv")

        orig_out, _ = _run_pipeline(tmp_path, orig_input, "orig_out.csv")
        shuffled_out, _ = _run_pipeline(tmp_path, shuffled_input, "shuffled_out.csv")

        np.testing.assert_array_almost_equal(
            orig_out["purchase_probability"].values,
            shuffled_out["purchase_probability"].values,
            decimal=6,
        )


# ---------------------------------------------------------------------------
# 7. Batch prediction matches one-shot prediction
# ---------------------------------------------------------------------------

class TestBatchConsistency:
    def test_batch_matches_full(
        self,
        tmp_path: Path,
        sample_raw_df: pd.DataFrame,
    ):
        """Batch prediction should match one-shot prediction."""
        input_path = _write_test_data(sample_raw_df, tmp_path, "input.csv")

        full_out, _ = _run_pipeline(tmp_path, input_path, "full_out.csv", batch_size=0)
        batch_out, _ = _run_pipeline(tmp_path, input_path, "batch_out.csv", batch_size=5)

        assert len(full_out) == len(batch_out)
        np.testing.assert_array_almost_equal(
            full_out["purchase_probability"].values,
            batch_out["purchase_probability"].values,
            decimal=6,
        )
        assert (full_out["predicted_purchase"].values == batch_out["predicted_purchase"].values).all()


# ---------------------------------------------------------------------------
# 8. Output probabilities are in [0, 1]
# ---------------------------------------------------------------------------

class TestOutputRange:
    def test_probability_in_unit_interval(
        self,
        tmp_path: Path,
        sample_raw_df: pd.DataFrame,
    ):
        """All predicted probabilities should be in [0, 1]."""
        input_path = _write_test_data(sample_raw_df, tmp_path, "input.csv")
        output_df, _ = _run_pipeline(tmp_path, input_path, "out.csv")

        assert output_df["purchase_probability"].between(0, 1).all()
        assert output_df["predicted_purchase"].isin([0, 1]).all()


# ---------------------------------------------------------------------------
# 9. Same input produces same results (determinism)
# ---------------------------------------------------------------------------

class TestDeterminism:
    def test_repeatable_results(
        self,
        tmp_path: Path,
        sample_raw_df: pd.DataFrame,
    ):
        """Running the same input twice should produce identical results."""
        input_path = _write_test_data(sample_raw_df, tmp_path, "input.csv")

        out1, _ = _run_pipeline(tmp_path, input_path, "run1.csv")
        out2, _ = _run_pipeline(tmp_path, input_path, "run2.csv")

        np.testing.assert_array_almost_equal(
            out1["purchase_probability"].values,
            out2["purchase_probability"].values,
            decimal=10,
        )
        assert (out1["predicted_purchase"].values == out2["predicted_purchase"].values).all()


# ---------------------------------------------------------------------------
# 10. Summary JSON is correct
# ---------------------------------------------------------------------------

class TestSummaryJson:
    def test_summary_fields(
        self,
        tmp_path: Path,
        sample_raw_df: pd.DataFrame,
        config: dict,
    ):
        """Summary JSON should contain all required fields."""
        input_path = _write_test_data(sample_raw_df, tmp_path, "input.csv")
        _, summary = _run_pipeline(tmp_path, input_path, "out.csv")

        required_fields = [
            "input_rows",
            "output_rows",
            "predicted_positive_rows",
            "mean_purchase_probability",
            "minimum_purchase_probability",
            "maximum_purchase_probability",
            "model_version",
            "decision_threshold",
            "prediction_horizon_days",
            "feature_cutoff_time",
            "timing",
            "test_set_used",
        ]
        for field in required_fields:
            assert field in summary, f"Missing summary field: {field}"

        assert summary["input_rows"] == len(sample_raw_df)
        assert summary["output_rows"] == len(sample_raw_df)
        assert summary["model_version"] == config["model_version"]
        assert summary["test_set_used"] is False
        assert 0 <= summary["mean_purchase_probability"] <= 1
        assert summary["minimum_purchase_probability"] <= summary["maximum_purchase_probability"]
