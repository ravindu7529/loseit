"""
make_planner_reference_cases.py

Writes the 50 reference cases used to verify the energy planner (O3:
"100% of 50 reference cases match hand calculation within +/-1 kcal").

The expected values are computed here with plain arithmetic, written out
step by step the way you would on paper. This file deliberately does NOT
import planner.py, so a mistake in the planner cannot also hide in its
own expected answers. The same JSON is read by the Python tests and the
Flutter tests, so both implementations are held to one answer key.

Run:  python tools/make_planner_reference_cases.py
Out:  ../shared/planner_reference_cases.json  and  outputs/planner_reference_cases.csv
"""

import csv
import json
import math
import random
from datetime import date, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT_JSON = ROOT / "shared" / "planner_reference_cases.json"
OUT_CSV = ROOT / "backend" / "outputs" / "planner_reference_cases.csv"

TODAY = date(2027, 1, 4)
FACTORS = {"Sedentary": 1.2, "Light": 1.375, "Moderate": 1.55, "Active": 1.725, "Very Active": 1.9}


def r(x):  # round half up
    return int(math.floor(x + 0.5))


def hand(sex, age, h, w, goal, act, days):
    # Step 1: Mifflin-St Jeor
    sex_const = {"Male": 5, "Female": -161, "Other": -78}[sex]
    rest = 10 * w + 6.25 * h - 5 * age + sex_const
    # Step 2: maintenance
    maint = rest * FACTORS[act]
    # Step 3: floor
    floor = 1500 if sex in ("Male", "Other") else 1200
    lowest_goal = round(18.5 * (h / 100) ** 2, 1)
    lose = max(0, w - goal)
    if goal < lowest_goal:
        return dict(status="target_weight_unsafe", tier="infeasible", maint=r(maint),
                    target=r(max(maint, floor)), date=days, rate=0.0)
    if lose == 0:
        return dict(status="maintain", tier="maintain", maint=r(maint),
                    target=r(max(maint, floor)), date=days, rate=0.0)
    # Step 4: deficit the user's date needs
    need = lose * 7700 / days
    want = maint - need
    rate = lose / days * 7
    # Step 5: biggest safe deficit = smaller of (maintenance - floor) and 1 kg/week (1100 kcal)
    safe = min(maint - floor, 7700 / 7)
    if safe <= 0 or (math.ceil(lose * 7700 / safe) > 3 * 365 and (want < floor or rate > 1.0)):
        return dict(status="no_safe_deficit", tier="infeasible", maint=r(maint),
                    target=floor, date=days, rate=0.0)
    if want < floor or rate > 1.0:
        new_days = math.ceil(lose * 7700 / safe)
        new_rate = safe * 7 / 7700
        tier = "gentle" if new_rate <= 0.25 else "standard" if new_rate <= 0.75 else "assertive"
        return dict(status="adjusted", tier=tier, maint=r(maint), target=r(maint - safe),
                    date=new_days, rate=round(new_rate, 2))
    tier = "gentle" if rate <= 0.25 else "standard" if rate <= 0.75 else "assertive"
    status = "needs_acknowledgement" if tier == "assertive" else "ok"
    return dict(status=status, tier=tier, maint=r(maint), target=r(want), date=days, rate=round(rate, 2))


def main():
    rng = random.Random(2027)
    cases = []

    # Hand-picked cases that exercise every branch, including the
    # proposal's worked example (corrected to a female user, see Ch.2).
    fixed = [
        ("worked example, 1 month", "Female", 30, 160, 60, 55, "Light", 30),
        ("worked example, 2 months", "Female", 30, 160, 60, 55, "Light", 61),
        ("worked example, 3 months", "Female", 30, 160, 60, 55, "Light", 91),
        ("worked example, 6 months", "Female", 30, 160, 60, 55, "Light", 182),
        ("male, rate cap binds", "Male", 35, 180, 110, 90, "Active", 60),
        ("male floor binds", "Male", 60, 165, 70, 65, "Sedentary", 40),
        ("assertive but allowed", "Male", 28, 178, 95, 88, "Moderate", 56),
        ("gentle", "Female", 45, 158, 72, 70, "Sedentary", 120),
        ("already at goal", "Female", 25, 165, 60, 62, "Light", 30),
        ("goal below BMI 18.5", "Female", 22, 170, 60, 50, "Light", 200),
        ("no safe deficit", "Female", 75, 145, 50, 45, "Sedentary", 300),
        ("other sex", "Other", 33, 170, 85, 75, "Light", 150),
    ]
    for label, *args in fixed:
        cases.append((label, *args))

    acts = list(FACTORS)
    while len(cases) < 50:
        sex = rng.choice(["Male", "Female", "Female", "Male", "Other"])
        age = rng.randint(18, 65)
        h = rng.randint(148, 192)
        bmi = rng.uniform(22, 38)
        w = round(bmi * (h / 100) ** 2, 1)
        goal = round(w - rng.uniform(1, 18), 1)
        days = rng.choice([14, 21, 30, 45, 60, 90, 120, 180, 270, 365])
        cases.append((f"random {len(cases) + 1}", sex, age, h, w, goal, rng.choice(acts), days))

    out = []
    for label, sex, age, h, w, goal, act, days in cases:
        e = hand(sex, age, h, w, goal, act, days)
        out.append({
            "label": label,
            "today": TODAY.isoformat(),
            "input": {"sex": sex, "age": age, "height_cm": h, "weight_kg": w,
                      "target_weight_kg": goal, "activity_level": act,
                      "goal_date": (TODAY + timedelta(days=days)).isoformat()},
            "expected": {"status": e["status"], "tier": e["tier"],
                         "maintenance_kcal": e["maint"], "daily_target_kcal": e["target"],
                         "effective_goal_date": (TODAY + timedelta(days=e["date"])).isoformat(),
                         "weekly_rate_kg": e["rate"]},
        })

    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(out, indent=1))
    OUT_CSV.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT_CSV, "w", newline="") as f:
        wr = csv.writer(f)
        wr.writerow(["label", "sex", "age", "height_cm", "weight_kg", "target_kg", "activity",
                     "goal_date", "status", "tier", "maintenance", "target_kcal", "effective_date", "rate"])
        for c in out:
            i, x = c["input"], c["expected"]
            wr.writerow([c["label"], i["sex"], i["age"], i["height_cm"], i["weight_kg"],
                         i["target_weight_kg"], i["activity_level"], i["goal_date"], x["status"],
                         x["tier"], x["maintenance_kcal"], x["daily_target_kcal"],
                         x["effective_goal_date"], x["weekly_rate_kg"]])
    from collections import Counter
    print(f"Wrote {len(out)} cases to {OUT_JSON}")
    print(Counter(c["expected"]["status"] for c in out))


if __name__ == "__main__":
    main()
