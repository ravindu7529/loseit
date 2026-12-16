"""
recommender.py

The hybrid recommender shared by serving (serve.py), training (train.py),
label generation (generate_dataset.py) and evaluation (tools/evaluate_*.py),
so all four use exactly the same rules and features.

Stage 1 - hard constraint layer (never learned, never relaxed):
    * diet:        recipe diet rank <= user's diet rank
    * allergens:   zero tolerance on the recipe's derived Allergens tags
    * avoid terms: any other term the user typed, matched against the full
                   ingredient text
    * review:      recipes a nutritionist rejected are never shown
    * energy:      the recipe must fit the meal slot's calorie budget
                   (budget x 1.15) at a full, 3/4 or 1/2 portion; the
                   largest portion that fits is suggested
Stage 2 - learned ranking: a model scores the survivors from the features
    below; the rule-based baseline ranks them when no model is available.
Stage 3 - explanation: 2-3 plain-language reasons per recipe, generated
    from the same features the model saw.
"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass, field
from typing import Iterable

import numpy as np
import pandas as pd

DIET_RANK = {"Vegan": 0, "Vegetarian": 1, "Pescatarian": 2, "Non-Vegetarian": 3}
SPICE_RANK = {"Mild": 0, "Medium": 1, "Hot": 2}
SLOTS = ("Breakfast", "Lunch", "Dinner", "Snack")
SLOT_TOLERANCE = 0.15
PORTIONS = (1.0, 0.75, 0.5)

ALLERGENS = (
    "fish", "shellfish", "mollusc", "egg", "dairy", "gluten", "peanut",
    "tree_nut", "soy", "sesame", "mustard", "coconut",
)

# Words people type -> allergen tags they mean. Matching is on whole words
# after simple plural stripping, so "prawns" and "nuts" work.
ALLERGEN_SYNONYMS = {
    "fish": ("fish",), "sprat": ("fish",), "tuna": ("fish",), "maldive": ("fish",),
    "shellfish": ("shellfish", "mollusc"), "seafood": ("fish", "shellfish", "mollusc"),
    "prawn": ("shellfish",), "shrimp": ("shellfish",), "crab": ("shellfish",),
    "crustacean": ("shellfish",), "mollusc": ("mollusc",), "cuttlefish": ("mollusc",),
    "squid": ("mollusc",),
    "egg": ("egg",),
    "dairy": ("dairy",), "milk": ("dairy",), "lactose": ("dairy",), "curd": ("dairy",),
    "yogurt": ("dairy",), "yoghurt": ("dairy",), "ghee": ("dairy",), "butter": ("dairy",),
    "cheese": ("dairy",),
    "gluten": ("gluten",), "wheat": ("gluten",), "flour": ("gluten",),
    "peanut": ("peanut",), "groundnut": ("peanut",),
    "nut": ("peanut", "tree_nut"), "tree nut": ("tree_nut",), "tree_nut": ("tree_nut",),
    "cashew": ("tree_nut",), "almond": ("tree_nut",),
    "soy": ("soy",), "soya": ("soy",), "tofu": ("soy",),
    "sesame": ("sesame",), "gingelly": ("sesame",),
    "mustard": ("mustard",),
    "coconut": ("coconut",), "pol": ("coconut",),
}


def _singular(term: str) -> str:
    if term.endswith("ies") and len(term) > 4:
        return term[:-3] + "y"
    if term.endswith("es") and len(term) > 3 and not term.endswith("ces"):
        return term[:-2]
    if term.endswith("s") and len(term) > 3:
        return term[:-1]
    return term


def parse_avoidances(allergens: Iterable[str] | None = None,
                     free_text: str | None = None,
                     avoid_list: Iterable[str] | None = None) -> tuple[set, set]:
    """Split everything the user said into (allergen tags, other terms)."""
    tags = {a for a in (allergens or []) if a in ALLERGENS}
    terms: set[str] = set()
    raw = list(avoid_list or [])
    if free_text:
        raw.extend(re.split(r"[,;\n]", free_text))
    for item in raw:
        t = (item or "").strip().lower()
        if not t:
            continue
        key = t if t in ALLERGEN_SYNONYMS else _singular(t)
        if key in ALLERGEN_SYNONYMS:
            tags.update(ALLERGEN_SYNONYMS[key])
        else:
            terms.add(t)
            terms.add(_singular(t))
    return tags, terms


@dataclass
class UserContext:
    """Everything about the user the recommender needs, already planned."""
    age: int
    gender: str
    bmi: float
    activity_level: str
    dietary_pref: str
    spice_pref: str
    daily_target_kcal: float
    meal_targets_kcal: dict
    goal_tier: str
    weekly_rate_kg: float
    allergen_tags: set = field(default_factory=set)
    avoid_terms: set = field(default_factory=set)

    @classmethod
    def from_plan(cls, *, age, gender, height_cm, weight_kg, activity_level,
                  dietary_pref, spice_pref, plan: dict, allergens=None,
                  allergies_text=None, avoid_list=None) -> "UserContext":
        tags, terms = parse_avoidances(allergens, allergies_text, avoid_list)
        return cls(
            age=int(age), gender=gender,
            bmi=weight_kg / (height_cm / 100) ** 2,
            activity_level=activity_level, dietary_pref=dietary_pref,
            spice_pref=spice_pref,
            daily_target_kcal=float(plan["daily_target_kcal"]),
            meal_targets_kcal=dict(plan["meal_targets_kcal"]),
            goal_tier=plan["tier"] or "maintain",
            weekly_rate_kg=float(plan["weekly_rate_kg"]),
            allergen_tags=tags, avoid_terms=terms,
        )


def prepare_recipes(recipes: list[dict] | pd.DataFrame) -> pd.DataFrame:
    """Add the lower-cased search text and list columns the filters need."""
    df = pd.DataFrame(recipes).copy() if not isinstance(recipes, pd.DataFrame) else recipes.copy()
    if "Allergens" not in df:
        df["Allergens"] = [[] for _ in range(len(df))]
    df["Allergens"] = df["Allergens"].apply(lambda a: list(a) if isinstance(a, (list, tuple)) else [])
    text_cols = ["Recipe_Name", "Main_Ingredient", "Key_Ingredients", "Ingredients_Full"]
    df["_text"] = df[[c for c in text_cols if c in df]].fillna("").astype(str).agg(" ".join, axis=1).str.lower()
    df["_review"] = df["Review"].apply(lambda r: (r or {}).get("status", "pending")) if "Review" in df else "pending"
    if "Dish_Family" not in df:
        df["Dish_Family"] = "other"
    if "Serving_g" not in df:
        df["Serving_g"] = 250
    if "Origin" not in df:
        df["Origin"] = "curated"
    return df


def slot_budget(user: UserContext, slot: str) -> float:
    return float(user.meal_targets_kcal[slot])


def best_portion(kcal: float, budget: float) -> float | None:
    limit = budget * (1 + SLOT_TOLERANCE)
    for p in PORTIONS:
        if kcal * p <= limit:
            return p
    return None


@dataclass
class FilterResult:
    eligible: pd.DataFrame
    excluded: dict


def apply_constraints(recipes: pd.DataFrame, user: UserContext, slot: str | None) -> FilterResult:
    """Stage 1. Every exclusion is counted so the API can explain an empty list."""
    df = recipes
    excluded = {}

    keep = df["Dietary_Tag"].map(DIET_RANK).fillna(3) <= DIET_RANK[user.dietary_pref]
    excluded["diet"] = int((~keep).sum())
    df = df[keep]

    if user.allergen_tags:
        keep = ~df["Allergens"].apply(lambda a: bool(user.allergen_tags.intersection(a)))
        excluded["allergen"] = int((~keep).sum())
        df = df[keep]

    if user.avoid_terms:
        pattern = re.compile("|".join(rf"\b{re.escape(t)}" for t in sorted(user.avoid_terms)))
        keep = ~df["_text"].str.contains(pattern)
        excluded["avoided_ingredient"] = int((~keep).sum())
        df = df[keep]

    keep = df["_review"] != "rejected"
    excluded["rejected_by_reviewer"] = int((~keep).sum())
    df = df[keep]

    if slot:
        keep = df["Meal_Type"] == slot
        excluded["other_meal_slot"] = int((~keep).sum())
        df = df[keep]

    budgets = df["Meal_Type"].map(lambda s: slot_budget(user, slot or s))
    portions = [best_portion(k, b) for k, b in zip(df["Calories_kcal"], budgets)]
    df = df.assign(portion=portions, slot_budget_kcal=budgets.values)
    keep = df["portion"].notna()
    excluded["over_calorie_budget"] = int((~keep).sum())
    df = df[keep].copy()
    return FilterResult(eligible=df, excluded=excluded)


NUMERIC_FEATURES = [
    "age", "bmi", "daily_target_kcal", "weekly_rate_kg", "slot_budget_kcal",
    "portion", "portion_kcal", "calorie_fit", "protein_per_100kcal",
    "fibre_per_100kcal", "energy_density", "spice_distance", "total_time_min",
    "portion_protein_g",
]
CATEGORICAL_FEATURES = [
    "gender", "activity_level", "goal_tier", "dietary_pref", "recipe_diet",
    "slot", "dish_family", "food_group",
]
FEATURES = NUMERIC_FEATURES + CATEGORICAL_FEATURES


def build_features(eligible: pd.DataFrame, user: UserContext) -> pd.DataFrame:
    """Stage 2 input: one row per eligible recipe, columns = FEATURES."""
    kcal = eligible["Calories_kcal"].astype(float).clip(lower=1)
    portion = eligible["portion"].astype(float)
    budget = eligible["slot_budget_kcal"].astype(float)
    portion_kcal = kcal * portion
    return pd.DataFrame({
        "age": user.age,
        "bmi": user.bmi,
        "daily_target_kcal": user.daily_target_kcal,
        "weekly_rate_kg": user.weekly_rate_kg,
        "slot_budget_kcal": budget.values,
        "portion": portion.values,
        "portion_kcal": portion_kcal.values,
        "calorie_fit": np.clip(1 - np.abs(portion_kcal - budget) / budget, 0, 1).values,
        "protein_per_100kcal": (eligible["Protein_g"] / kcal * 100).values,
        "fibre_per_100kcal": (eligible["Fiber_g"] / kcal * 100).values,
        "energy_density": (kcal / eligible["Serving_g"].astype(float).clip(lower=1)).values,
        "spice_distance": (eligible["Spice_Level"].map(SPICE_RANK) - SPICE_RANK[user.spice_pref]).abs().values,
        "total_time_min": (eligible["Prep_Time_Min"] + eligible["Cook_Time_Min"]).values,
        "portion_protein_g": (eligible["Protein_g"] * portion).values,
        "gender": user.gender,
        "activity_level": user.activity_level,
        "goal_tier": user.goal_tier,
        "dietary_pref": user.dietary_pref,
        "recipe_diet": eligible["Dietary_Tag"].values,
        "slot": eligible["Meal_Type"].values,
        "dish_family": eligible["Dish_Family"].values,
        "food_group": eligible["Food_Group"].values,
    }, index=eligible.index)


def rule_based_score(features: pd.DataFrame) -> np.ndarray:
    """The no-ML baseline: calorie fit and protein only (0-100 scale).

    Mirrors RecipeService.baselineScore in the Flutter app. It ignores
    spice, fibre, energy density and dish family on purpose: that gap is
    what the learned model is compared against.
    """
    return (features["calorie_fit"] * 100 * 0.7
            + features["portion_protein_g"].clip(0, 40) * 0.75).to_numpy()


PORTION_TEXT = {1.0: "full", 0.75: "¾", 0.5: "½"}


def _n(x: float) -> int:
    """Round half away from zero, matching Dart's num.round() in the app."""
    return int(math.floor(x + 0.5)) if x >= 0 else -int(math.floor(-x + 0.5))


def reasons(row: pd.Series, user: UserContext) -> list[str]:
    """Stage 3: up to three reasons, strongest first."""
    out: list[tuple[float, str]] = []
    slot = row["slot"].lower()
    if row["portion"] < 1:
        out.append((3.0, f"A {PORTION_TEXT[row['portion']]} portion ({_n(row['portion_kcal'])} kcal) "
                         f"keeps you within your {slot} budget"))
    elif row["calorie_fit"] >= 0.8:
        out.append((2.5, f"Fits your {slot} budget: {_n(row['portion_kcal'])} of "
                         f"{_n(row['slot_budget_kcal'])} kcal"))
    elif row["portion_kcal"] < row["slot_budget_kcal"]:
        out.append((1.0, f"Light option: {_n(row['portion_kcal'])} kcal leaves room in your {slot} budget"))
    if row["portion_protein_g"] >= 20:
        out.append((2.2, f"High in protein ({_n(row['portion_protein_g'])} g) to keep you full"))
    elif row["protein_per_100kcal"] >= 6:
        out.append((1.6, "Good protein for its calories"))
    if row["fibre_per_100kcal"] >= 1.5:
        out.append((1.5, "Rich in fibre for its calories"))
    if row["energy_density"] <= 1.0:
        out.append((1.4, "Low energy density: a filling plate for fewer calories"))
    if row["spice_distance"] == 0:
        out.append((1.2, f"Matches your {user.spice_pref.lower()} spice preference"))
    if row["total_time_min"] <= 25:
        out.append((0.8, f"Quick: ready in about {_n(row['total_time_min'])} minutes"))
    out.sort(key=lambda x: -x[0])
    return [text for _, text in out[:3]] or [f"Suits your {slot} calorie budget"]


def rank(recipes: pd.DataFrame, user: UserContext, slot: str | None, model=None,
         top_n: int = 20) -> tuple[pd.DataFrame, dict, str]:
    """Run all three stages. Returns (top rows with features, exclusions, scorer)."""
    result = apply_constraints(recipes, user, slot)
    eligible = result.eligible
    if eligible.empty:
        return eligible, result.excluded, "none"
    feats = build_features(eligible, user)
    if model is not None:
        scores = model.predict(feats[FEATURES])
        scorer = "model"
    else:
        scores = rule_based_score(feats)
        scorer = "rule_based"
    feats = feats.assign(score=scores)
    top = feats.sort_values("score", ascending=False).head(top_n)
    return top.join(eligible.drop(columns=[c for c in eligible.columns if c in top.columns])), \
        result.excluded, scorer
