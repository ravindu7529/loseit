"""
expert_labels.py

Replaces synthetic labels with ratings from qualified people.

  export   Draw a stratified sample of (profile, meal slot, recipe) pairs from
           outputs/training_dataset.csv and write one rating sheet per rater:
           outputs/expert_rating_sheet_<rater>.csv. Strata = goal tier x
           meal slot x baseline-score tercile, so raters see good, middling
           and poor matches for every kind of plan. Row order is shuffled
           per rater; the synthetic label is NOT included (raters stay blind).
  import   Read the completed sheets, check them, compute inter-rater
           agreement and write:
             outputs/expert_agreement.json  ICC(2,1), ICC(2,k), Fleiss' kappa
             outputs/expert_labels.csv      training rows, label = mean rating
                                            rescaled 1-5 -> 0-100
           Then: LABEL_SOURCE=expert python train.py

Rubric (printed into every sheet's header file):
  Rate how suitable this recipe is, at the suggested portion, for this person's
  meal during their weight-loss plan.
    1 = unsuitable (wrong for the plan or the person)
    2 = poor fit
    3 = acceptable
    4 = good fit
    5 = excellent fit, would recommend as is

Usage:
  python tools/expert_labels.py export --n 600 --raters R1 R2 R3
  python tools/expert_labels.py import outputs/expert_rating_sheet_R1.csv ...
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd

BACKEND = Path(__file__).resolve().parents[1]
OUT = BACKEND / "outputs"
RECIPES_JSON = BACKEND / "data" / "recipes.json"
SEED = 7

RUBRIC = """Rate how suitable this recipe is, at the suggested portion, for this person's
meal during their weight-loss plan. Write one whole number in the 'rating' column.
  1 = unsuitable (wrong for the plan or the person)
  2 = poor fit
  3 = acceptable
  4 = good fit
  5 = excellent fit, would recommend as is
Leave 'rating' blank if you cannot judge a pair; add a note instead.
Ratings are about suitability for this plan, not about taste."""

CONTEXT_COLUMNS = [
    "pair_id", "gender", "age", "bmi", "activity_level", "dietary_pref", "goal_tier",
    "weekly_rate_kg", "daily_target_kcal", "slot", "slot_budget_kcal", "recipe_id",
    "recipe_name", "portion", "portion_kcal", "protein_g_portion", "fibre_g_portion",
    "spice_pref", "allergens_avoided", "spice_level", "spice_distance", "total_time_min", "ingredients",
]


def stratified_sample(df: pd.DataFrame, n: int, seed: int = SEED) -> pd.DataFrame:
    df = df.copy()
    df["_tercile"] = pd.qcut(df["baseline_score"].rank(method="first"), 3, labels=False)
    strata = df.groupby(["goal_tier", "slot", "_tercile"], observed=True)
    per = max(1, n // strata.ngroups)
    picked = strata.apply(lambda g: g.sample(min(per, len(g)), random_state=seed),
                          include_groups=False)
    picked = picked.reset_index(level=[0, 1, 2]).reset_index(drop=True)
    if len(picked) < n:  # top up from what was not chosen, keeping proportions
        rest = df.drop(index=df.index[df.set_index(["query_id", "recipe_id"]).index.isin(
            picked.set_index(["query_id", "recipe_id"]).index)])
        picked = pd.concat([picked, rest.sample(n - len(picked), random_state=seed)])
    return picked.sample(frac=1, random_state=seed).head(n).reset_index(drop=True)


def export(n: int, raters: list[str]) -> list[Path]:
    df = pd.read_csv(OUT / "training_dataset.csv")
    recipes = {r["Recipe_ID"]: r for r in json.loads(RECIPES_JSON.read_text())}
    sample = stratified_sample(df, n)
    sample["pair_id"] = [f"P{i:04d}" for i in range(len(sample))]
    sample.to_csv(OUT / "expert_pairs_key.csv", index=False)  # features for import

    sheet = pd.DataFrame({
        "pair_id": sample["pair_id"],
        "gender": sample["gender"], "age": sample["age"], "bmi": sample["bmi"].round(1),
        "activity_level": sample["activity_level"], "dietary_pref": sample["dietary_pref"],
        "goal_tier": sample["goal_tier"], "weekly_rate_kg": sample["weekly_rate_kg"],
        "daily_target_kcal": sample["daily_target_kcal"].round(), "slot": sample["slot"],
        "slot_budget_kcal": sample["slot_budget_kcal"].round(),
        "recipe_id": sample["recipe_id"],
        "recipe_name": sample["recipe_id"].map(lambda r: recipes[r]["Recipe_Name"]),
        "portion": sample["portion"], "portion_kcal": sample["portion_kcal"].round(),
        "protein_g_portion": sample["portion_protein_g"].round(1),
        "fibre_g_portion": (sample["recipe_id"].map(lambda r: recipes[r]["Fiber_g"]) * sample["portion"]).round(1),
        "spice_pref": sample["spice_pref"],
        "allergens_avoided": sample["allergens_avoided"].fillna(""),
        "spice_level": sample["recipe_id"].map(lambda r: recipes[r]["Spice_Level"]),
        "spice_distance": sample["spice_distance"],
        "total_time_min": sample["total_time_min"],
        "ingredients": sample["recipe_id"].map(lambda r: recipes[r]["Ingredients_Full"]),
    })[CONTEXT_COLUMNS]
    (OUT / "expert_rating_rubric.txt").write_text(RUBRIC + "\n")
    paths = []
    for i, rater in enumerate(raters):
        s = sheet.sample(frac=1, random_state=SEED + i).assign(rater=rater, rating="", note="")
        path = OUT / f"expert_rating_sheet_{rater}.csv"
        s.to_csv(path, index=False)
        paths.append(path)
    return paths


def icc2(ratings: np.ndarray) -> tuple[float, float]:
    """ICC(2,1) and ICC(2,k): two-way random effects, absolute agreement
    (Shrout & Fleiss 1979). ratings: n items x k raters, no missing values."""
    n, k = ratings.shape
    grand = ratings.mean()
    ss_rows = k * ((ratings.mean(axis=1) - grand) ** 2).sum()
    ss_cols = n * ((ratings.mean(axis=0) - grand) ** 2).sum()
    ss_err = ((ratings - grand) ** 2).sum() - ss_rows - ss_cols
    msr, msc = ss_rows / (n - 1), ss_cols / (k - 1)
    mse = ss_err / ((n - 1) * (k - 1))
    single = (msr - mse) / (msr + (k - 1) * mse + k * (msc - mse) / n)
    average = (msr - mse) / (msr + (msc - mse) / n)
    return float(single), float(average)


def fleiss_kappa(ratings: np.ndarray, categories=(1, 2, 3, 4, 5)) -> float:
    """Fleiss' kappa for n items each rated by the same number of raters."""
    n, k = ratings.shape
    counts = np.stack([(ratings == c).sum(axis=1) for c in categories], axis=1)
    p_j = counts.sum(axis=0) / (n * k)
    p_i = ((counts ** 2).sum(axis=1) - k) / (k * (k - 1))
    p_bar, p_e = p_i.mean(), (p_j ** 2).sum()
    return float((p_bar - p_e) / (1 - p_e))


def import_sheets(paths: list[Path]) -> dict:
    frames = []
    for p in paths:
        s = pd.read_csv(p, dtype={"rating": "string"})
        rater = s["rater"].iloc[0]
        r = pd.to_numeric(s["rating"], errors="coerce")
        bad = s[s["rating"].notna() & ~r.isin([1, 2, 3, 4, 5])]
        if len(bad):
            raise ValueError(f"{p.name}: ratings must be whole numbers 1-5 (pairs {list(bad.pair_id)[:5]})")
        frames.append(pd.DataFrame({"pair_id": s["pair_id"], "rater": rater, "rating": r}))
    long = pd.concat(frames)
    wide = long.pivot_table(index="pair_id", columns="rater", values="rating")
    complete = wide.dropna()
    k = wide.shape[1]
    report = {"raters": list(wide.columns), "pairs_in_sheets": int(len(wide)),
              "pairs_rated_by_all": int(len(complete))}
    if k >= 2 and len(complete) >= 10:
        single, avg = icc2(complete.to_numpy(float))
        report.update({"icc_2_1": round(single, 3), "icc_2_k": round(avg, 3),
                       "fleiss_kappa": round(fleiss_kappa(complete.to_numpy(int)), 3),
                       "interpretation": "ICC < 0.5 poor, 0.5-0.75 moderate, 0.75-0.9 good, > 0.9 excellent (Koo & Li 2016)"})
    (OUT / "expert_agreement.json").write_text(json.dumps(report, indent=2))

    key = pd.read_csv(OUT / "expert_pairs_key.csv")
    mean = wide.mean(axis=1).rename("mean_rating")
    labelled = key.merge(mean, left_on="pair_id", right_index=True)
    labelled["label"] = (labelled["mean_rating"] - 1) / 4 * 100
    labelled["label_source"] = "expert"
    labelled.to_csv(OUT / "expert_labels.csv", index=False)
    report["labelled_rows"] = int(len(labelled))
    return report


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    e = sub.add_parser("export")
    e.add_argument("--n", type=int, default=600)
    e.add_argument("--raters", nargs="+", default=["R1", "R2", "R3"])
    i = sub.add_parser("import")
    i.add_argument("sheets", nargs="+", type=Path)
    a = ap.parse_args()
    if a.cmd == "export":
        for path in export(a.n, a.raters):
            print("Wrote", path)
    else:
        print(json.dumps(import_sheets(a.sheets), indent=2))
