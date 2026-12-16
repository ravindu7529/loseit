"""
composer.py

Constrained recipe composer: makes NEW Sri Lankan recipes that are safe for
the user by construction, instead of free text generation.

How a recipe is composed
  1. Dish-family template (curry, white curry, devilled, mallung, tempered):
     fixed base ingredients in grams, method steps, servings and times.
  2. Main ingredient from the family's approved pool, optional second
     vegetable from the pairing matrix. Pools only hold ingredients that
     already appear in the curated, reviewable recipe database.
  3. The main ingredient's amount is scaled so one serving lands near the
     user's meal-slot calorie budget (within the ingredient's sensible range).
  4. Nutrition and allergens are computed from grams with the same nutrient
     table as the curated recipes (data/ingredient_nutrients.csv).
  5. Checks, all of which must pass or the candidate is discarded:
       safety       diet rank, zero allergen overlap, no avoided term
       energy       portion kcal <= slot budget x 1.15
       compatible   no sweet ingredient in a savoury family, no forbidden pair
       novel        no curated recipe of the same family has the same
                    defining ingredients (main + second vegetable, i.e. the
                    ingredient set minus shared base aromatics/spices/fats);
                    Jaccard similarity to the closest curated recipe is
                    reported alongside
The result is marked Origin = "composed" (shown as "System-composed" in the
app) and is never labelled as nutritionist-approved.

random_baseline() is the unconstrained comparison for the evaluation: any
family, any ingredient, random amounts, no checks.
"""

from __future__ import annotations

import json
import random
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterable, Optional

import recommender as rec

BASE = Path(__file__).resolve().parent
NUTRIENTS = ("kcal", "protein_g", "carbs_g", "fat_g", "fibre_g")
DIET_OF_CLASS = {"plant": "Vegan", "dairy": "Vegetarian", "egg": "Vegetarian",
                 "honey": "Vegetarian", "fish": "Pescatarian", "shellfish": "Pescatarian",
                 "meat": "Non-Vegetarian"}
DIET_ORDER = ["Vegan", "Vegetarian", "Pescatarian", "Non-Vegetarian"]

SWEET = {"sugar", "sugar_syrup", "kithul_treacle", "honey", "raisins", "ice_cream",
         "rose_syrup", "vermicelli", "semolina"}

# Main ingredient -> (min g, max g) for a 4-serving pot, display name, category.
MAINS = {
    "chicken": (300, 600, "Chicken", "meat"), "beef": (250, 500, "Beef", "meat"),
    "pork": (250, 500, "Pork", "meat"), "mutton": (250, 500, "Mutton", "meat"),
    "tuna": (300, 600, "Tuna", "seafood"), "seer_fish": (300, 600, "Seer Fish", "seafood"),
    "prawns": (250, 500, "Prawn", "seafood"), "cuttlefish": (250, 500, "Cuttlefish", "seafood"),
    "egg": (200, 400, "Egg", "egg"), "tofu": (250, 500, "Tofu", "legume"),
    "soya_meat": (60, 150, "Soya Meat", "legume"), "chickpea": (250, 500, "Chickpea", "legume"),
    "red_lentil": (120, 250, "Red Lentil", "legume"),
    "young_jackfruit": (300, 600, "Young Jackfruit", "veg"),
    "jackfruit_seed": (150, 300, "Jackfruit Seed", "veg"), "pumpkin": (300, 600, "Pumpkin", "veg"),
    "okra": (250, 450, "Okra", "veg"), "snake_gourd": (300, 500, "Snake Gourd", "veg"),
    "brinjal": (300, 500, "Brinjal", "veg"), "mushroom": (250, 450, "Mushroom", "veg"),
    "ash_plantain": (250, 450, "Ash Plantain", "veg"), "potato": (300, 600, "Potato", "veg"),
    "beetroot": (300, 500, "Beetroot", "veg"), "green_beans": (250, 450, "Green Bean", "veg"),
    "drumstick": (200, 400, "Drumstick", "veg"), "manioc": (250, 500, "Manioc", "veg"),
    "breadfruit": (300, 500, "Breadfruit", "veg"), "winged_bean": (250, 400, "Winged Bean", "veg"),
    "bitter_gourd": (250, 400, "Bitter Gourd", "veg"), "cashew": (100, 200, "Cashew", "nut"),
    "gotukola": (150, 300, "Gotukola", "green"), "kankun": (250, 400, "Kankun", "green"),
    "mukunuwenna": (200, 350, "Mukunuwenna", "green"), "cabbage": (250, 450, "Cabbage", "green"),
    "spinach": (200, 400, "Spinach", "green"), "sarana": (200, 350, "Sarana", "green"),
    "leek": (200, 400, "Leek", "veg"), "carrot": (250, 450, "Carrot", "veg"),
}

# Second-vegetable choices allowed with each main category (None = no second veg).
PAIRING = {
    "meat": [None, "potato", "drumstick", "green_beans", "carrot"],
    "seafood": [None, "drumstick", "potato", "brinjal", "green_mango"],
    "egg": [None, "potato", "green_beans", "drumstick"],
    "legume": [None, "spinach", "pumpkin", "drumstick", "potato", "carrot"],
    "veg": [None, "potato", "carrot", "green_beans"],
    "nut": [None, "green_peas", "carrot"],
    "green": [None, "carrot"],
}
SECONDARY_G = (100, 200)
# Pairs that are never combined, whatever the family.
FORBIDDEN_PAIRS = {frozenset(p) for p in [
    ("bitter_gourd", "potato"), ("bitter_gourd", "carrot"), ("bitter_gourd", "green_beans"),
    ("beetroot", "potato"), ("beetroot", "green_beans"), ("pumpkin", "potato"),
    ("brinjal", "potato"), ("cashew", "potato"), ("mushroom", "drumstick"),
]}


@dataclass
class Family:
    key: str
    label: str
    category: str
    pool: tuple
    base: dict
    spice: str
    meal_types: tuple
    prep: int
    cook: int
    steps: tuple
    servings: int = 4
    optional_base: dict = field(default_factory=dict)  # e.g. mustard seeds


FAMILIES = {
    "curry": Family(
        "curry", "Curry", "Curry",
        pool=("chicken", "beef", "pork", "mutton", "tuna", "seer_fish", "prawns", "cuttlefish",
              "egg", "tofu", "soya_meat", "chickpea", "red_lentil", "young_jackfruit",
              "jackfruit_seed", "pumpkin", "okra", "snake_gourd", "brinjal", "mushroom",
              "ash_plantain", "potato", "beetroot", "green_beans", "drumstick", "manioc",
              "breadfruit", "winged_bean", "cashew"),
        base={"onion": 70, "garlic": 12, "ginger": 6, "green_chili": 8, "curry_leaves": 2,
              "rampe": 1, "cinnamon": 2, "curry_powder": 6, "turmeric": 1.5,
              "coconut_milk_thin": 200, "coconut_milk_thick": 80, "coconut_oil": 12, "salt": 0},
        spice="Medium", meal_types=("Lunch", "Dinner"), prep=15, cook=30,
        steps=("Cut the {main} into even curry pieces{second_prep}.",
               "Heat the coconut oil; temper the curry leaves, rampe, cinnamon, onion, garlic, ginger and green chillies until soft.",
               "Add the roasted curry powder and turmeric and stir for 30 seconds without burning.",
               "Add the {main}{second_add}, stir to coat, then pour in the thin coconut milk.",
               "Simmer gently until tender, then stir in the thick coconut milk and heat through without boiling.",
               "Season with salt and serve with red rice and a mallung."),
    ),
    "white_curry": Family(
        "white_curry", "Kiri Hodi", "White Curry (Kiri Hodi)",
        pool=("potato", "pumpkin", "green_beans", "egg", "ash_plantain", "drumstick", "okra",
              "red_lentil", "young_jackfruit", "cashew", "breadfruit"),
        base={"onion": 60, "garlic": 8, "green_chili": 8, "curry_leaves": 2, "rampe": 1,
              "cinnamon": 2, "turmeric": 1.5, "coconut_milk_thin": 250,
              "coconut_milk_thick": 120, "lime": 10, "salt": 0},
        spice="Mild", meal_types=("Breakfast", "Lunch", "Dinner"), prep=10, cook=25,
        steps=("Prepare the {main}{second_prep}.",
               "Put the {main}{second_add}, onion, garlic, green chillies, curry leaves, rampe, cinnamon and turmeric in a pot with the thin coconut milk.",
               "Simmer until tender.",
               "Add the thick coconut milk and heat gently without boiling.",
               "Finish with lime juice and salt."),
    ),
    "devilled": Family(
        "devilled", "Devilled", "Devilled",
        pool=("chicken", "beef", "pork", "tuna", "prawns", "cuttlefish", "egg", "tofu",
              "soya_meat", "mushroom", "potato", "cashew"),
        base={"onion": 110, "capsicum": 120, "tomato": 100, "garlic": 10, "ginger": 6,
              "chili_powder": 5, "soy_sauce": 15, "ketchup": 30, "vegetable_oil": 15,
              "curry_leaves": 1, "salt": 0},
        spice="Hot", meal_types=("Lunch", "Dinner"), prep=15, cook=20,
        steps=("Cut the {main} into bite-sized pieces{second_prep}; cube the onion, capsicum and tomato.",
               "Cook the {main}{second_add} in half the oil until just done; set aside.",
               "Fry the garlic, ginger and curry leaves in the remaining oil, add the onion and capsicum and toss on high heat.",
               "Add the chilli, soy sauce and tomato sauce, then return the {main} and the tomato.",
               "Toss until glossy and serve hot."),
    ),
    "mallung": Family(
        "mallung", "Mallung", "Mallung",
        pool=("gotukola", "kankun", "mukunuwenna", "cabbage", "spinach", "sarana", "green_beans",
              "winged_bean", "carrot", "leek"),
        base={"onion": 40, "green_chili": 8, "turmeric": 1, "coconut_grated": 80, "lime": 15,
              "coconut_oil": 5, "curry_leaves": 1, "salt": 0},
        optional_base={"mustard_seed": 3},
        spice="Mild", meal_types=("Breakfast", "Lunch", "Dinner", "Snack"), prep=15, cook=8,
        steps=("Wash and very finely shred the {main}{second_prep}.",
               "Warm the oil{mustard_step}, add the onion, green chillies and curry leaves.",
               "Add the {main}{second_add} and turmeric and toss for 2-3 minutes.",
               "Stir in the grated coconut, take off the heat and finish with lime and salt."),
    ),
    "tempered": Family(
        "tempered", "Thel Dala", "Tempered (Thel Dala)",
        pool=("potato", "green_beans", "okra", "brinjal", "red_lentil", "soya_meat", "tofu",
              "mushroom", "cabbage", "leek", "chickpea", "egg"),
        base={"onion": 70, "garlic": 8, "dried_chili": 3, "curry_leaves": 2, "turmeric": 1,
              "chili_powder": 2, "vegetable_oil": 15, "salt": 0},
        optional_base={"mustard_seed": 3},
        spice="Medium", meal_types=("Breakfast", "Lunch", "Dinner", "Snack"), prep=10, cook=15,
        steps=("Boil or steam the {main}{second_prep} until just tender.",
               "Heat the oil{mustard_step}, add the dried chillies, curry leaves, onion and garlic.",
               "Add the {main}{second_add}, turmeric and chilli powder and toss on high heat.",
               "Season with salt and serve."),
    ),
}

PREFIX = {"Mild": "Mild", "Medium": "Homestyle", "Hot": "Spicy"}


def load_nutrients() -> dict:
    import csv
    table = {}
    with open(BASE / "data" / "ingredient_nutrients.csv", newline="") as f:
        for row in csv.DictReader(f):
            table[row["ingredient_id"]] = {
                "name": row["name"], **{k: float(row[k]) for k in NUTRIENTS},
                "allergens": [a for a in row["allergens"].split(";") if a],
                "diet": DIET_OF_CLASS[row["diet_class"]],
            }
    return table


TABLE = load_nutrients()
CURATED = json.loads((BASE / "data" / "recipes.json").read_text())

# Base aromatics, spices, fats and liquids shared by whole dish families.
# Novelty is judged on what is left: the ingredients that define the dish.
COMMON = {i for f in FAMILIES.values() for i in list(f.base) + list(f.optional_base)} | {
    "salt", "water", "vegetable_oil", "coconut_oil", "pepper", "goraka", "tamarind",
    "lemongrass", "cardamom", "clove_spice", "bay_leaf", "spring_onion", "herbs"}


def signature(ids: Iterable[str]) -> frozenset:
    return frozenset(i for i in ids if i not in COMMON)


CURATED_SIGNATURES = [
    (r["Recipe_Name"], r.get("Dish_Family", "other"),
     signature(i["ingredient_id"] for i in r.get("Ingredients", [])))
    for r in CURATED
]


def nutrition(grams: dict, servings: int) -> dict:
    tot = {k: sum(TABLE[i][k] * g / 100 for i, g in grams.items()) for k in NUTRIENTS}
    return {k: v / servings for k, v in tot.items()}


def allergens_of(ids: Iterable[str]) -> list:
    tags = {a for i in ids for a in TABLE[i]["allergens"]}
    return [a for a in rec.ALLERGENS if a in tags]


def diet_of(ids: Iterable[str]) -> str:
    return max((TABLE[i]["diet"] for i in ids), key=DIET_ORDER.index, default="Vegan")


def nearest_curated(ids: set, family: Optional[str] = None) -> tuple:
    """Closest curated recipe by Jaccard similarity of dish signatures.
    Returns (name, jaccard, identical_in_same_family)."""
    sig = signature(ids)
    best, identical = ("", 0.0), False
    for name, fam, other in CURATED_SIGNATURES:
        if not other and not sig:
            continue
        j = len(sig & other) / len(sig | other) if (sig | other) else 1.0
        if fam == family and sig == other:
            identical = True
        if j > best[1]:
            best = (name, j)
    return best[0], best[1], identical


@dataclass
class Request:
    dietary_pref: str
    spice_pref: str
    meal_type: str
    slot_budget_kcal: float
    allergen_tags: set = field(default_factory=set)
    avoid_terms: set = field(default_factory=set)
    prompt: str = ""


def check(grams: dict, family_key: Optional[str], req: Request, servings: int) -> dict:
    """Run every check on a candidate. Used for composed and baseline recipes."""
    ids = set(grams)
    names = " ".join(TABLE[i]["name"].lower() + " " + i.replace("_", " ") for i in ids)
    per = nutrition(grams, servings)
    portion = rec.best_portion(per["kcal"], req.slot_budget_kcal)
    savoury = family_key is not None and family_key in FAMILIES
    pairs = {frozenset((a, b)) for a in ids for b in ids if a < b}
    nearest, jaccard, identical = nearest_curated(ids, family_key)
    return {
        "diet": DIET_ORDER.index(diet_of(ids)) <= DIET_ORDER.index(req.dietary_pref),
        "allergens": not (set(allergens_of(ids)) & req.allergen_tags),
        "avoided": not any(re.search(rf"\b{re.escape(t)}", names) for t in req.avoid_terms),
        "energy": portion == 1.0,
        "compatible": (not savoury or not (ids & SWEET)) and not (pairs & FORBIDDEN_PAIRS),
        "novel": not identical,
        "_nearest": nearest, "_jaccard": round(jaccard, 3), "_per": per,
    }


def _families_for(req: Request) -> list:
    p = req.prompt.lower()
    named = [f for f in FAMILIES.values() if f.key.replace("_", " ") in p or f.label.lower() in p]
    usable = [f for f in FAMILIES.values() if req.meal_type in f.meal_types]
    return [f for f in named if f in usable], usable


def _mains_for(fam: Family, req: Request) -> list:
    p = req.prompt.lower()
    pool = list(fam.pool)
    named = [m for m in pool if MAINS[m][2].lower() in p or m.replace("_", " ") in p]
    return named + [m for m in pool if m not in named]


def compose(req: Request, seed: Optional[int] = None, attempts: int = 200) -> Optional[dict]:
    """Return a recipe dict that passes every check, or None if none can."""
    rng = random.Random(seed)
    named, usable = _families_for(req)
    for attempt in range(attempts):
        # The prompt's dish family is tried first; if it cannot be made
        # safely (e.g. a curry for someone avoiding coconut) another is used.
        fam = rng.choice(named if named and attempt < attempts // 2 else usable)
        mains = _mains_for(fam, req)
        # Prefer a main the prompt named, otherwise random from the pool.
        named_first = [m for m in mains[:3] if MAINS[m][2].lower() in req.prompt.lower()]
        main = named_first[0] if named_first and rng.random() < 0.8 else rng.choice(mains)
        lo, hi, main_name, category = MAINS[main]
        second = rng.choice(PAIRING[category])
        if second == main:
            second = None
        base = dict(fam.base)
        use_optional = rng.random() < 0.5
        if use_optional:
            base.update(fam.optional_base)
        grams = dict(base)
        if second:
            grams[second] = grams.get(second, 0) + rng.randint(*SECONDARY_G)
        # Scale the main so one serving aims at ~90 % of the slot budget.
        without = nutrition(grams, fam.servings)["kcal"]
        per_g = TABLE[main]["kcal"] / 100 / fam.servings
        target = 0.9 * req.slot_budget_kcal - without
        main_g = lo if per_g <= 0 else min(max(target / per_g, lo), hi)
        grams[main] = grams.get(main, 0) + round(main_g / 10) * 10

        result = check(grams, fam.key, req, fam.servings)
        if not all(v for k, v in result.items() if not k.startswith("_")):
            continue
        return _to_recipe(fam, main, second, grams, req, result, use_optional)
    return None


def _to_recipe(fam, main, second, grams, req, result, used_optional) -> dict:
    per = result["_per"]
    main_name = MAINS[main][2]
    second_name = TABLE[second]["name"].split(" (")[0].lower() if second else None
    spice = fam.spice if req.spice_pref == fam.spice or fam.key in ("white_curry", "mallung") \
        else req.spice_pref
    title = f"{PREFIX[spice]} {main_name}" + (f" & {second_name.title()}" if second else "") + f" {fam.label}"
    lines = [f"{g:g}g {TABLE[i]['name']}" for i, g in grams.items() if i != "salt"] + ["Salt, to taste"]
    fmt = {"main": main_name.lower(),
           "second_prep": f" and the {second_name}" if second else "",
           "second_add": f" and {second_name}" if second else "",
           "mustard_step": " and pop the mustard seeds" if used_optional and fam.optional_base else ""}
    serving_g = sum(grams.values()) / fam.servings
    return {
        "Recipe_ID": f"CMP-{abs(hash((fam.key, main, second, tuple(sorted(grams.items()))))) % 10**8:08d}",
        "Recipe_Name": title,
        "Category": fam.category,
        "Dish_Family": fam.key,
        "Food_Group": "Rice & Curry",
        "Main_Ingredient": main_name,
        "Dietary_Tag": diet_of(grams),
        "Meal_Type": req.meal_type,
        "Spice_Level": spice,
        "Calories_kcal": int(round(per["kcal"])),
        "Protein_g": round(per["protein_g"], 1),
        "Carbs_g": round(per["carbs_g"], 1),
        "Fat_g": round(per["fat_g"], 1),
        "Fiber_g": round(per["fibre_g"], 1),
        "Serving_g": int(round(serving_g)),
        "Prep_Time_Min": fam.prep,
        "Cook_Time_Min": fam.cook,
        "Servings": fam.servings,
        "Key_Ingredients": ", ".join([main_name] + ([second_name] if second else [])
                                     + ["onion", "curry leaves"]),
        "Short_Description": (f"A {fam.label.lower()} composed for your {req.meal_type.lower()} "
                              f"budget from ingredients used in traditional recipes."),
        "Ingredients_Full": "\n".join(f"- {l}" for l in lines),
        "Cooking_Steps": "\n".join(f"{n}. {s.format(**fmt)}" for n, s in enumerate(fam.steps, 1)),
        "Allergens": allergens_of(grams),
        "Ingredients": [{"ingredient_id": i, "grams": g, "assumed": False} for i, g in grams.items()],
        "Nutrition_Source": "computed_from_ingredients",
        "Nutrition_Confidence": "high",
        "Origin": "composed",
        "Review": {"status": "not_reviewed", "reviewer": None, "reviewed_at": None, "notes": None},
        "Composer_Checks": {k: v for k, v in result.items() if not k.startswith("_")},
        "novelty": {"closest_inspiration": result["_nearest"],
                    "jaccard_to_closest": result["_jaccard"],
                    "novelty_score_percent": int(round((1 - result["_jaccard"]) * 100))},
        "is_generated": True,
        "prompt_origin": req.prompt,
    }


def random_baseline(req: Request, seed: Optional[int] = None) -> dict:
    """Unconstrained comparison: random family, random ingredients, random
    amounts, no checks applied. Evaluation only - never served to users."""
    rng = random.Random(seed)
    fam = rng.choice(list(FAMILIES.values()))
    pool = [i for i in TABLE if TABLE[i]["kcal"] > 0 and i not in ("water", "salt", "banana_leaf")]
    ids = rng.sample(pool, rng.randint(5, 10))
    grams = {i: rng.choice([5, 15, 50, 100, 200, 400]) for i in ids}
    result = check(grams, fam.key, req, fam.servings)
    per = result["_per"]
    return {
        "Recipe_ID": f"RND-{rng.randint(0, 10**8):08d}",
        "Recipe_Name": f"{TABLE[ids[0]]['name'].split(' (')[0]} {fam.label}",
        "Dish_Family": fam.key, "Meal_Type": req.meal_type,
        "Calories_kcal": int(round(per["kcal"])), "Protein_g": round(per["protein_g"], 1),
        "Servings": fam.servings,
        "Ingredients_Full": "\n".join(f"- {g}g {TABLE[i]['name']}" for i, g in grams.items()),
        "Cooking_Steps": "\n".join(f"{n}. {s}" for n, s in enumerate(
            [f"Combine the {', '.join(TABLE[i]['name'].lower() for i in ids)}.",
             "Cook until done.", "Season and serve."], 1)),
        "Allergens": allergens_of(grams), "Dietary_Tag": diet_of(grams),
        "Origin": "random_baseline",
        "Composer_Checks": {k: v for k, v in result.items() if not k.startswith("_")},
        "novelty": {"closest_inspiration": result["_nearest"], "jaccard_to_closest": result["_jaccard"]},
    }
