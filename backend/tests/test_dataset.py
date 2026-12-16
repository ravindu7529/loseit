"""Checks on the ingredient parser and on the built recipe dataset."""

import json
from pathlib import Path

import pytest

from tools.build_recipe_dataset import (
    ALLERGENS,
    DIET_ORDER,
    DIET_OF_CLASS,
    load_nutrients,
    parse_line,
)

TABLE = load_nutrients()
RECIPES = json.loads((Path(__file__).resolve().parents[1] / "data" / "recipes.json").read_text())


@pytest.mark.parametrize(
    "line, ingredient, grams",
    [
        ("- 450g Chicken, cut into medium pieces", "chicken", 450),
        ("- 2 medium onions, sliced", "onion", 220),
        ("- 1 small onion, finely chopped", "onion", 66),
        ("- 5 cloves garlic, minced", "garlic", 20),
        ("- 1-inch piece ginger, minced", "ginger", 6),
        ("- 2 1/2 tsp roasted curry powder", "curry_powder", 6.2),
        ("- 350ml thin coconut milk (second extract)", "coconut_milk_thin", 350),
        ("- 2 tbsp coconut oil", "coconut_oil", 27.6),
        ("- 1 1/4 cups fresh scraped/grated coconut", "coconut_grated", 99),
        ("- 1/2-1 lime, juiced", "lime", 22.5),
        ("- 1 medium capsicum (bell pepper), sliced", "capsicum", 120),
        ("- 4 fish steaks (seer/thora)", "seer_fish", 480),
        ("- 3 cups basmati or white rice", "rice_white", 612),
        ("- 4 cloves", "clove_spice", 0.4),
        ("- Salt, to taste", "salt", 0),
    ],
)
def test_parse_line(line, ingredient, grams):
    [part] = parse_line(line, TABLE)
    assert part["ingredient_id"] == ingredient
    assert part["grams"] == pytest.approx(grams, abs=0.6)


def test_compound_line_splits_into_parts():
    parts = parse_line("- Crepe batter: 1 cup flour, 1 egg, 1 1/2 cups milk, pinch of salt", TABLE)
    assert [p["ingredient_id"] for p in parts] == ["wheat_flour", "egg", "milk", "salt"]


def test_unquantified_lines_are_marked_assumed():
    [part] = parse_line("- Oil, for deep frying", TABLE)
    assert part["assumed"] and part["grams"] > 0


def test_every_recipe_line_matched_and_dataset_complete():
    assert len(RECIPES) == 300
    for r in RECIPES:
        assert all(p["ingredient_id"] for p in r["Ingredients"]), r["Recipe_ID"]
        assert set(r["Allergens"]) <= set(ALLERGENS)
        assert r["Calories_kcal"] > 0 and r["Serving_g"] > 0


def test_diet_label_never_more_permissive_than_ingredients():
    for r in RECIPES:
        classes = {TABLE[p["ingredient_id"]].diet_class for p in r["Ingredients"]
                   if p["grams"] > 0}
        derived = max((DIET_OF_CLASS[c] for c in classes), key=DIET_ORDER.index, default="Vegan")
        assert DIET_ORDER.index(r["Dietary_Tag"]) >= DIET_ORDER.index(derived), r["Recipe_Name"]


def test_allergen_tags_cover_every_ingredient():
    for r in RECIPES:
        needed = {a for p in r["Ingredients"] if p["grams"] > 0
                  for a in TABLE[p["ingredient_id"]].allergens}
        assert needed <= set(r["Allergens"]), r["Recipe_Name"]


def test_no_recipe_claims_approval_without_a_review():
    for r in RECIPES:
        review = r["Review"]
        if review["status"] == "approved":
            assert review["reviewer"] and review["reviewed_at"], r["Recipe_ID"]
        # Values from approximate reference data are never marked verified.
        if not all(TABLE[p["ingredient_id"]].verified for p in r["Ingredients"]):
            assert r["Nutrition_Verified"] is False


def _sheet(tmp_path, rows):
    from tools.nutritionist_review import REVIEW_COLUMNS
    path = tmp_path / "sheet.csv"
    header = "recipe_id," + ",".join(REVIEW_COLUMNS)
    path.write_text(header + "\n" + "\n".join(rows) + "\n")
    return path


def test_review_import_requires_reviewer_and_date(tmp_path):
    from tools.nutritionist_review import parse_sheet
    with pytest.raises(ValueError, match="reviewer is required"):
        parse_sheet(_sheet(tmp_path, ["SL001,approve,,,2027-01-10,"]))
    with pytest.raises(ValueError, match="YYYY-MM-DD"):
        parse_sheet(_sheet(tmp_path, ["SL001,approve,,AB,soon,"]))
    with pytest.raises(ValueError, match="unknown recipe_id"):
        parse_sheet(_sheet(tmp_path, ["SL999,approve,,AB,2027-01-10,"]))


def test_review_import_reads_decisions(tmp_path):
    from tools.nutritionist_review import parse_sheet
    got = parse_sheet(_sheet(tmp_path, [
        "SL001,approve,,AB,2027-01-10,ok",
        "SL007,revise,4,AB,2027-01-10,servings too few",
        "SL002,,,,,",
    ]))
    assert got["SL001"]["status"] == "approved"
    assert got["SL007"] == {"status": "needs_revision", "reviewer": "AB",
                            "reviewed_at": "2027-01-10", "notes": "servings too few",
                            "corrected_servings": 4}
    assert "SL002" not in got
