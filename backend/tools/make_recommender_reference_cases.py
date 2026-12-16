"""
make_recommender_reference_cases.py

Writes shared/recommender_reference_cases.json: for a spread of users and
meal slots, the exact output of the backend's constraint layer, rule-based
baseline and reasons. mobile/test/recommender_rules_test.dart replays every
case through the Dart mirror (RecommenderRules) and requires identical
results, so the offline app can never be looser than the server.

Run: python tools/make_recommender_reference_cases.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

import recommender as rec  # noqa: E402

OUT = BACKEND.parent / "shared" / "recommender_reference_cases.json"
AVOID_SAMPLES = ["", "", "dairy", "prawns, crab", "wheat", "nuts", "egg", "fish",
                 "coconut", "mushroom, kithul", "soy sauce", "bitter gourd", "seafood",
                 "milk; gluten", "karawila"]


def main(n_cases: int = 40, seed: int = 11) -> None:
    rng = np.random.default_rng(seed)
    recipes = rec.prepare_recipes(json.loads((BACKEND / "data" / "recipes.json").read_text()))
    cases = []
    for i in range(n_cases):
        slot = str(rng.choice(rec.SLOTS))
        budget = float(rng.integers(150, 900))
        avoid = AVOID_SAMPLES[i % len(AVOID_SAMPLES)]
        items = [t for t in avoid.replace(";", ",").split(",") if t.strip()]
        user = rec.UserContext(
            age=30, gender="Female", bmi=27.0, activity_level="Light",
            dietary_pref=str(rng.choice(list(rec.DIET_RANK))),
            spice_pref=str(rng.choice(list(rec.SPICE_RANK))),
            daily_target_kcal=1500.0, meal_targets_kcal={s: budget for s in rec.SLOTS},
            goal_tier="standard", weekly_rate_kg=0.5,
        )
        user.allergen_tags, user.avoid_terms = rec.parse_avoidances(avoid_list=items)
        result = rec.apply_constraints(recipes, user, slot)
        f = rec.build_features(result.eligible, user)
        f["score"] = rec.rule_based_score(f)
        f["Recipe_ID"] = result.eligible["Recipe_ID"].values
        f = f.sort_values(["score", "Recipe_ID"], ascending=[False, True])
        cases.append({
            "slot": slot, "budget": budget, "avoid_items": items,
            "dietary_pref": user.dietary_pref, "spice_pref": user.spice_pref,
            "allergen_tags": sorted(user.allergen_tags),
            "eligible": {rid: p for rid, p in zip(f["Recipe_ID"], f["portion"])},
            "top": [
                {"id": row["Recipe_ID"], "score": round(float(row["score"]), 6),
                 "reasons": rec.reasons(row, user)}
                for _, row in f.head(10).iterrows()
            ],
        })
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text(json.dumps({"cases": cases}, indent=1, ensure_ascii=False))
    print(f"Wrote {len(cases)} cases to {OUT}; eligible sizes:",
          [len(c["eligible"]) for c in cases])


if __name__ == "__main__":
    main()
