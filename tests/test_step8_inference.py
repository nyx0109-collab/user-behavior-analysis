from pathlib import Path

import numpy as np
import pandas as pd

from src.inference_common import validate_frame


def test_validation_rejects_duplicate_keys() -> None:
    features = ["f1", "f2"]
    frame = pd.DataFrame(
        {"user_id": [1, 1], "item_id": [2, 2], "f1": [0.0, 1.0], "f2": [1, 0]}
    )
    report = validate_frame(frame, features)
    assert not report["passed"]
    assert report["duplicate_user_item_keys"] == 1


def test_validation_rejects_non_finite_values() -> None:
    features = ["f1"]
    frame = pd.DataFrame({"user_id": [1], "item_id": [2], "f1": [np.nan]})
    report = validate_frame(frame, features)
    assert not report["passed"]
    assert report["non_finite_feature_cells"] == 1
