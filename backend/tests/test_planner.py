"""Tests for the timeline-aware energy planner (O3)."""

import json
import random
from datetime import date, timedelta
from pathlib import Path

import pytest

import planner
from planner import PlannerProfile, plan, replan

CASES = json.loads((Path(__file__).resolve().parents[2] / "shared" / "planner_reference_cases.json").read_text())


def _profile(i):
    return PlannerProfile(i["sex"], i["age"], i["height_cm"], i["weight_kg"],
                          i["target_weight_kg"], i["activity_level"])


# ---------------------------------------------------------------- reference cases

@pytest.mark.parametrize("case", CASES, ids=[c["label"] for c in CASES])
def test_reference_case_matches_hand_calculation(case):
    i, e = case["input"], case["expected"]
    p = plan(_profile(i), date.fromisoformat(i["goal_date"]), date.fromisoformat(case["today"]))
    assert p.status == e["status"]
    assert p.tier == e["tier"]
    assert abs(p.maintenance_kcal - e["maintenance_kcal"]) <= 1
    assert abs(p.daily_target_kcal - e["daily_target_kcal"]) <= 1
    assert p.effective_goal_date == e["effective_goal_date"]
    assert p.weekly_rate_kg == pytest.approx(e["weekly_rate_kg"], abs=0.01)


def test_fifty_reference_cases():
    assert len(CASES) == 50


# ---------------------------------------------------------------- safety invariants

def _random_profiles(n, seed):
    rng = random.Random(seed)
    for _ in range(n):
        sex = rng.choice(["Male", "Female", "Other"])
        h = rng.uniform(140, 200)
        w = rng.uniform(40, 180)
        yield (
            PlannerProfile(sex, rng.randint(18, 80), h, w, w - rng.uniform(-5, 40),
                           rng.choice(list(planner.ACTIVITY_FACTORS))),
            rng.randint(1, 730),
        )


@pytest.mark.parametrize("seed", range(5))
def test_never_below_floor_or_above_rate_cap(seed):
    today = date(2027, 1, 1)
    for prof, days in _random_profiles(2000, seed):
        p = plan(prof, today + timedelta(days=days), today)
        assert p.daily_target_kcal >= p.intake_floor_kcal, (prof, days, p)
        assert p.weekly_rate_kg <= planner.MAX_WEEKLY_LOSS_KG + 0.005, (prof, days, p)
        for slot_kcal in p.meal_targets_kcal.values():
            assert slot_kcal > 0
        assert p.messages, "every plan explains itself"


def test_unsafe_request_is_never_returned_and_is_explained():
    today = date(2027, 1, 1)
    p = plan(PlannerProfile("Female", 30, 160, 60, 55, "Light"), today + timedelta(days=30), today)
    assert p.status == planner.STATUS_ADJUSTED
    assert p.requested_target_kcal < 1200
    assert p.daily_target_kcal == 1200
    assert p.effective_goal_date == p.earliest_safe_date
    assert "earliest safe date" in " ".join(p.messages)


def test_adjusted_date_is_actually_reachable_at_new_target():
    today = date(2027, 1, 1)
    for prof, days in _random_profiles(500, 99):
        p = plan(prof, today + timedelta(days=days), today)
        if p.status != planner.STATUS_ADJUSTED:
            continue
        eff_days = (date.fromisoformat(p.effective_goal_date) - today).days
        assert p.daily_deficit_kcal * eff_days >= p.weight_to_lose_kg * 7700 - p.daily_deficit_kcal
        # re-planning with the suggested date must be accepted as is
        again = plan(prof, date.fromisoformat(p.effective_goal_date), today, acknowledged_assertive=True)
        assert again.status == planner.STATUS_OK
        # rounding the day count up means the same date needs a slightly
        # smaller deficit, so the target can only rise (the safe direction)
        assert 0 <= again.daily_target_kcal - p.daily_target_kcal <= max(3, p.daily_target_kcal * 0.01)


def test_longer_timeline_never_lowers_the_target():
    today = date(2027, 1, 1)
    prof = PlannerProfile("Male", 40, 175, 95, 85, "Moderate")
    targets = [plan(prof, today + timedelta(days=d), today).daily_target_kcal for d in range(7, 400, 7)]
    assert targets == sorted(targets)


def test_assertive_needs_acknowledgement():
    today = date(2027, 1, 1)
    prof = PlannerProfile("Male", 28, 178, 95, 88, "Moderate")
    goal = today + timedelta(days=56)
    assert plan(prof, goal, today).status == planner.STATUS_NEEDS_ACK
    ok = plan(prof, goal, today, acknowledged_assertive=True)
    assert ok.status == planner.STATUS_OK and ok.tier == "assertive"


def test_meal_split_sums_to_daily_target():
    today = date(2027, 1, 1)
    p = plan(PlannerProfile("Female", 30, 165, 80, 70, "Light"), today + timedelta(days=120), today)
    assert abs(sum(p.meal_targets_kcal.values()) - p.daily_target_kcal) <= 2
    assert p.meal_targets_kcal["Lunch"] == planner.round_half_up(p.daily_target_kcal * 0.35)


def test_goal_date_must_be_in_future():
    today = date(2027, 1, 1)
    with pytest.raises(ValueError):
        plan(PlannerProfile("Female", 30, 165, 80, 70, "Light"), today, today)


def test_round_half_up_matches_dart():
    assert planner.round_half_up(0.5) == 1
    assert planner.round_half_up(2.5) == 3
    assert planner.round_half_up(1199.5) == 1200


# ---------------------------------------------------------------- re-planning

def _series(start, weeks, start_kg, kg_per_week, every=3):
    return [(start + timedelta(days=d), start_kg - kg_per_week * d / 7)
            for d in range(0, weeks * 7 + 1, every)]


def test_replan_waits_for_enough_data():
    today = date(2027, 1, 20)
    prof = PlannerProfile("Female", 30, 165, 80, 70, "Light")
    r = replan(prof, today + timedelta(days=150), today, [(today - timedelta(days=3), 80.2), (today, 80.0)])
    assert not r.applied
    assert r.tdee_adjustment_kcal == 0


def test_replan_lowers_target_when_losing_slower_than_planned():
    start = date(2027, 1, 1)
    today = start + timedelta(days=28)
    goal = start + timedelta(days=180)
    prof = PlannerProfile("Female", 35, 162, 82, 70, "Light")
    planned = plan(prof, goal, start).weekly_rate_kg
    weights = _series(start, 4, 82, planned * 0.3)   # losing at 30% of plan
    r = replan(prof, goal, today, weights)
    assert r.applied and r.method == "rate"
    assert r.tdee_adjustment_kcal < 0
    assert r.observed_weekly_rate_kg < r.planned_weekly_rate_kg
    baseline = plan(PlannerProfile("Female", 35, 162, r.trend_weight_kg, 70, "Light"), goal, today)
    assert r.plan.daily_target_kcal <= baseline.daily_target_kcal
    assert r.plan.daily_target_kcal >= 1200


def test_replan_is_capped_and_never_unsafe():
    start = date(2027, 1, 1)
    today = start + timedelta(days=28)
    prof = PlannerProfile("Female", 50, 155, 75, 65, "Sedentary")
    weights = _series(start, 4, 75, -0.5)  # gaining weight
    r = replan(prof, start + timedelta(days=200), today, weights)
    assert r.applied
    assert abs(r.tdee_adjustment_kcal) <= planner.REPLAN_MAX_ADJUST
    assert r.plan.daily_target_kcal >= r.plan.intake_floor_kcal


def test_replan_uses_logged_intake_when_available():
    start = date(2027, 1, 1)
    today = start + timedelta(days=28)
    prof = PlannerProfile("Male", 40, 178, 95, 85, "Moderate")
    weights = _series(start, 4, 95, 0.5)
    intake = {start + timedelta(days=d): 2000.0 for d in range(29)}
    r = replan(prof, start + timedelta(days=200), today, weights, daily_intake=intake)
    assert r.method == "intake"
    # observed expenditure = 2000 + 0.5*1100 = 2550 kcal
    assert r.applied
