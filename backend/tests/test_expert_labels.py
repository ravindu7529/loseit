"""Agreement statistics and the expert-label round trip (with simulated raters)."""

import numpy as np
import pandas as pd
import pytest

from tools import expert_labels as el


def test_icc_perfect_and_known_value():
    perfect = np.array([[1, 1, 1], [3, 3, 3], [5, 5, 5], [2, 2, 2]], float)
    assert el.icc2(perfect)[0] == pytest.approx(1.0)
    # Shrout & Fleiss (1979) worked example: ICC(2,1) = 0.29, ICC(2,k) = 0.62
    sf = np.array([[9, 2, 5, 8], [6, 1, 3, 2], [8, 4, 6, 8],
                   [7, 1, 2, 6], [10, 5, 6, 9], [6, 2, 4, 7]], float)
    single, avg = el.icc2(sf)
    assert single == pytest.approx(0.29, abs=0.01)
    assert avg == pytest.approx(0.62, abs=0.01)


def test_fleiss_kappa_perfect_and_chance():
    assert el.fleiss_kappa(np.array([[1, 1], [2, 2], [5, 5], [3, 3]])) == pytest.approx(1.0)
    rng = np.random.default_rng(0)
    assert abs(el.fleiss_kappa(rng.integers(1, 6, size=(2000, 3)))) < 0.05


def test_export_then_import_round_trip(tmp_path, monkeypatch):
    rng = np.random.default_rng(1)
    n = 120
    data = pd.DataFrame({
        "query_id": [f"{i}:Lunch" for i in range(n)], "user_id": range(n),
        "recipe_id": rng.choice(["SL001", "SL002", "SL003"], n),
        "goal_tier": rng.choice(["gentle", "standard"], n), "slot": "Lunch",
        "baseline_score": rng.uniform(0, 100, n), "label": rng.uniform(0, 100, n),
        "gender": "Female", "age": 30, "bmi": 27.0, "activity_level": "Light",
        "dietary_pref": "Vegan", "weekly_rate_kg": 0.5, "daily_target_kcal": 1500,
        "slot_budget_kcal": 525, "portion": 1.0, "portion_kcal": 400,
        "portion_protein_g": 20, "spice_distance": 0, "total_time_min": 30,
        "spice_pref": "Medium", "allergens_avoided": "",
    })
    data.to_csv(tmp_path / "training_dataset.csv", index=False)
    monkeypatch.setattr(el, "OUT", tmp_path)
    paths = el.export(60, ["A", "B"])
    sheet = pd.read_csv(paths[0])
    assert len(sheet) == 60 and "label" not in sheet.columns
    truth = {pid: int(rng.integers(1, 6)) for pid in sheet.pair_id}
    for p in paths:
        s = pd.read_csv(p)
        s["rating"] = s["pair_id"].map(truth)
        s.to_csv(p, index=False)
    report = el.import_sheets(paths)
    assert report["icc_2_1"] == pytest.approx(1.0)
    labels = pd.read_csv(tmp_path / "expert_labels.csv")
    assert len(labels) == 60 and labels["label"].between(0, 100).all()
    assert (labels["label_source"] == "expert").all()


def test_import_rejects_out_of_range(tmp_path):
    p = tmp_path / "s.csv"
    pd.DataFrame({"pair_id": ["P0001"], "rater": ["A"], "rating": ["7"]}).to_csv(p, index=False)
    with pytest.raises(ValueError, match="1-5"):
        el.import_sheets([p])
