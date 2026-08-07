#!/usr/bin/env python3
"""Validate a model-ready inference feature table without predicting."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

from src.inference_common import (  # noqa: E402
    assert_valid,
    load_json,
    read_table,
    validate_frame,
)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--event-time-column")
    parser.add_argument("--report", type=Path)
    parser.add_argument("--config-dir", type=Path, default=PROJECT_ROOT / "config")
    args = parser.parse_args()

    frame = read_table(args.input)
    features = load_json(args.config_dir / "feature_columns.json")
    config = load_json(args.config_dir / "inference_config.json")
    report = validate_frame(
        frame,
        features,
        event_time_column=args.event_time_column,
        feature_cutoff_time=config["feature_cutoff_time"],
    )
    text = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(text, encoding="utf-8")
    print(text, end="")
    assert_valid(report)


if __name__ == "__main__":
    main()
