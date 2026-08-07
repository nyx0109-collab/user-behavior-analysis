"""Shared utilities for the frozen Step 8 purchase inference pipeline."""

from __future__ import annotations

import hashlib
import json
import time
from pathlib import Path
from typing import Any, Iterator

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
EXPECTED_FEATURE_COUNT = 120


# ---------------------------------------------------------------------------
# File I/O helpers
# ---------------------------------------------------------------------------

def read_table(path: Path) -> pd.DataFrame:
    """Read a Parquet or CSV table into a DataFrame."""
    suffix = path.suffix.lower()
    if suffix == ".parquet":
        return pd.read_parquet(path)
    if suffix == ".csv":
        return pd.read_csv(path)
    raise ValueError("输入文件只支持 .parquet 或 .csv")


def write_table(frame: pd.DataFrame, path: Path) -> None:
    """Write a DataFrame to Parquet or CSV based on the output suffix."""
    path.parent.mkdir(parents=True, exist_ok=True)
    suffix = path.suffix.lower()
    if suffix == ".parquet":
        frame.to_parquet(path, index=False)
        return
    if suffix == ".csv":
        frame.to_csv(path, index=False)
        return
    raise ValueError("输出文件只支持 .parquet 或 .csv")


def iter_csv_batches(path: Path, batch_size: int) -> Iterator[pd.DataFrame]:
    """Iterate over a CSV file in chunks of *batch_size* rows."""
    for chunk in pd.read_csv(path, chunksize=batch_size):
        yield chunk


def iter_parquet_batches(path: Path, batch_size: int) -> Iterator[pd.DataFrame]:
    """Iterate over a Parquet file in batches of approximately *batch_size* rows.

    Uses pyarrow's row-group level scanning when available to avoid loading
    the entire file into memory.
    """
    try:
        import pyarrow.parquet as pq

        parquet_file = pq.ParquetFile(path)
        for batch in parquet_file.iter_batches(batch_size=batch_size):
            yield batch.to_pandas()
    except Exception:
        # Fallback: read all and split
        frame = pd.read_parquet(path)
        for start in range(0, len(frame), batch_size):
            yield frame.iloc[start : start + batch_size]


def iter_table_batches(path: Path, batch_size: int) -> Iterator[pd.DataFrame]:
    """Iterate over a table file in batches, dispatching by suffix."""
    suffix = path.suffix.lower()
    if suffix == ".csv":
        yield from iter_csv_batches(path, batch_size)
    elif suffix == ".parquet":
        yield from iter_parquet_batches(path, batch_size)
    else:
        raise ValueError("批量读取只支持 .parquet 或 .csv")


def load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


# ---------------------------------------------------------------------------
# Model bundle loading & consistency checks
# ---------------------------------------------------------------------------

def load_model_bundle(path: Path) -> tuple[dict[str, Any], Any]:
    """Load a frozen model bundle and return (bundle, model)."""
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


def check_model_config_consistency(
    config: dict[str, Any],
    feature_columns: list[str],
    preprocessing: list[dict[str, Any]],
    bundle: dict[str, Any],
    model: Any,
    model_path: Path,
) -> dict[str, Any]:
    """Run a comprehensive consistency check between model and frozen config.

    Returns a report dict with ``passed`` flag and details of every check.
    """
    checks: dict[str, Any] = {}

    # 1. model file exists
    checks["model_file_exists"] = model_path.exists()

    # 2. feature count is 120
    checks["feature_count_is_120"] = len(feature_columns) == EXPECTED_FEATURE_COUNT

    # 3. feature names match between config and bundle
    checks["feature_names_match_bundle"] = (
        list(bundle["feature_columns"]) == feature_columns
    )

    # 4. feature order is preserved (same as names_match but explicit)
    checks["feature_order_consistent"] = (
        list(bundle["feature_columns"]) == feature_columns
    )

    # 5. preprocessing config covers every feature
    preprocess_cols = {item["column_name"] for item in preprocessing}
    checks["preprocessing_complete"] = preprocess_cols == set(feature_columns)

    # 6. threshold is in [0, 1]
    threshold = float(config.get("recommended_threshold", float("nan")))
    checks["threshold_in_unit_interval"] = 0.0 <= threshold <= 1.0

    # 7. model n_features_in_ matches config
    n_features_in = getattr(model, "n_features_in_", None)
    checks["model_n_features_matches_config"] = (
        n_features_in is not None and int(n_features_in) == len(feature_columns)
    )

    # 8. model file hash matches frozen config
    expected_hash = config.get("model_sha256", "")
    actual_hash = sha256_file(model_path) if model_path.exists() else ""
    checks["model_hash_matches_config"] = actual_hash == expected_hash
    checks["model_sha256_actual"] = actual_hash
    checks["model_sha256_expected"] = expected_hash

    # 9. bundle threshold matches config
    bundle_threshold = float(bundle.get("best_f1_threshold", float("nan")))
    checks["threshold_matches_bundle"] = abs(bundle_threshold - threshold) < 1e-9

    # 10. no duplicate feature names
    checks["no_duplicate_features"] = len(set(feature_columns)) == len(feature_columns)

    passed = all(
        value
        for key, value in checks.items()
        if key.startswith(("model_", "feature_", "preprocessing_", "threshold_", "no_"))
        and isinstance(value, bool)
    )
    checks["passed"] = passed
    checks["failed_checks"] = [
        name for name, value in checks.items()
        if isinstance(value, bool) and not value and name != "passed"
    ]
    return checks


def assert_model_config_consistent(report: dict[str, Any]) -> None:
    """Raise a descriptive ValueError if consistency checks failed."""
    if report["passed"]:
        return
    failed = report["failed_checks"]
    details = []
    if "model_file_exists" in failed:
        details.append("模型文件不存在")
    if "feature_count_is_120" in failed:
        details.append(f"特征数量不是{EXPECTED_FEATURE_COUNT}个")
    if "feature_names_match_bundle" in failed:
        details.append("配置特征名称与模型内特征不一致")
    if "feature_order_consistent" in failed:
        details.append("特征顺序与训练阶段不一致")
    if "preprocessing_complete" in failed:
        details.append("预处理配置不完整，存在未覆盖的特征")
    if "threshold_in_unit_interval" in failed:
        details.append("决策阈值不在0到1之间")
    if "model_n_features_matches_config" in failed:
        details.append("模型输入维数与配置特征数不一致")
    if "model_hash_matches_config" in failed:
        details.append(
            "模型文件哈希与冻结配置不一致："
            f"expected={report.get('model_sha256_expected', '')[:16]}… "
            f"actual={report.get('model_sha256_actual', '')[:16]}…"
        )
    if "threshold_matches_bundle" in failed:
        details.append("模型内阈值与冻结配置阈值不一致")
    if "no_duplicate_features" in failed:
        details.append("特征列表存在重复字段")
    raise ValueError(
        "模型与配置一致性检查失败：" + "；".join(details)
        + f"\n失败项：{failed}"
    )


# ---------------------------------------------------------------------------
# Input validation (enhanced error reporting)
# ---------------------------------------------------------------------------

def validate_frame(
    frame: pd.DataFrame,
    feature_columns: list[str],
    *,
    event_time_column: str | None = None,
    feature_cutoff_time: str | None = None,
) -> dict[str, Any]:
    """Validate an inference input frame and return a detailed report.

    The report includes counts and samples of missing / extra columns,
    non-numeric features, non-finite cells, duplicate keys, and more.
    """
    missing_keys = [column for column in KEY_COLUMNS if column not in frame]
    missing_features = [column for column in feature_columns if column not in frame]
    extra_columns = [
        column for column in frame.columns
        if column not in KEY_COLUMNS and column not in feature_columns
    ]
    forbidden = sorted(FORBIDDEN_TARGET_COLUMNS.intersection(frame.columns))

    duplicate_keys = (
        int(frame.duplicated(KEY_COLUMNS).sum()) if not missing_keys else None
    )

    non_numeric_features: list[str] = []
    non_finite_cells = 0
    columns_with_nan: list[str] = []
    if not missing_features:
        for column in feature_columns:
            if not pd.api.types.is_numeric_dtype(frame[column]):
                non_numeric_features.append(column)
        if not non_numeric_features:
            matrix = frame[feature_columns].to_numpy(dtype=np.float64, copy=False)
            non_finite_mask = ~np.isfinite(matrix)
            non_finite_cells = int(non_finite_mask.sum())
            if non_finite_cells > 0:
                # find which columns have NaN/inf
                col_has_nan = non_finite_mask.any(axis=0)
                columns_with_nan = [
                    feature_columns[i] for i, has in enumerate(col_has_nan) if has
                ]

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
        "missing_features_sample": missing_features[:20],
        "extra_column_count": int(len(extra_columns)),
        "extra_columns": extra_columns,
        "extra_columns_sample": extra_columns[:20],
        "forbidden_target_columns": forbidden,
        "duplicate_user_item_keys": duplicate_keys,
        "non_numeric_feature_count": int(len(non_numeric_features)),
        "non_numeric_features": non_numeric_features,
        "non_numeric_features_sample": non_numeric_features[:20],
        "non_finite_feature_cells": non_finite_cells,
        "columns_with_non_finite": columns_with_nan,
        "columns_with_non_finite_sample": columns_with_nan[:20],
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
    """Raise a descriptive ValueError with actionable suggestions if validation failed."""
    if report["passed"]:
        return

    lines = ["推理输入质量检查失败，详情如下："]

    if report["missing_key_columns"]:
        lines.append(
            f"  - 缺少主键字段 {len(report['missing_key_columns'])} 个："
            f"{report['missing_key_columns']}"
        )

    if report["missing_feature_count"] > 0:
        lines.append(
            f"  - 缺少特征字段 {report['missing_feature_count']} 个"
            f"（共需 {report['expected_feature_count']} 个）"
        )
        sample = report.get("missing_features_sample", [])
        if sample:
            lines.append(f"    前20个缺失字段：{sample}")

    if report.get("extra_column_count", 0) > 0:
        lines.append(
            f"  - 多出 {report['extra_column_count']} 个非特征字段"
        )
        sample = report.get("extra_columns_sample", [])
        if sample:
            lines.append(f"    前20个多余字段：{sample}")

    if report["forbidden_target_columns"]:
        lines.append(
            f"  - 发现禁止的标签字段：{report['forbidden_target_columns']}"
        )

    if report["duplicate_user_item_keys"]:
        lines.append(
            f"  - 存在重复的 user_id-item_id 主键：{report['duplicate_user_item_keys']} 行"
        )

    if report["non_numeric_feature_count"] > 0:
        lines.append(
            f"  - 有 {report['non_numeric_feature_count']} 个字段无法转成数值"
        )
        sample = report.get("non_numeric_features_sample", [])
        if sample:
            lines.append(f"    前20个非数值字段：{sample}")

    if report["non_finite_feature_cells"] > 0:
        lines.append(
            f"  - 存在空值或无穷值：{report['non_finite_feature_cells']} 个单元格"
        )
        sample = report.get("columns_with_non_finite_sample", [])
        if sample:
            lines.append(f"    涉及字段（前20个）：{sample}")

    if report.get("future_rows", 0) > 0:
        lines.append(
            f"  - 存在晚于特征截止时间的记录：{report['future_rows']} 行"
        )

    lines.append("")
    lines.append("建议：先运行以下脚本修复输入数据：")
    lines.append("  python scripts/validate_inference_input.py --input <你的文件>")
    lines.append("  或检查上游特征工程是否输出了完整的120个特征。")

    raise ValueError("\n".join(lines))


# ---------------------------------------------------------------------------
# Feature preprocessing (shared between build_inference_features and pipeline)
# ---------------------------------------------------------------------------

def apply_preprocessing(
    frame: pd.DataFrame,
    feature_columns: list[str],
    preprocessing: list[dict[str, Any]],
    input_kind: str,
) -> pd.DataFrame:
    """Apply training-set preprocessing to *frame* and return a new DataFrame.

    *input_kind* is either ``"raw_features"`` or ``"model_ready"``.
    """
    result = frame[KEY_COLUMNS + feature_columns].copy()

    if input_kind == "raw_features":
        param_map = {item["column_name"]: item for item in preprocessing}
        for column in feature_columns:
            item = param_map[column]
            method = item["transformation_method"]
            if method == "保持0/1":
                invalid = ~result[column].isin([0, 1])
                if invalid.any():
                    raise ValueError(f"二元特征 {column} 包含0/1以外的值")
                result[column] = result[column].astype(np.float32)
            else:
                standard_deviation = item["training_standard_deviation"]
                if not np.isfinite(standard_deviation) or standard_deviation <= 0:
                    raise ValueError(f"特征 {column} 的训练标准差无效")
                result[column] = (
                    (result[column].astype(np.float64) - item["training_mean"])
                    / standard_deviation
                ).astype(np.float32)
    elif input_kind == "model_ready":
        result[feature_columns] = result[feature_columns].astype(np.float32)
    else:
        raise ValueError(f"未知的输入模式：{input_kind}")

    return result


# ---------------------------------------------------------------------------
# Progress / timing helpers
# ---------------------------------------------------------------------------

class BatchProgress:
    """Track and print batch processing progress."""

    def __init__(self, total_rows: int | None = None, label: str = "处理") -> None:
        self.total_rows = total_rows
        self.label = label
        self.processed_rows = 0
        self.batch_count = 0
        self.start_time = time.perf_counter()
        self.batch_times: list[float] = []

    def update(self, batch_rows: int) -> None:
        self.processed_rows += batch_rows
        self.batch_count += 1
        elapsed = time.perf_counter() - self.start_time
        rate = self.processed_rows / elapsed if elapsed > 0 else 0
        total_str = f"/{self.total_rows:,}" if self.total_rows is not None else ""
        print(
            f"  [{self.label}] 批次 {self.batch_count}: "
            f"{self.processed_rows:,}{total_str} 行, "
            f"本批 {batch_rows:,} 行, "
            f"耗时 {elapsed:.2f}s, "
            f"速度 {rate:,.0f} 行/秒",
            flush=True,
        )

    def summary(self) -> dict[str, Any]:
        elapsed = time.perf_counter() - self.start_time
        rate = self.processed_rows / elapsed if elapsed > 0 else 0
        return {
            "total_rows": self.processed_rows,
            "batch_count": self.batch_count,
            "elapsed_seconds": round(elapsed, 3),
            "rows_per_second": round(rate, 1),
        }
