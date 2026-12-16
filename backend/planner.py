"""
planner.py - Timeline-aware energy planner (RQ1, objective O3).

Turns a profile, a target weight and a goal date into a safe daily calorie
target. Every number it returns can be reproduced by hand from the
constants below, which is what the reference-case tests check.

Pipeline (proposal Figure 10):

  1. Resting energy: Mifflin-St Jeor (Mifflin et al., 1990).
  2. Maintenance energy (TDEE): resting energy x activity factor
     (FAO, 2004), plus any correction learned by weekly re-planning.
  3. Required deficit: kg to lose x 7,700 kcal/kg / days available
     (Wishnofsky, 1958).
  4. Target = maintenance - required deficit, and implied weekly rate.
  5. Safety check: the target may not go below the intake floor
     (1,200 kcal women, 1,500 kcal men; Jensen et al., 2014) and the rate
     may not exceed 1 kg/week (CDC, n.d.; Lee, 2023). If either fails the
     requested target is never returned: the planner returns the target at
     the largest safe deficit and the earliest date that deficit reaches
     the goal, with an explanation.
  6. Tier: gentle / standard / assertive (needs acknowledgement).
  7. Split the daily target across meal slots.

The module is pure (no I/O, no clock): "today" is always passed in, so the
same inputs always give the same outputs. The Flutter app has a line-by-
line port in mobile/lib/services/energy_planner.dart; both are tested
against shared/planner_reference_cases.json.

Thresholds are defaults from the literature and are to be confirmed with
the consulting nutritionist (proposal section 3.3.2).
"""

from __future__ import annotations

import math
from dataclasses import asdict, dataclass, field
from datetime import date, timedelta
from typing import Dict, List, Optional, Sequence, Tuple

# ---------------------------------------------------------------------------
# Constants (all cited in the report; change them only together with it)
# ---------------------------------------------------------------------------

KCAL_PER_KG = 7700.0  # Wishnofsky (1958)

ACTIVITY_FACTORS: Dict[str, float] = {
    "Sedentary": 1.2,
    "Light": 1.375,
    "Moderate": 1.55,
    "Active": 1.725,
    "Very Active": 1.9,
}

# Minimum daily intake (Jensen et al., 2014). "Other" takes the higher
# floor: the conservative choice when the guideline gives no value.
INTAKE_FLOOR: Dict[str, float] = {"Male": 1500.0, "Female": 1200.0, "Other": 1500.0}

MAX_WEEKLY_LOSS_KG = 1.0  # CDC (n.d.); Lee (2023)

# Plans longer than this are not offered: a deficit that small is within
# the error of the estimate, so the user is told to seek advice instead.
MAX_PLAN_DAYS = 3 * 365

# Tier upper bounds in kg/week (proposal section 3.3.2).
GENTLE_MAX = 0.25
STANDARD_MAX = 0.75
ASSERTIVE_MAX = MAX_WEEKLY_LOSS_KG

# A goal weight below this BMI is refused (WHO underweight cut-off).
MIN_TARGET_BMI = 18.5

# Default meal-slot split, to be reviewed by the nutritionist.
MEAL_SPLIT: Dict[str, float] = {
    "Breakfast": 0.25,
    "Lunch": 0.35,
    "Dinner": 0.30,
    "Snack": 0.10,
}

# Macro split of the daily target (protein / carbs / fat, by energy).
MACRO_SPLIT = {"protein": 0.30, "carbs": 0.40, "fat": 0.30}

# Weekly re-planning.
REPLAN_MIN_DAYS = 14          # need two weeks of data before adjusting
REPLAN_MIN_WEIGH_INS = 3
REPLAN_WINDOW_DAYS = 28       # trend is fitted on the last four weeks
REPLAN_DAMPING = 0.5          # move halfway towards the observed value
REPLAN_MAX_ADJUST = 300.0     # never move expenditure by more than this
REPLAN_INTAKE_COVERAGE = 0.7  # share of days with meals logged to trust intake

DISCLAIMER = (
    "Spice & Scale gives general guidance for healthy adults. It is not "
    "medical advice and does not replace a doctor or dietitian."
)


def round_half_up(x: float) -> int:
    """Round .5 away from zero, the same in Python and Dart.

    Python's round() uses banker's rounding (round(0.5) == 0) while Dart's
    round() does not, so both sides use this rule instead.
    """
    return int(math.floor(x + 0.5)) if x >= 0 else -int(math.floor(-x + 0.5))


# ---------------------------------------------------------------------------
# Data classes
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class PlannerProfile:
    sex: str                 # "Male" | "Female" | "Other"
    age: int
    height_cm: float
    weight_kg: float
    target_weight_kg: float
    activity_level: str      # key of ACTIVITY_FACTORS


@dataclass
class EnergyPlan:
    status: str                      # see STATUS_* below
    tier: str                        # maintain|gentle|standard|assertive|infeasible
    bmr: int
    maintenance_kcal: int
    tdee_adjustment_kcal: int
    intake_floor_kcal: int
    weight_to_lose_kg: float
    days_available: int
    requested_goal_date: str
    requested_daily_deficit_kcal: int
    requested_target_kcal: int       # what the user's date implies (may be unsafe)
    requested_weekly_rate_kg: float
    daily_target_kcal: int           # what the app actually uses (always safe)
    daily_deficit_kcal: int
    weekly_rate_kg: float
    effective_goal_date: str         # requested date, or the earliest safe date
    earliest_safe_date: Optional[str]
    standard_pace_date: Optional[str]
    requires_acknowledgement: bool
    meal_targets_kcal: Dict[str, int]
    macro_targets_g: Dict[str, int]
    min_healthy_target_kg: float
    messages: List[str] = field(default_factory=list)
    disclaimer: str = DISCLAIMER

    def to_dict(self) -> dict:
        return asdict(self)


STATUS_OK = "ok"                                   # requested date is safe
STATUS_NEEDS_ACK = "needs_acknowledgement"         # assertive tier
STATUS_ADJUSTED = "adjusted"                       # date moved to earliest safe date
STATUS_MAINTAIN = "maintain"                       # already at or below target
STATUS_TARGET_UNSAFE = "target_weight_unsafe"      # goal weight under BMI 18.5
STATUS_NO_SAFE_DEFICIT = "no_safe_deficit"         # maintenance <= floor


# ---------------------------------------------------------------------------
# Core formulas
# ---------------------------------------------------------------------------

def mifflin_st_jeor(sex: str, age: int, height_cm: float, weight_kg: float) -> float:
    """Resting energy expenditure, kcal/day (Mifflin et al., 1990).

    The equation defines male (+5) and female (-161) constants only. "Other"
    uses their midpoint (-78) rather than silently picking one.
    """
    base = 10.0 * weight_kg + 6.25 * height_cm - 5.0 * age
    if sex == "Male":
        return base + 5.0
    if sex == "Female":
        return base - 161.0
    return base - 78.0


def activity_factor(level: str) -> float:
    try:
        return ACTIVITY_FACTORS[level]
    except KeyError as exc:
        raise ValueError(f"Unknown activity level '{level}'") from exc


def intake_floor(sex: str) -> float:
    return INTAKE_FLOOR.get(sex, INTAKE_FLOOR["Other"])


def tier_for_rate(weekly_rate_kg: float) -> str:
    if weekly_rate_kg <= 0:
        return "maintain"
    if weekly_rate_kg <= GENTLE_MAX:
        return "gentle"
    if weekly_rate_kg <= STANDARD_MAX:
        return "standard"
    if weekly_rate_kg <= ASSERTIVE_MAX:
        return "assertive"
    return "infeasible"


def split_meals(daily_target: float) -> Dict[str, int]:
    return {slot: round_half_up(daily_target * share) for slot, share in MEAL_SPLIT.items()}


def macro_grams(daily_target: float) -> Dict[str, int]:
    return {
        "protein": round_half_up(daily_target * MACRO_SPLIT["protein"] / 4),
        "carbs": round_half_up(daily_target * MACRO_SPLIT["carbs"] / 4),
        "fat": round_half_up(daily_target * MACRO_SPLIT["fat"] / 9),
    }


def _days_for(kg: float, daily_deficit: float) -> int:
    return int(math.ceil(kg * KCAL_PER_KG / daily_deficit))


# ---------------------------------------------------------------------------
# Planner
# ---------------------------------------------------------------------------

def plan(
    profile: PlannerProfile,
    goal_date: date,
    today: date,
    tdee_adjustment: float = 0.0,
    acknowledged_assertive: bool = False,
) -> EnergyPlan:
    """Build a safe energy plan for reaching ``target_weight_kg`` by ``goal_date``."""
    if profile.height_cm <= 0 or profile.weight_kg <= 0:
        raise ValueError("Height and weight must be positive.")
    days = (goal_date - today).days
    if days < 1:
        raise ValueError("The goal date must be after today.")

    bmr = mifflin_st_jeor(profile.sex, profile.age, profile.height_cm, profile.weight_kg)
    tdee = bmr * activity_factor(profile.activity_level) + tdee_adjustment
    floor = intake_floor(profile.sex)
    h_m = profile.height_cm / 100.0
    min_healthy = round(MIN_TARGET_BMI * h_m * h_m, 1)

    to_lose = max(0.0, profile.weight_kg - profile.target_weight_kg)
    requested_deficit = to_lose * KCAL_PER_KG / days
    requested_target = tdee - requested_deficit
    requested_rate = to_lose / days * 7.0

    # Largest deficit that respects both the floor and the 1 kg/week cap.
    max_safe_deficit = min(tdee - floor, MAX_WEEKLY_LOSS_KG * KCAL_PER_KG / 7.0)
    standard_deficit = min(tdee - floor, STANDARD_MAX * KCAL_PER_KG / 7.0)

    earliest_safe = None
    standard_date = None
    if to_lose > 0 and max_safe_deficit > 0 and _days_for(to_lose, max_safe_deficit) <= MAX_PLAN_DAYS:
        earliest_safe = today + timedelta(days=_days_for(to_lose, max_safe_deficit))
    if to_lose > 0 and standard_deficit > 0 and _days_for(to_lose, standard_deficit) <= MAX_PLAN_DAYS:
        standard_date = today + timedelta(days=_days_for(to_lose, standard_deficit))

    messages: List[str] = []

    def build(status: str, tier: str, target: float, eff_date: date, ack: bool) -> EnergyPlan:
        deficit = max(0.0, tdee - target)
        rate = deficit * 7.0 / KCAL_PER_KG if to_lose > 0 else 0.0
        return EnergyPlan(
            status=status,
            tier=tier,
            bmr=round_half_up(bmr),
            maintenance_kcal=round_half_up(tdee),
            tdee_adjustment_kcal=round_half_up(tdee_adjustment),
            intake_floor_kcal=int(floor),
            weight_to_lose_kg=round(to_lose, 2),
            days_available=days,
            requested_goal_date=goal_date.isoformat(),
            requested_daily_deficit_kcal=round_half_up(requested_deficit),
            requested_target_kcal=round_half_up(requested_target),
            requested_weekly_rate_kg=round(requested_rate, 2),
            daily_target_kcal=round_half_up(target),
            daily_deficit_kcal=round_half_up(deficit),
            weekly_rate_kg=round(rate, 2),
            effective_goal_date=eff_date.isoformat(),
            earliest_safe_date=earliest_safe.isoformat() if earliest_safe else None,
            standard_pace_date=standard_date.isoformat() if standard_date else None,
            requires_acknowledgement=ack,
            meal_targets_kcal=split_meals(round_half_up(target)),
            macro_targets_g=macro_grams(round_half_up(target)),
            min_healthy_target_kg=min_healthy,
            messages=messages,
        )

    # 1. Goal weight itself must be healthy.
    if profile.target_weight_kg < min_healthy:
        messages.append(
            f"A goal of {profile.target_weight_kg:g} kg would put your BMI below "
            f"{MIN_TARGET_BMI}. The lowest healthy goal for your height is "
            f"{min_healthy:g} kg. Your plan below keeps you at maintenance until "
            "you choose a new goal."
        )
        return build(STATUS_TARGET_UNSAFE, "infeasible", max(tdee, floor), goal_date, False)

    # 2. Nothing to lose.
    if to_lose == 0:
        messages.append("You are already at or below your goal weight, so your target is your maintenance energy.")
        return build(STATUS_MAINTAIN, "maintain", max(tdee, floor), goal_date, False)

    # 3. Maintenance already at or under the floor: no safe diet-only deficit.
    requested_ok = requested_target >= floor and requested_rate <= MAX_WEEKLY_LOSS_KG + 1e-9
    if max_safe_deficit <= 0 or (earliest_safe is None and not requested_ok):
        messages.append(
            f"Your estimated maintenance energy ({round_half_up(tdee)} kcal) is too close to "
            f"the safe minimum intake of {int(floor)} kcal for the app to set a safe calorie "
            "deficit. Being more active raises maintenance energy; please also speak to a "
            "doctor or dietitian."
        )
        return build(STATUS_NO_SAFE_DEFICIT, "infeasible", floor, goal_date, False)

    # 4. Requested date is unsafe: never return the unsafe target.
    below_floor = requested_target < floor
    too_fast = requested_rate > MAX_WEEKLY_LOSS_KG + 1e-9
    if below_floor or too_fast:
        reasons = []
        if below_floor:
            reasons.append(
                f"{round_half_up(requested_target)} kcal a day, below the safe minimum of {int(floor)} kcal"
            )
        if too_fast:
            reasons.append(f"losing {requested_rate:.2f} kg a week, above the safe maximum of 1 kg")
        safe_target = tdee - max_safe_deficit
        tier = tier_for_rate(max_safe_deficit * 7.0 / KCAL_PER_KG)
        messages.append(
            f"Reaching {profile.target_weight_kg:g} kg by {goal_date.isoformat()} would mean "
            + " and ".join(reasons) + "."
        )
        messages.append(
            f"The earliest safe date is {earliest_safe.isoformat()}, eating "
            f"{round_half_up(safe_target)} kcal a day. Your plan uses that date instead."
        )
        if standard_date and standard_date != earliest_safe:
            messages.append(
                f"At a steadier pace of up to {STANDARD_MAX} kg a week you would reach it by "
                f"{standard_date.isoformat()}."
            )
        return build(STATUS_ADJUSTED, tier, safe_target, earliest_safe, tier == "assertive")

    # 5. Requested date is safe.
    tier = tier_for_rate(requested_rate)
    if tier == "assertive":
        messages.append(
            f"This goal needs about {requested_rate:.2f} kg of loss a week, the fast end of the "
            "safe range. It is allowed, but please confirm you understand it is demanding."
        )
        if standard_date:
            messages.append(f"A steadier pace would reach your goal by {standard_date.isoformat()}.")
        status = STATUS_OK if acknowledged_assertive else STATUS_NEEDS_ACK
        return build(status, tier, requested_target, goal_date, True)

    messages.append(
        f"Eat about {round_half_up(requested_target)} kcal a day to lose "
        f"{requested_rate:.2f} kg a week and reach {profile.target_weight_kg:g} kg by "
        f"{goal_date.isoformat()}."
    )
    return build(STATUS_OK, tier, requested_target, goal_date, False)


# ---------------------------------------------------------------------------
# Weekly re-planning (proposal section 3.3.2, Hall et al. 2011)
# ---------------------------------------------------------------------------

@dataclass
class ReplanResult:
    applied: bool
    reason: str
    observed_weekly_rate_kg: Optional[float]
    planned_weekly_rate_kg: Optional[float]
    trend_weight_kg: Optional[float]
    tdee_adjustment_kcal: int
    method: Optional[str]            # "intake" | "rate" | None
    plan: EnergyPlan

    def to_dict(self) -> dict:
        d = asdict(self)
        d["plan"] = self.plan.to_dict()
        return d


def _linear_trend(points: Sequence[Tuple[float, float]]) -> Tuple[float, float]:
    """Least-squares slope and intercept for (x, y) points."""
    n = len(points)
    mx = sum(p[0] for p in points) / n
    my = sum(p[1] for p in points) / n
    sxx = sum((p[0] - mx) ** 2 for p in points)
    if sxx == 0:
        return 0.0, my
    sxy = sum((p[0] - mx) * (p[1] - my) for p in points)
    slope = sxy / sxx
    return slope, my - slope * mx


def replan(
    profile: PlannerProfile,
    goal_date: date,
    today: date,
    weigh_ins: Sequence[Tuple[date, float]],
    daily_intake: Optional[Dict[date, float]] = None,
    previous_adjustment: float = 0.0,
    acknowledged_assertive: bool = False,
) -> ReplanResult:
    """Correct the expenditure estimate from the user's real weight trend.

    The static 7,700 kcal/kg rule over-predicts long-term loss (Hall et al.,
    2011; Thomas et al., 2013), so once there are two weeks of weigh-ins the
    planner fits a straight line to the last four weeks and compares the
    observed rate with what the plan assumed:

      * If meals were logged on most days, observed expenditure is
        mean intake + observed loss x 7,700 / 7 ("intake" method).
      * Otherwise the gap between planned and observed loss is converted to
        kcal/day ("rate" method).

    The correction is damped and capped, and the new plan still passes every
    safety check above, so re-planning can never produce an unsafe target.
    """
    def unchanged(reason: str) -> ReplanResult:
        p = plan(profile, goal_date, today, previous_adjustment, acknowledged_assertive)
        return ReplanResult(False, reason, None, None, None,
                            round_half_up(previous_adjustment), None, p)

    window_start = today - timedelta(days=REPLAN_WINDOW_DAYS)
    pts = sorted((d, w) for d, w in weigh_ins if window_start <= d <= today)
    if len(pts) < REPLAN_MIN_WEIGH_INS:
        return unchanged(f"Need at least {REPLAN_MIN_WEIGH_INS} weigh-ins in the last four weeks.")
    span = (pts[-1][0] - pts[0][0]).days
    if span < REPLAN_MIN_DAYS:
        return unchanged(f"Need weigh-ins spanning at least {REPLAN_MIN_DAYS} days.")

    t0 = pts[0][0]
    slope, intercept = _linear_trend([((d - t0).days, w) for d, w in pts])
    observed_rate = -slope * 7.0          # kg lost per week (positive = losing)
    trend_now = intercept + slope * (today - t0).days
    trend_start = intercept

    # What the plan expected over the same window, from the starting weight.
    start_profile = PlannerProfile(profile.sex, profile.age, profile.height_cm,
                                   trend_start, profile.target_weight_kg,
                                   profile.activity_level)
    start_plan = plan(start_profile, goal_date, t0, previous_adjustment, True) if goal_date > t0 else None
    planned_rate = start_plan.weekly_rate_kg if start_plan else 0.0
    planned_tdee = (mifflin_st_jeor(profile.sex, profile.age, profile.height_cm, trend_start)
                    * activity_factor(profile.activity_level) + previous_adjustment)

    method = "rate"
    raw = (observed_rate - planned_rate) * KCAL_PER_KG / 7.0
    if daily_intake:
        logged = [kcal for d, kcal in daily_intake.items() if t0 <= d <= pts[-1][0]]
        if len(logged) >= REPLAN_INTAKE_COVERAGE * (span + 1):
            observed_tdee = sum(logged) / len(logged) + observed_rate * KCAL_PER_KG / 7.0
            raw = observed_tdee - planned_tdee
            method = "intake"

    step = max(-REPLAN_MAX_ADJUST, min(REPLAN_MAX_ADJUST, raw * REPLAN_DAMPING))
    new_adjustment = max(-REPLAN_MAX_ADJUST * 2, min(REPLAN_MAX_ADJUST * 2, previous_adjustment + step))

    current = PlannerProfile(profile.sex, profile.age, profile.height_cm,
                             round(trend_now, 1), profile.target_weight_kg,
                             profile.activity_level)
    new_plan = plan(current, goal_date, today, new_adjustment, acknowledged_assertive)

    if observed_rate < planned_rate:
        why = (f"You lost {observed_rate:.2f} kg a week against the {planned_rate:.2f} kg planned, "
               f"so your body is likely using about {abs(round_half_up(step))} kcal a day less than "
               "estimated. Your target has been updated.")
    elif observed_rate > planned_rate:
        why = (f"You lost {observed_rate:.2f} kg a week, faster than the {planned_rate:.2f} kg planned, "
               f"so your target has been raised by about {abs(round_half_up(step))} kcal a day.")
    else:
        why = "Your weight is tracking the plan, so nothing changed."
    new_plan.messages.insert(0, why)

    return ReplanResult(True, why, round(observed_rate, 2), round(planned_rate, 2),
                        round(trend_now, 1), round_half_up(new_adjustment), method, new_plan)
