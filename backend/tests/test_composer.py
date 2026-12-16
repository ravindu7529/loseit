"""The composer must be safe by construction: every recipe it returns is
re-checked here independently of its own check() function."""

import random

import pytest

import composer as c
import recommender as rec

AVOIDS = ["", "dairy", "coconut", "fish, prawns", "egg", "wheat", "nuts", "mustard",
          "mushroom", "potato", "seafood, soy", "coconut, mustard"]


def _requests(n=300, seed=5):
    rng = random.Random(seed)
    for _ in range(n):
        tags, terms = rec.parse_avoidances(free_text=rng.choice(AVOIDS))
        yield c.Request(rng.choice(list(rec.DIET_RANK)), rng.choice(list(rec.SPICE_RANK)),
                        rng.choice(rec.SLOTS), float(rng.randint(150, 900)), tags, terms,
                        rng.choice(["", "spicy curry", "chicken", "something green", "devilled"]))


def test_every_composed_recipe_respects_the_user():
    made = 0
    for i, req in enumerate(_requests()):
        r = c.compose(req, seed=i)
        if r is None:
            continue
        made += 1
        ids = {x["ingredient_id"] for x in r["Ingredients"]}
        assert rec.DIET_RANK[r["Dietary_Tag"]] <= rec.DIET_RANK[req.dietary_pref]
        assert not set(r["Allergens"]) & req.allergen_tags
        derived = {a for i_ in ids for a in c.TABLE[i_]["allergens"]}
        assert derived <= set(r["Allergens"])
        assert r["Calories_kcal"] <= req.slot_budget_kcal * (1 + rec.SLOT_TOLERANCE)
        text = r["Ingredients_Full"].lower()
        for term in req.avoid_terms:
            assert term not in text, (term, r["Recipe_Name"])
        assert not ids & c.SWEET
        assert r["Origin"] == "composed" and r["Review"]["status"] == "not_reviewed"
        assert r["Meal_Type"] == req.meal_type
    assert made >= 250, f"composer too often gives up ({made}/300)"


def test_prompt_cannot_loosen_the_diet():
    r = c.compose(c.Request("Vegan", "Medium", "Dinner", 500, prompt="chicken curry"), seed=0)
    assert r["Dietary_Tag"] == "Vegan"


def test_named_dish_is_used_when_safe():
    r = c.compose(c.Request("Non-Vegetarian", "Hot", "Dinner", 600, prompt="chicken devilled"), seed=2)
    assert r["Dish_Family"] == "devilled" and r["Main_Ingredient"] == "Chicken"


def test_composed_recipes_are_novel():
    for i in range(100):
        r = c.compose(c.Request("Non-Vegetarian", "Medium", "Lunch", 550), seed=i)
        ids = {x["ingredient_id"] for x in r["Ingredients"]}
        sig = c.signature(ids)
        assert all(not (fam == r["Dish_Family"] and other == sig)
                   for _, fam, other in c.CURATED_SIGNATURES)


def test_impossible_requests_return_none():
    # 60 kcal is below any savoury family's base at a full portion.
    assert c.compose(c.Request("Vegan", "Mild", "Snack", 20), seed=1) is None


def test_compatibility_matrix_rejects_sweet_savoury():
    req = c.Request("Vegan", "Medium", "Dinner", 2000)
    bad = dict(c.FAMILIES["curry"].base, potato=300, kithul_treacle=60)
    assert c.check(bad, "curry", req, 4)["compatible"] is False
    pair = dict(c.FAMILIES["tempered"].base, bitter_gourd=300, potato=150)
    assert c.check(pair, "tempered", req, 4)["compatible"] is False
