"""
evaluate_system.py

Chapter 6 evaluation suite. Every number is computed from the code as it
stands; nothing is typed in. Outputs go to outputs/evaluation/.

  planner     Safety audit of the timeline planner over many random
              profiles and goal dates (floors, rate cap, unsafe targets).
  replan      Simulation of the weekly re-planning loop: simulated people
              whose real energy expenditure differs from the Mifflin-St Jeor
              estimate (sd 8 %), imperfect adherence and noisy weigh-ins.
              Fixed day-one plan vs weekly recalculation from weight vs
              weekly re-planning with expenditure correction: weight error on
              the goal date and share of people within 1 kg of their target.
  recommender Safety audit of /recommend logic for 200 held-out synthetic
              profiles x 4 meal slots (allergen, diet and budget violations
              must be 0), list sizes, catalogue coverage, reasons; plus the
              cross-validated model metrics from train.py.
  latency     Median / p95 latency of /plan, /recommend and
              /generate-recipe through the real FastAPI app (NFR: median
              recommendation < 1 s).
  composer    50 constrained compositions vs 50 unconstrained random
              baseline recipes: automatic check pass rates, and a BLINDED
              rating sheet (shuffled, anonymised, origin hidden) for experts,
              with a separate key file.

Usage: python tools/evaluate_system.py [all|planner|replan|recommender|latency|composer]
"""

from __future__ import annotations

import json
import random
import statistics
import sys
import time
from datetime import date, timedelta
from pathlib import Path

import numpy as np
import pandas as pd

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

import planner  # noqa: E402
import recommender as rec  # noqa: E402

OUT = BACKEND / "outputs" / "evaluation"
TODAY = date(2027, 1, 4)
SEXES = ["Male", "Female", "Other"]
LEVELS = list(planner.ACTIVITY_FACTORS)


def _save(name: str, obj) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / name).write_text(json.dumps(obj, indent=2, default=str))
    print(f"  wrote outputs/evaluation/{name}")


def _random_profile(rng: random.Random) -> planner.PlannerProfile:
    sex = rng.choice(SEXES)
    h = rng.uniform(148, 192)
    w = rng.uniform(19, 42) * (h / 100) ** 2
    return planner.PlannerProfile(sex, rng.randint(18, 75), round(h, 1), round(w, 1),
                                  round(w - rng.uniform(-2, 30), 1), rng.choice(LEVELS))


# ---------------------------------------------------------------------------
def evaluate_planner(n: int = 20000, seed: int = 1) -> dict:
    rng = random.Random(seed)
    statuses, tiers = {}, {}
    floor_violations = rate_violations = unsafe_targets_kept = 0
    shifts = []
    for _ in range(n):
        p = _random_profile(rng)
        goal = TODAY + timedelta(days=rng.randint(1, 730))
        plan = planner.plan(p, goal, TODAY, acknowledged_assertive=rng.random() < 0.5)
        statuses[plan.status] = statuses.get(plan.status, 0) + 1
        tiers[plan.tier] = tiers.get(plan.tier, 0) + 1
        if plan.status in ("ok", "adjusted", "needs_acknowledgement"):
            floor_violations += plan.daily_target_kcal < plan.intake_floor_kcal
            rate_violations += plan.weekly_rate_kg > planner.MAX_WEEKLY_LOSS_KG + 1e-9
        if plan.status == "target_weight_unsafe" and plan.daily_target_kcal < plan.maintenance_kcal:
            unsafe_targets_kept += 1
        if plan.status == "adjusted":
            shifts.append((date.fromisoformat(str(plan.effective_goal_date)) - goal).days)
    result = {
        "profiles": n, "status_counts": statuses, "tier_counts": tiers,
        "floor_violations": floor_violations, "rate_cap_violations": rate_violations,
        "unsafe_targets_kept": unsafe_targets_kept,
        "adjusted_share": round(statuses.get("adjusted", 0) / n, 3),
        "adjusted_date_shift_days": {
            "median": statistics.median(shifts) if shifts else None,
            "p90": float(np.percentile(shifts, 90)) if shifts else None},
    }
    _save("planner_safety.json", result)
    return result


# ---------------------------------------------------------------------------
def _simulate(p: planner.PlannerProfile, goal: date, mode: str,
              rng: np.random.Generator, tdee_error: float) -> dict:
    """mode: "fixed"   - day-one plan kept unchanged to the goal date
             "reweigh" - target recalculated weekly from the latest weight
             "replan"  - weekly recalculation plus the expenditure correction"""
    """Day-by-day energy balance with a person whose true expenditure is
    (1 + tdee_error) x the formula. Weigh-ins weekly with 0.4 kg noise;
    daily intake = plan target + N(0, 150) kcal (imperfect adherence)."""
    weight = p.weight_kg
    adjustment = 0.0
    weigh_ins, intake_log = [], {}
    days = (goal - TODAY).days
    current = planner.plan(p, goal, TODAY, acknowledged_assertive=True)
    for d in range(days):
        today = TODAY + timedelta(days=d)
        if d % 7 == 0 and mode != "fixed":
            measured = weight + rng.normal(0, 0.4)
            weigh_ins.append((today, measured))
            cur_p = planner.PlannerProfile(p.sex, p.age, p.height_cm, round(measured, 1),
                                           p.target_weight_kg, p.activity_level)
            if mode == "replan" and d >= 14:
                r = planner.replan(cur_p, goal, today, weigh_ins, intake_log,
                                   previous_adjustment=adjustment, acknowledged_assertive=True)
                adjustment = r.tdee_adjustment_kcal
                current = r.plan
            else:
                current = planner.plan(cur_p, goal, today, tdee_adjustment=adjustment,
                                       acknowledged_assertive=True)
            if current.status in ("target_weight_unsafe", "no_safe_deficit"):
                break
        intake = current.daily_target_kcal + rng.normal(0, 150)
        intake_log[today] = intake
        true_tdee = (planner.mifflin_st_jeor(p.sex, p.age, p.height_cm, weight)
                     * planner.ACTIVITY_FACTORS[p.activity_level] * (1 + tdee_error))
        weight += (intake - true_tdee) / planner.KCAL_PER_KG
    return {"final_weight": weight, "error_kg": weight - p.target_weight_kg,
            "final_adjustment": adjustment, "final_target": current.daily_target_kcal}


def evaluate_replan(n: int = 300, seed: int = 2) -> dict:
    rng_py = random.Random(seed)
    rows = []
    for i in range(n):
        p = _random_profile(rng_py)
        p = planner.PlannerProfile(p.sex, p.age, p.height_cm, p.weight_kg,
                                   round(p.weight_kg - rng_py.uniform(3, 12), 1), p.activity_level)
        if p.target_weight_kg / (p.height_cm / 100) ** 2 < planner.MIN_TARGET_BMI:
            continue
        first = planner.plan(p, TODAY + timedelta(weeks=rng_py.randint(10, 30)), TODAY,
                             acknowledged_assertive=True)
        if first.status not in ("ok", "adjusted", "needs_acknowledgement"):
            continue
        goal = date.fromisoformat(str(first.effective_goal_date))  # the date the app uses
        err = float(np.random.default_rng(seed + i).normal(0, 0.08))
        fixed = _simulate(p, goal, "fixed", np.random.default_rng(1000 + i), err)
        static = _simulate(p, goal, "reweigh", np.random.default_rng(1000 + i), err)
        adaptive = _simulate(p, goal, "replan", np.random.default_rng(1000 + i), err)
        rows.append({"tdee_error": err, "fixed_error_kg": fixed["error_kg"],
                     "static_error_kg": static["error_kg"],
                     "replan_error_kg": adaptive["error_kg"],
                     "final_adjustment": adaptive["final_adjustment"]})
    df = pd.DataFrame(rows)
    OUT.mkdir(parents=True, exist_ok=True)
    df.to_csv(OUT / "replan_simulation.csv", index=False)

    def summary(col):
        e = df[col]
        return {"mean_abs_error_kg": round(e.abs().mean(), 3), "median_error_kg": round(e.median(), 3),
                "within_1kg": round((e.abs() <= 1).mean(), 3)}
    result = {
        "simulated_people": len(df),
        "assumptions": "true TDEE = formula x (1 + N(0, 0.08)); intake = target + N(0,150) kcal; "
                       "weekly weigh-ins with N(0, 0.4) kg noise; weight responds via 7,700 kcal/kg "
                       "with expenditure recomputed from current weight each day",
        "fixed_plan": summary("fixed_error_kg"),
        "weekly_recalculation_only": summary("static_error_kg"),
        "weekly_replanning": summary("replan_error_kg"),
        "adjustment_vs_true_error_corr": round(df["final_adjustment"].corr(df["tdee_error"]), 3),
    }
    _save("replan_simulation.json", result)
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        fig, ax = plt.subplots(figsize=(7, 4.2))
        bins = np.linspace(-8, 8, 41)
        ax.hist(df["fixed_error_kg"], bins=bins, alpha=0.45, label="Fixed day-one plan", color="#c9a227")
        ax.hist(df["static_error_kg"], bins=bins, alpha=0.5, label="Weekly recalculation only", color="#9a9a9a")
        ax.hist(df["replan_error_kg"], bins=bins, alpha=0.7, label="Weekly re-planning", color="#1b4d3e")
        ax.axvline(0, color="#8c2f1b", ls="--", lw=1)
        ax.set_xlabel("Weight on goal date minus target (kg)")
        ax.set_ylabel("Simulated people")
        ax.set_title("Weight on the goal date: three planning strategies")
        ax.legend(frameon=False)
        fig.tight_layout()
        fig.savefig(OUT / "replan_simulation.png", dpi=150)
        plt.close(fig)
    except Exception as e:  # plotting is optional
        print("  plot skipped:", e)
    return result


# ---------------------------------------------------------------------------
def evaluate_recommender(n_profiles: int = 200, seed: int = 3) -> dict:
    import generate_dataset as gd
    import joblib
    model = joblib.load(BACKEND / "outputs" / "loseit_recommender_model.joblib")
    recipes = rec.prepare_recipes(json.loads((BACKEND / "data" / "recipes.json").read_text()))
    by_id = recipes.set_index("Recipe_ID")
    rng = np.random.default_rng(seed)
    users = gd.synthetic_users(n_profiles, rng)
    violations = {"allergen": 0, "diet": 0, "over_budget": 0, "avoided": 0}
    sizes, shown, reason_counts, empty = [], set(), [], 0
    extra = ["", "", "mushroom", "bitter gourd", "kithul, jaggery", "brinjal", "potato"]
    for i, u in enumerate(users):
        ctx, p = gd.user_context(u)
        ctx.avoid_terms = rec.parse_avoidances(free_text=extra[i % len(extra)])[1]
        if p["status"] in ("target_weight_unsafe", "no_safe_deficit"):
            continue
        for slot in rec.SLOTS:
            top, _, _ = rec.rank(recipes, ctx, slot, model=model, top_n=10)
            sizes.append(len(top))
            if top.empty:
                empty += 1
                continue
            for _, row in top.iterrows():
                r = by_id.loc[row["Recipe_ID"]]
                shown.add(row["Recipe_ID"])
                violations["allergen"] += bool(set(r["Allergens"]) & ctx.allergen_tags)
                violations["diet"] += rec.DIET_RANK[r["Dietary_Tag"]] > rec.DIET_RANK[ctx.dietary_pref]
                violations["over_budget"] += row["portion_kcal"] > p["meal_targets_kcal"][slot] * (1 + rec.SLOT_TOLERANCE) + 1e-6
                violations["avoided"] += any(t in r["_text"] for t in ctx.avoid_terms)
                reason_counts.append(len(rec.reasons(row, ctx)))
    metrics = json.loads((BACKEND / "outputs" / "metrics.json").read_text())
    card = json.loads((BACKEND / "outputs" / "model_card.json").read_text())
    result = {
        "profiles": n_profiles, "queries": len(sizes),
        "constraint_violations": violations,
        "empty_lists": empty, "mean_list_size": round(float(np.mean(sizes)), 2),
        "catalogue_coverage": round(len(shown) / len(recipes), 3),
        "mean_reasons_per_recipe": round(float(np.mean(reason_counts)), 2),
        "served_model": card.get("model"), "label_source": card.get("label_source"),
        "cross_validated_metrics": metrics,
    }
    _save("recommender_audit.json", result)
    return result


# ---------------------------------------------------------------------------
def evaluate_latency(n: int = 200) -> dict:
    from fastapi.testclient import TestClient
    import db
    import serve
    db.check_db_connection = lambda force_check=False: False  # time the app, not MongoDB timeouts
    serve.check_db_connection = db.check_db_connection
    client = TestClient(serve.app)
    body = {"age": 34, "gender": "Female", "height_cm": 158, "weight_kg": 72,
            "target_weight_kg": 62, "activity_level": "Light", "dietary_pref": "Pescatarian",
            "spice_pref": "Medium", "goal_date": "2027-07-01", "today": "2027-01-04",
            "allergies": "shellfish", "meal_type": "Lunch"}
    calls = {
        "/plan": lambda: client.post("/plan", json={**{k: body[k] for k in (
            "age", "height_cm", "weight_kg", "target_weight_kg", "activity_level", "goal_date", "today")},
            "gender": "Female"}),
        "/recommend": lambda: client.post("/recommend", json=body),
        "/generate-recipe": lambda: client.post("/generate-recipe", json={
            "prompt": "spicy fish curry", "dietary_pref": "Pescatarian", "meal_type": "Lunch",
            "allergies": "shellfish", "slot_budget_kcal": 520}),
    }
    result = {}
    for name, call in calls.items():
        assert call().status_code == 200, name  # warm-up and sanity check
        times = []
        for _ in range(n):
            t = time.perf_counter()
            call()
            times.append((time.perf_counter() - t) * 1000)
        result[name] = {"requests": n, "median_ms": round(statistics.median(times), 1),
                        "p95_ms": round(float(np.percentile(times, 95)), 1)}
    result["nfr_median_recommend_under_1s"] = result["/recommend"]["median_ms"] < 1000
    result["note"] = "In-process FastAPI TestClient on the development machine; network time excluded."
    _save("latency.json", result)
    return result


# ---------------------------------------------------------------------------
COMPOSER_RUBRIC = """Rate each dish 1-5 on each criterion (whole numbers):
  authenticity  - would this be recognised as a Sri Lankan dish?
  plausibility  - would the method and ingredient amounts work in a real kitchen?
  appeal        - would you want to eat it?
  plan_fit      - is it a sensible choice for someone losing weight?
You do not know how each dish was produced; judge only what is written."""


def evaluate_composer(n: int = 50, seed: int = 4) -> dict:
    import composer as c
    rng = random.Random(seed)
    avoid = ["", "", "dairy", "shellfish", "coconut", "gluten", "fish", "egg"]
    items, checks = [], {"composed": [], "random_baseline": []}
    made = 0
    while made < n:
        tags, terms = rec.parse_avoidances(free_text=rng.choice(avoid))
        req = c.Request(rng.choice(list(rec.DIET_RANK)), rng.choice(list(rec.SPICE_RANK)),
                        rng.choice(["Lunch", "Dinner", "Lunch", "Breakfast"]),
                        float(rng.randint(300, 700)), tags, terms)
        composed = c.compose(req, seed=rng.randint(0, 10**6))
        if composed is None:
            continue
        made += 1
        baseline = c.random_baseline(req, seed=rng.randint(0, 10**6))
        for kind, r in (("composed", composed), ("random_baseline", baseline)):
            checks[kind].append(r["Composer_Checks"])
            items.append({"kind": kind, "name": r["Recipe_Name"], "meal_type": r["Meal_Type"],
                          "servings": r["Servings"], "kcal_per_serving": r["Calories_kcal"],
                          "ingredients": r["Ingredients_Full"], "method": r["Cooking_Steps"],
                          "jaccard_to_closest": r["novelty"]["jaccard_to_closest"]})
    pass_rates = {kind: {k: round(sum(x[k] for x in xs) / len(xs), 3) for k in xs[0]}
                  for kind, xs in checks.items()}
    for kind, xs in checks.items():
        pass_rates[kind]["all_checks"] = round(sum(all(x.values()) for x in xs) / len(xs), 3)

    rng.shuffle(items)
    sheet, key = [], []
    for i, it in enumerate(items, 1):
        did = f"D{i:03d}"
        sheet.append({"dish_id": did, "name": it["name"], "meal_type": it["meal_type"],
                      "servings": it["servings"], "kcal_per_serving": it["kcal_per_serving"],
                      "ingredients": it["ingredients"], "method": it["method"],
                      "authenticity": "", "plausibility": "", "appeal": "", "plan_fit": "",
                      "comments": ""})
        key.append({"dish_id": did, "kind": it["kind"], "jaccard_to_closest": it["jaccard_to_closest"]})
    OUT.mkdir(parents=True, exist_ok=True)
    pd.DataFrame(sheet).to_csv(OUT / "composer_blinded_rating_sheet.csv", index=False)
    pd.DataFrame(key).to_csv(OUT / "composer_blinded_key_DO_NOT_SHARE.csv", index=False)
    (OUT / "composer_rating_rubric.txt").write_text(COMPOSER_RUBRIC + "\n")
    result = {"pairs": n, "automatic_check_pass_rates": pass_rates,
              "blinded_sheet": "outputs/evaluation/composer_blinded_rating_sheet.csv",
              "key": "outputs/evaluation/composer_blinded_key_DO_NOT_SHARE.csv"}
    _save("composer_evaluation.json", result)
    return result


TASKS = {"planner": evaluate_planner, "replan": evaluate_replan,
         "recommender": evaluate_recommender, "latency": evaluate_latency,
         "composer": evaluate_composer}

if __name__ == "__main__":
    which = sys.argv[1] if len(sys.argv) > 1 else "all"
    for name, fn in TASKS.items():
        if which in ("all", name):
            print(f"[{name}]")
            out = fn()
            print(json.dumps({k: v for k, v in out.items() if k != "cross_validated_metrics"},
                             indent=1, default=str)[:1500])
