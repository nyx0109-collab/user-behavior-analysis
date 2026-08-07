"""Shared utilities for the frozen Step 8 purchase inference pipeline."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any

import joblib
import numpy as np
import pandas as pd


KEY_COLUMNS = ["user_id", "item_id"]
FORBIDDEN_TARGET_COLUMNS = {
    "purchase_label",
    "purchase_next_7d_label",
    "prediction_at_best_threshold",
    "predicted_purchase",
}


def read_table(path: Path) -> pd.DataFrame:
    suffix = path.suffix.lower()
    if suffix == ".parquet":
        return pd.read_parquet(path)
    if suffix == ".csv":
        return pd.read_csv(path)
    raise ValueError("输入文件只支持 .parquet 或 .csv")


def write_table(frame: pd.DataFrame, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    suffix = path.suffix.lower()
    if suffix == ".parquet":
        frame.to_parquet(path, index=False)
        return
    if suffix == ".csv":
        frame.to_csv(path, index=False)
        return
    raise ValueError("输出文件只支持 .parquet 或 .csv")


def load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def load_model_bundle(path: Path) -> tuple[dict[str, Any], Any]:
    bundle = joblib.load(path)
    if not isinstance(bundle, dict) or "model" not in bundle:
        raise ValueError("模型文件不是预期的步骤6 XGBoost模型包")
    required = {
        "feature_columns",
        "best_f1_threshold",
        "prediction_horizon_days",
        "feature_cutoff_time",
    }
    missing = sorted(required - set(bundle))
    if missing:
        raise ValueError(f"模型包缺少元数据：{missing}")
    return bundle, bundle["model"]


def validate_frame(
    frame: pd.DataFrame,
    feature_columns: list[str],
    *,
    event_time_column: str | None = None,
    feature_cutoff_time: str | None = None,
) -> dict[str, Any]:
    missing_keys = [column for column in KEY_COLUMNS if column not in frame]
    missing_features = [column for column in feature_columns if column not in frame]
    forbidden = sorted(FORBIDDEN_TARGET_COLUMNS.intersection(frame.columns))
    duplicate_keys = (
        int(frame.duplicated(KEY_COLUMNS).sum()) if not missing_keys else None
    )

    non_numeric_features: list[str] = []
    non_finite_cells = 0
    if not missing_features:
        for column in feature_columns:
            if not pd.api.types.is_numeric_dtype(frame[column]):
                non_numeric_features.append(column)
        if not non_numeric_features:
            matrix = frame[feature_columns].to_numpy(dtype=np.float64, copy=False)
            non_finite_cells = int((~np.isfinite(matrix)).sum())

    future_rows = 0
    if event_time_column:
        if event_time_column not in frame:
            raise ValueError(f"找不到时间检查字段：{event_time_column}")
        if not feature_cutoff_time:
            raise ValueError("启用时间检查时必须提供特征截止时间")
        timestamps = pd.to_datetime(frame[event_time_column], errors="coerce")
        if timestamps.isna().any():
            raise ValueError(f"{event_time_column} 存在无法解析的时间")
        future_rows = int((timestamps > pd.Timestamp(feature_cutoff_time)).sum())

    report = {
        "rows": int(len(frame)),
        "columns": int(frame.shape[1]),
        "expected_feature_count": int(len(feature_columns)),
        "missing_key_columns": missing_keys,
        "missing_feature_count": int(len(missing_features)),
        "missing_features": missing_features,
        "forbidden_target_columns": forbidden,
        "duplicate_user_item_keys": duplicate_keys,
        "non_numeric_feature_count": int(len(non_numeric_features)),
        "non_numeric_features": non_numeric_features,
        "non_finite_feature_cells": non_finite_cells,
        "future_rows": future_rows,
    }
    failures = {
        "missing_key_columns": bool(missing_keys),
        "missing_features": bool(missing_features),
        "forbidden_target_columns": bool(forbidden),
        "duplicate_user_item_keys": bool(duplicate_keys),
        "non_numeric_features": bool(non_numeric_features),
        "non_finite_feature_cells": non_finite_cells > 0,
        "future_rows": future_rows > 0,
        "empty_input": len(frame) == 0,
    }
    report["passed"] = not any(failures.values())
    report["failed_checks"] = [name for name, failed in failures.items() if failed]
    return report


def assert_valid(report: dict[str, Any]) -> None:
    if not report["passed"]:
        raise ValueError(
            "推理输入质量检查失败：" + ", ".join(report["failed_checks"])
        )
