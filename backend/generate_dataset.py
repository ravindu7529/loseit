"""
generate_dataset.py

Builds the (user, meal slot, recipe) table the recommender is trained on.

LABEL PROVENANCE - read before quoting any result:
  label_source = "synthetic". These labels come from a programmed
  utility function plus noise, not from people. They exist so the whole
  training / evaluation pipeline can be built and tested before the
  nutritionist's ratings arrive. Metrics on these labels show that the
  pipeline works and how well each model family can recover a known
  function; they are NOT evidence that recommendations are good for real
  users. Once tools/expert_labels.py has imported real ratings, train with
  LABEL_SOURCE=expert.

Population: synthetic adults (18-65) with a target weight and a goal date,
so every user has a real plan from planner.py (tier, daily target, slot
budgets). Each user is paired with two meal slots; only recipes that pass
the hard constraint layer in recommender.py are labelled, exactly as at
serving time.

The synthetic utility is deliberately richer than the rule-based baseline
(which uses calorie fit and protein only): it also rewards fibre, low
energy density, spice match and quick recipes, weights calorie fit more
for faster plans, and adds a per-user dish-family taste and noise.
"""

from __future__ import annotations

import json
from datetime import date, timedelta
from pathlib import Path

import numpy as np
import pandas as pd

import planner
import recommender as rec

RNG_SEED = 42
N_USERS = 2000
TODAY = date(2027, 1, 4)
BASE = Path(__file__).resolve().parent

ACTIVITY_LEVELS = ["Sedentary", "Light", "Moderate", "Active", "Very Active"]
DIETARY_PREFS = ["Non-Vegetarian", "Pescatarian", "Vegetarian", "Vegan"]
SPICE_LEVELS = ["Mild", "Medium", "Hot"]
ALLERGY_CHOICES = [(), (), (), (), ("shellfish",), ("dairy",), ("gluten",),
                   ("tree_nut", "peanut"), ("fish", "shellfish", "mollusc"), ("egg",)]


def synthetic_users(n: int, rng: np.random.Generator) -> list[dict]:
    users = []
    for uid in range(n):
        gender = rng.choice(["Male", "Female", "Other"], p=[0.48, 0.48, 0.04])
        age = int(rng.integers(18, 66))
        height = float(np.clip(rng.normal(172 if gender == "Male" else 160, 7), 145, 195))
        bmi = rng.uniform(23, 36)
        weight = round(bmi * (height / 100) ** 2, 1)
        target = round(max(weight - rng.uniform(2, 18), 20 * (height / 100) ** 2), 1)
        weeks = int(rng.integers(4, 60))
        users.append({
            "user_id": uid, "gender": str(gender), "age": age, "height_cm": height,
            "weight_kg": weight, "target_weight_kg": target,
            "activity_level": str(rng.choice(ACTIVITY_LEVELS, p=[0.33, 0.3, 0.24, 0.1, 0.03])),
            "dietary_pref": str(rng.choice(DIETARY_PREFS, p=[0.55, 0.15, 0.22, 0.08])),
            "spice_pref": str(rng.choice(SPICE_LEVELS, p=[0.25, 0.45, 0.30])),
            "allergens": ALLERGY_CHOICES[int(rng.integers(len(ALLERGY_CHOICES)))],
            "goal_date": TODAY + timedelta(weeks=weeks),
        })
    return users


def user_context(u: dict) -> tuple[rec.UserContext, dict]:
    p = planner.plan(
        planner.PlannerProfile(u["gender"], u["age"], u["height_cm"], u["weight_kg"],
                               u["target_weight_kg"], u["activity_level"]),
        u["goal_date"], TODAY, acknowledged_assertive=True,
    ).to_dict()
    ctx = rec.UserContext.from_plan(
        age=u["age"], gender=u["gender"], height_cm=u["height_cm"], weight_kg=u["weight_kg"],
        activity_level=u["activity_level"], dietary_pref=u["dietary_pref"],
        spice_pref=u["spice_pref"], plan=p, allergens=u["allergens"],
    )
    return ctx, p


def synthetic_utility(f: pd.DataFrame, family_taste: dict, rng: np.random.Generator) -> np.ndarray:
    """The hidden function the models try to recover (0-100)."""
    tier_weight = f["goal_tier"].map({"gentle": 0.8, "standard": 1.0, "assertive": 1.25,
                                      "maintain": 0.7}).fillna(1.0)
    calorie = 100 * f["calorie_fit"] ** 1.5 * tier_weight
    protein = 100 * np.tanh(f["protein_per_100kcal"] / 7)
    fibre = 100 * np.tanh(f["fibre_per_100kcal"] / 1.8)
    density = 100 * np.clip(1.6 - f["energy_density"], 0, 1)
    spice = f["spice_distance"].map({0: 100, 1: 45, 2: 0})
    speed = 100 * np.clip(1 - (f["total_time_min"] - 20) / 70, 0, 1)
    portion_penalty = (1 - f["portion"]) * 30
    taste = f["dish_family"].map(family_taste).fillna(0)
    u = (0.34 * calorie + 0.20 * protein + 0.10 * fibre + 0.10 * density
         + 0.16 * spice + 0.10 * speed - portion_penalty + taste)
    return np.clip(u + rng.normal(0, 4, size=len(f)), 0, 100).to_numpy()


def build(n_users: int = N_USERS, seed: int = RNG_SEED) -> pd.DataFrame:
    rng = np.random.default_rng(seed)
    recipes = rec.prepare_recipes(json.loads((BASE / "data" / "recipes.json").read_text()))
    families = sorted(recipes["Dish_Family"].unique())
    rows = []
    for u in synthetic_users(n_users, rng):
        ctx, p = user_context(u)
        if p["status"] in ("target_weight_unsafe", "no_safe_deficit"):
            continue
        family_taste = {fam: rng.normal(0, 6) for fam in families}
        for slot in rng.choice(rec.SLOTS, size=2, replace=False, p=[0.2, 0.32, 0.32, 0.16]):
            result = rec.apply_constraints(recipes, ctx, str(slot))
            if result.eligible.empty:
                continue
            f = rec.build_features(result.eligible, ctx)
            f["label"] = synthetic_utility(f, family_taste, rng)
            f["baseline_score"] = rec.rule_based_score(f)
            f["user_id"] = u["user_id"]
            f["query_id"] = f"{u['user_id']}:{slot}"
            f["recipe_id"] = result.eligible["Recipe_ID"].values
            # Context for human raters only (not model features).
            f["spice_pref"] = ctx.spice_pref
            f["allergens_avoided"] = ";".join(sorted(ctx.allergen_tags))
            rows.append(f)
    data = pd.concat(rows, ignore_index=True)
    data["label_source"] = "synthetic"
    return data


if __name__ == "__main__":
    data = build()
    out = BASE / "outputs" / "training_dataset.csv"
    data.to_csv(out, index=False)
    print(f"Saved {len(data):,} rows, {data.user_id.nunique()} users, "
          f"{data.query_id.nunique()} (user, slot) queries -> {out}")
    print(data[["label", "baseline_score"]].describe().round(2))
