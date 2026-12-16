"""
build_recipe_dataset.py

Rebuilds data/recipes.json from the curated spreadsheet so that every
nutrition value is *computed from ingredient quantities* instead of being
typed in per recipe.

Pipeline (Chapter 4, "Recipe knowledge base"):
  1. Read Ingredients_Full for each of the 300 curated recipes.
  2. Parse every line into (quantity, unit, size) and match it to a row of
     data/ingredient_nutrients.csv by an ordered keyword table.
  3. Convert to grams (mass units directly; volume via the ingredient's
     density; counts via the ingredient's unit weight).
  4. Sum nutrients and divide by Servings -> per-serving values.
  5. Derive allergen tags and the strictest diet class from the matched
     ingredients, and flag any disagreement with the curated Dietary_Tag.
  6. Attach review metadata. Every recipe starts as "pending": approval is
     only ever recorded by tools/import_nutritionist_review.py from a real
     reviewer's sheet.

Honesty notes for the report:
  - The nutrient table currently holds approximate generic reference values
    (source = approx_generic_reference, verified = false). The fcdb_code
    column is left empty for the researcher to fill from the Sri Lankan
    Food Composition Database; re-running this script then recomputes
    every recipe.
  - Lines with no quantity ("Oil, for deep frying", "Cashews, for garnish")
    use a documented default and are marked assumed=True. Each recipe gets a
    nutrition_confidence from the share of its energy that came from
    assumed lines.

Run:  python tools/build_recipe_dataset.py
Outputs:
  data/recipes.json                       (also copied to the Flutter asset)
  outputs/dataset_build_report.json       (coverage, assumptions, diet fixes)
  outputs/recipe_nutrition_changes.csv    (old vs new per-serving values)
"""

from __future__ import annotations

import csv
import json
import re
import shutil
import sys
from collections import Counter
from dataclasses import dataclass
from fractions import Fraction
from pathlib import Path

import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent))
from nutritionist_review import load_reviews  # noqa: E402

BACKEND = Path(__file__).resolve().parents[1]
PROJECT = BACKEND.parent
XLSX = PROJECT.parent / "Sri_Lankan_Recipe_Database_updated.xlsx"
NUTRIENTS_CSV = BACKEND / "data" / "ingredient_nutrients.csv"
RECIPES_JSON = BACKEND / "data" / "recipes.json"
# Frozen copy of the first dataset (hand-entered per-recipe nutrition), kept
# for the before/after comparison and for image URLs.
LEGACY_JSON = BACKEND / "data" / "recipes_legacy_v1.json"
MOBILE_ASSET = PROJECT / "mobile" / "assets" / "data" / "recipes.json"
OUT = BACKEND / "outputs"

NUTRIENTS = ("kcal", "protein_g", "carbs_g", "fat_g", "fibre_g")

# Allergen vocabulary used across the system (proposal section 3.4).
ALLERGENS = (
    "fish", "shellfish", "mollusc", "egg", "dairy", "gluten", "peanut",
    "tree_nut", "soy", "sesame", "mustard", "coconut",
)

DIET_ORDER = ["Vegan", "Vegetarian", "Pescatarian", "Non-Vegetarian"]
DIET_OF_CLASS = {
    "plant": "Vegan", "dairy": "Vegetarian", "egg": "Vegetarian",
    "honey": "Vegetarian", "fish": "Pescatarian", "shellfish": "Pescatarian",
    "meat": "Non-Vegetarian",
}

# ---------------------------------------------------------------------------
# Ingredient matching: first rule whose pattern is found in the cleaned,
# lower-cased line wins, so specific rules come before general ones.
# ---------------------------------------------------------------------------
MATCH_RULES: list[tuple[str, str]] = [
    (r"coconut oil", "coconut_oil"),
    (r"thin coconut milk|water or thin coconut milk", "coconut_milk_thin"),
    (r"(extra )?thick coconut milk", "coconut_milk_thick"),
    (r"coconut milk", "coconut_milk"),
    (r"king coconut", "king_coconut"),
    (r"roasted grated coconut", "coconut_roasted"),
    (r"(scraped|grated) coconut|fresh grated coconut", "coconut_grated"),
    (r"mixed vegetables", "mixed_vegetables"),
    (r"rice flour|roasted rice flour", "rice_flour"),
    (r"kurakkan", "kurakkan_flour"),
    (r"urad", "urad_dal"),
    (r"red lentil|parippu", "red_lentil"),
    (r"chickpea|kadala", "chickpea"),
    (r"katta sambol", "katta_sambol"),
    (r"seeni sambol", "seeni_sambol"),
    (r"string hoppers?", "string_hoppers"),
    (r"hopper batter", "hopper_batter"),
    (r"godamba", "godamba_roti"),
    (r"puff pastry", "puff_pastry"),
    (r"breadcrumbs", "breadcrumbs"),
    (r"semolina", "semolina"),
    (r"vermicelli", "vermicelli"),
    (r"(plain |bread )?flour", "wheat_flour"),
    (r"cooked rice", "rice_cooked"),
    (r"red rice", "rice_red"),
    (r"\brice\b", "rice_white"),
    (r"curry powder|biryani curry powder", "curry_powder"),
    (r"turmeric", "turmeric"),
    (r"mustard seed", "mustard_seed"),
    (r"chili (powder|flakes|paste)|chili flakes|chilli flakes", "chili_powder"),
    (r"dried (red )?chil", "dried_chili"),
    (r"green chil|\bchilies\b|\bchili\b", "green_chili"),
    (r"capsicum|bell pepper", "capsicum"),
    (r"pepper", "pepper"),
    (r"garlic", "garlic"),
    (r"ginger", "ginger"),
    (r"curry leaves", "curry_leaves"),
    (r"rampe|pandan", "rampe"),
    (r"lemongrass", "lemongrass"),
    (r"cinnamon", "cinnamon"),
    (r"cardamom", "cardamom"),
    (r"\bcloves\b(?!.*garlic)", "clove_spice"),
    (r"bay leaf", "bay_leaf"),
    (r"mixed spice|nutmeg", "mixed_spice"),
    (r"goraka", "goraka"),
    (r"tamarind", "tamarind"),
    (r"\blime\b", "lime"),
    (r"maldive fish", "maldive_fish"),
    (r"dried sprats|halmasso", "dried_sprats"),
    (r"dried fish|karawala", "dried_fish"),
    (r"cooked fish", "cooked_fish"),
    (r"seer|thora", "seer_fish"),
    (r"tuna|\bfish\b", "tuna"),
    (r"prawn", "prawns"),
    (r"crab", "crab"),
    (r"cuttlefish", "cuttlefish"),
    (r"minced meat", "minced_meat"),
    (r"chicken", "chicken"),
    (r"beef", "beef"),
    (r"mutton", "mutton"),
    (r"pork", "pork"),
    (r"\beggs?\b", "egg"),
    (r"tofu", "tofu"),
    (r"soya meat", "soya_meat"),
    (r"soy sauce", "soy_sauce"),
    (r"tomato sauce|ketchup", "ketchup"),
    (r"tomato", "tomato"),
    (r"vinegar", "vinegar"),
    (r"pumpkin|wattakka", "pumpkin"),
    (r"okra|bandakka", "okra"),
    (r"snake gourd|pathola", "snake_gourd"),
    (r"brinjal|eggplant", "brinjal"),
    (r"mushroom", "mushroom"),
    (r"green mango", "green_mango"),
    (r"elumas", "elumas"),
    (r"jackfruit seed|kos ata", "jackfruit_seed"),
    (r"jackfruit|polos", "young_jackfruit"),
    (r"ash plantain|alu kesel", "ash_plantain"),
    (r"potato", "potato"),
    (r"winged bean|dara dambala", "winged_bean"),
    (r"spinach|nivithi", "spinach"),
    (r"kankun", "kankun"),
    (r"mukunuwenna", "mukunuwenna"),
    (r"gotukola|pennywort", "gotukola"),
    (r"sarana", "sarana"),
    (r"grated carrot|\bcarrot", "carrot"),
    (r"cabbage", "cabbage"),
    (r"beetroot", "beetroot"),
    (r"bitter gourd|karawila", "bitter_gourd"),
    (r"cashew", "cashew"),
    (r"pineapple", "pineapple"),
    (r"breadfruit", "breadfruit"),
    (r"green beans|bonchi", "green_beans"),
    (r"green peas", "green_peas"),
    (r"drumstick|murunga", "drumstick"),
    (r"manioc|kappa", "manioc"),
    (r"spring onion", "spring_onion"),
    (r"\bleeks?\b", "leek"),
    (r"onion", "onion"),
    (r"ghee", "ghee"),
    (r"butter", "butter"),
    (r"buffalo milk", "buffalo_milk"),
    (r"yogurt|curd", "yogurt"),
    (r"\bmilk\b", "milk"),
    (r"treacle|jaggery", "kithul_treacle"),
    (r"honey", "honey"),
    (r"rose syrup", "rose_syrup"),
    (r"sugar", "sugar"),
    (r"raisins", "raisins"),
    (r"sabja|basil", "basil_seeds"),
    (r"beli|ranawara", "herbal_flowers"),
    (r"rosewater|vanilla|baking powder|yeast", "flavouring"),
    (r"brandy", "brandy"),
    (r"\boil\b", "vegetable_oil"),
    (r"salt", "salt"),
    (r"water", "water"),
]
_COMPILED_RULES = [(re.compile(p), ing) for p, ing in MATCH_RULES]

# Lines without a usable quantity: (pattern on the whole line) -> list of
# (ingredient_id, grams). Every one of these is recorded as an assumption.
ASSUMED_LINES: list[tuple[str, list[tuple[str, float]]]] = [
    (r"^oil, for deep frying", [("vegetable_oil", 30)]),
    (r"^oil, for shallow frying", [("vegetable_oil", 15)]),
    (r"^oil\b", [("vegetable_oil", 15)]),
    (r"saffron soaked in 2 tbsp warm milk", [("milk", 31)]),
    (r"^a handful of mint and coriander", [("herbs", 10)]),
    (r"^coriander leaves", [("herbs", 5)]),
    (r"^flesh and water of 1-2 king coconuts", [("king_coconut", 525)]),
    (r"^a squeeze of lime", [("lime", 5)]),
    (r"^zest of", [("lime", 2)]),
    (r"^a rich, thick coconut curry base", [("coconut_curry_base", 300)]),
    (r"^a few tablespoons seeni sambol", [("seeni_sambol", 45)]),
    (r"^a few tablespoons brinjal moju", [("brinjal_moju", 45)]),
    (r"^a thick mixed-vegetable coconut curry", [("vegetable_coconut_curry", 300)]),
    (r"^lentil cutlets or spiced fried cashews", [("cashew", 60)]),
    (r"^a spiced chicken or vegetable gravy", [("spiced_gravy", 300)]),
    (r"^fried onions", [("fried_onion", 20)]),
    (r"^small portions of", [("mixed_curries", 400)]),
    (r"^hopper batter \(as for plain hoppers, scaled", [("hopper_batter", 450)]),
    (r"^hopper batter", [("hopper_batter", 300)]),
    (r"^sugar syrup", [("sugar_syrup", 60)]),
    (r"^cashews and raisins", [("cashew", 15), ("raisins", 15)]),
    (r"^cashews, for garnish", [("cashew", 15)]),
    (r"^chopped nuts", [("cashew", 15)]),
    (r"^kithul treacle, to serve", [("kithul_treacle", 60)]),
    (r"^a large handful of gotukola", [("gotukola", 40)]),
    (r"^a few strands of cooked vermicelli", [("vermicelli", 15)]),
    (r"^a scoop of vanilla", [("ice_cream", 70)]),
    (r"^honey or sugar|^honey, to taste", [("honey", 10)]),
    (r"^freshly ground black pepper|^salt and pepper", [("pepper", 1)]),
    (r"^banana leaf", [("banana_leaf", 0)]),
    (r"^(salt|pinch of salt)", [("salt", 0)]),
    (r"^(water|warm water|ice)\b", [("water", 0)]),
    (r"^pinch of (sugar)", [("sugar", 0.5)]),
    (r"^pinch of (turmeric|nutmeg)", [("turmeric", 0.3)]),
]
_COMPILED_ASSUMED = [(re.compile(p), parts) for p, parts in ASSUMED_LINES]

ML_PER_UNIT = {"ml": 1, "l": 1000, "litre": 1000, "cup": 240, "tbsp": 15, "tsp": 5}
COUNT_UNITS = {
    "clove", "sprig", "piece", "stick", "stalk", "sheet", "pod", "inch",
    "batch", "steak", "drumstick", "strip",
}
SIZE_FACTOR = {"small": 0.6, "medium": 1.0, "large": 1.4}
# Unit weights that depend on the unit word rather than the ingredient.
UNIT_WEIGHT_OVERRIDES = {("ginger", "inch"): 6.0}

QTY = r"(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?|½|¼|¾)"
QTY_RE = re.compile(rf"^{QTY}(?:\s*-\s*{QTY}(?![-\w]))?")
UNIT_RE = re.compile(
    r"^[\s-]*(g|kg|ml|l|litres?|cups?|tbsp|tsp|cloves?|sprigs?|pieces?|"
    r"sticks?|stalks?|sheets?|pods?|inch|batch|steaks?|strips?)\b"
)
SIZE_RE = re.compile(r"^\s*(small|medium|large)\b")


def _num(text: str) -> float:
    text = text.strip()
    text = {"½": "1/2", "¼": "1/4", "¾": "3/4"}.get(text, text)
    return float(sum(Fraction(p) for p in text.split()))


@dataclass
class Ingredient:
    id: str
    name: str
    per100: dict
    allergens: tuple
    diet_class: str
    density: float | None
    unit_weight: float | None
    fcdb_code: str
    source: str
    verified: bool


def load_nutrients() -> dict[str, Ingredient]:
    table = {}
    with open(NUTRIENTS_CSV, newline="") as f:
        for row in csv.DictReader(f):
            table[row["ingredient_id"]] = Ingredient(
                id=row["ingredient_id"],
                name=row["name"],
                per100={k: float(row[k]) for k in NUTRIENTS},
                allergens=tuple(a for a in row["allergens"].split(";") if a),
                diet_class=row["diet_class"],
                density=float(row["density_g_per_ml"]) if row["density_g_per_ml"] else None,
                unit_weight=float(row["unit_weight_g"]) if row["unit_weight_g"] else None,
                fcdb_code=row["fcdb_code"],
                source=row["source"],
                verified=row["verified"].strip().lower() == "true",
            )
    unknown = {a for i in table.values() for a in i.allergens} - set(ALLERGENS)
    if unknown:
        raise ValueError(f"Unknown allergen tags in nutrient table: {unknown}")
    return table


def match_ingredient(text: str) -> str | None:
    for pattern, ing in _COMPILED_RULES:
        if pattern.search(text):
            return ing
    return None


def _strip_alternatives(text: str) -> str:
    # "(or a pinch of turmeric)" and "chili paste or chili flakes": the first
    # alternative is the one the recipe is costed with.
    text = re.sub(r"\((or|as|see|optional|kept)\b[^)]*\)?", "", text)
    text = re.sub(r"\s+or\s+.*$", "", text)
    return text


def parse_line(line: str, table: dict[str, Ingredient]) -> list[dict]:
    """Return one or more parsed parts for an ingredient line."""
    raw = line.strip().lstrip("-").strip()
    if not raw:
        return []
    low = raw.lower()

    # "Dough: 3 cups bread flour, 1 tsp instant yeast, ..." -> several parts.
    sub = re.match(r"^(dough|crepe batter|filling):\s*(.*)$", low)
    if sub:
        parts = []
        for piece in sub.group(2).split(","):
            piece = re.sub(r"^about\s+", "", piece.strip())
            if piece and (re.search(r"\d", piece) or piece.startswith("pinch")):
                for p in parse_line(piece, table):
                    p["text"] = raw
                    parts.append(p)
        return parts

    for pattern, assumed in _COMPILED_ASSUMED:
        if pattern.search(low):
            return [
                {"text": raw, "ingredient_id": ing, "grams": float(g),
                 "assumed": ing not in ("salt", "water", "banana_leaf")}
                for ing, g in assumed
            ]

    head = low.split(",")[0]
    m = QTY_RE.match(head)
    if not m:
        if head.startswith("pinch of"):
            ing = match_ingredient(head)
            return [{"text": raw, "ingredient_id": ing or "salt", "grams": 0.3, "assumed": False}]
        return [{"text": raw, "ingredient_id": None, "grams": 0.0, "assumed": True}]

    qty = _num(m.group(1))
    if m.group(2):  # range such as "1/2-1 lime": use the midpoint
        qty = (qty + _num(m.group(2))) / 2
    rest = head[m.end():]
    rest = re.sub(r"^\s*\([^)]*\)", "", rest)  # "1 (2-inch) cinnamon stick"

    unit = None
    um = UNIT_RE.match(rest)
    if um:
        unit = um.group(1).rstrip("s") if um.group(1) not in ("tbsp", "tsp", "g", "l") else um.group(1)
        unit = {"litre": "l", "litres": "l"}.get(unit, unit)
        rest = rest[um.end():]
    size = None
    sm = SIZE_RE.match(rest)
    if sm:
        size = sm.group(1)
        rest = rest[sm.end():]

    name_text = _strip_alternatives(rest)
    # For "cloves garlic" the unit word is also needed to pick garlic.
    ing_id = match_ingredient(name_text) or match_ingredient(rest) or match_ingredient(head)
    if ing_id is None:
        return [{"text": raw, "ingredient_id": None, "grams": 0.0, "assumed": True}]
    ing = table[ing_id]

    if unit == "g":
        grams = qty
    elif unit == "kg":
        grams = qty * 1000
    elif unit in ML_PER_UNIT:
        if ing.density is None:
            return [{"text": f"{raw} [no density for {ing_id}]", "ingredient_id": None, "grams": 0.0, "assumed": True}]
        grams = qty * ML_PER_UNIT[unit] * ing.density
    else:
        weight = UNIT_WEIGHT_OVERRIDES.get((ing_id, unit), ing.unit_weight)
        if weight is None:
            return [{"text": f"{raw} [no unit weight for {ing_id}]", "ingredient_id": None, "grams": 0.0, "assumed": True}]
        grams = qty * weight * SIZE_FACTOR.get(size or "medium", 1.0)

    return [{"text": raw, "ingredient_id": ing_id, "grams": round(grams, 1), "assumed": False}]


DISH_FAMILY = {
    "Curry": "curry", "White Curry (Kiri Hodi)": "curry",
    "Black Curry (Kalu Pol)": "curry", "Ambul Thiyal": "curry", "Roast": "curry",
    "Mallung": "mallung", "Tempered (Thel Dala)": "tempered",
    "Devilled": "devilled", "Fried": "devilled",
    "Sambol": "sambol", "Moju": "sambol", "Achcharu (Pickle)": "sambol",
    "Short Eats": "short_eat", "Roll": "short_eat", "Cutlet": "short_eat", "Wade": "short_eat",
    "Kottu": "kottu", "Rice & Grain": "rice", "Fried Rice": "rice", "Biryani": "rice",
    "Bread & Hoppers": "bread_hopper", "Breakfast": "porridge", "Soup (Kool)": "soup",
    "Dessert": "dessert", "Beverage": "beverage",
}


def suitability(kcal: float) -> str:
    if kcal < 250:
        return "Low-Cal"
    if kcal <= 450:
        return "Moderate"
    return "High-Cal"


def build() -> dict:
    table = load_nutrients()
    sheet = pd.read_excel(XLSX, sheet_name="Recipes")
    old = {r["Recipe_ID"]: r for r in json.loads(LEGACY_JSON.read_text())}
    reviews = load_reviews()

    recipes, changes = [], []
    unmatched: list[str] = []
    assumed_counter: Counter = Counter()
    diet_fixes = []
    lines_total = 0

    for _, row in sheet.iterrows():
        rid = row["Recipe_ID"]
        review = reviews.get(rid)
        servings = int(row["Servings"])
        if review and review.get("corrected_servings"):
            servings = int(review["corrected_servings"])
        parts = []
        for line in str(row["Ingredients_Full"]).split("\n"):
            if line.strip():
                lines_total += 1
                parsed = parse_line(line, table)
                for p in parsed:
                    if p["ingredient_id"] is None:
                        unmatched.append(f"{rid}: {p['text']}")
                    elif p["assumed"]:
                        assumed_counter[p["text"]] += 1
                parts.extend(parsed)

        totals = dict.fromkeys(NUTRIENTS, 0.0)
        assumed_kcal = 0.0
        total_g = 0.0
        allergens, classes = set(), set()
        for p in parts:
            if p["ingredient_id"] is None:
                continue
            ing = table[p["ingredient_id"]]
            for k in NUTRIENTS:
                totals[k] += ing.per100[k] * p["grams"] / 100
            if p["assumed"]:
                assumed_kcal += ing.per100["kcal"] * p["grams"] / 100
            total_g += p["grams"]
            if p["grams"] > 0 or ing.id not in ("salt", "water"):
                allergens.update(ing.allergens)
                classes.add(ing.diet_class)

        per = {k: v / servings for k, v in totals.items()}
        derived_diet = max((DIET_OF_CLASS[c] for c in classes), key=DIET_ORDER.index, default="Vegan")
        curated_diet = row["Dietary_Tag"]
        diet = curated_diet
        if DIET_ORDER.index(derived_diet) > DIET_ORDER.index(curated_diet):
            diet = derived_diet  # never let a label be more permissive than the ingredients
            diet_fixes.append({"recipe_id": rid, "name": row["Recipe_Name"],
                               "curated": curated_diet, "derived": derived_diet})

        share_assumed = assumed_kcal / totals["kcal"] if totals["kcal"] else 0.0
        confidence = "high" if share_assumed < 0.10 else "medium" if share_assumed < 0.30 else "low"
        serving_g = total_g / servings
        legacy = old.get(rid, {})

        recipe = {
            "Recipe_ID": rid,
            "Recipe_Name": row["Recipe_Name"],
            "Category": row["Category"],
            "Dish_Family": DISH_FAMILY.get(row["Category"], "other"),
            "Food_Group": row["Food_Group"],
            "Main_Ingredient": row["Main_Ingredient"],
            "Dietary_Tag": diet,
            "Meal_Type": row["Meal_Type"],
            "Spice_Level": row["Spice_Level"],
            "Calories_kcal": int(round(per["kcal"])),
            "Protein_g": round(per["protein_g"], 1),
            "Carbs_g": round(per["carbs_g"], 1),
            "Fat_g": round(per["fat_g"], 1),
            "Fiber_g": round(per["fibre_g"], 1),
            "Serving_g": int(round(serving_g)),
            "Energy_Density_kcal_per_g": round(per["kcal"] / serving_g, 2) if serving_g else 0.0,
            "Weight_Loss_Suitability": suitability(per["kcal"]),
            "Prep_Time_Min": int(row["Prep_Time_Min"]),
            "Cook_Time_Min": int(row["Cook_Time_Min"]),
            "Servings": servings,
            "Key_Ingredients": row["Key_Ingredients"],
            "Short_Description": row["Short_Description"],
            "Ingredients_Full": row["Ingredients_Full"],
            "Cooking_Steps": row["Cooking_Steps"],
            "Image_Url": legacy.get("Image_Url", ""),
            "Allergens": sorted(allergens, key=ALLERGENS.index),
            "Ingredients": [
                {"text": p["text"], "ingredient_id": p["ingredient_id"],
                 "grams": p["grams"], "assumed": p["assumed"]}
                for p in parts
            ],
            "Nutrition_Source": "computed_from_ingredients",
            "Nutrition_Confidence": confidence,
            "Nutrition_Verified": all(
                table[p["ingredient_id"]].verified for p in parts if p["ingredient_id"]
            ),
            "Origin": "curated",
            # Flags for the nutritionist's review sheet, never shown as approval.
            "Data_Flags": (["servings_check"] if per["kcal"] > 800 else [])
            + (["diet_label_corrected"] if diet != curated_diet else [])
            + (["assumed_quantities"] if confidence != "high" else []),
            "Review": {
                "status": review["status"] if review else "pending",
                "reviewer": review["reviewer"] if review else None,
                "reviewed_at": review["reviewed_at"] if review else None,
                "notes": review.get("notes") if review else None,
            },
        }
        recipes.append(recipe)
        changes.append({
            "recipe_id": rid, "name": row["Recipe_Name"], "servings": servings,
            "old_kcal": legacy.get("Calories_kcal"), "new_kcal": recipe["Calories_kcal"],
            "old_protein_g": legacy.get("Protein_g"), "new_protein_g": recipe["Protein_g"],
            "serving_g": recipe["Serving_g"], "confidence": confidence,
            "assumed_energy_share": round(share_assumed, 3),
        })

    if unmatched:
        print("Unmatched ingredient lines:", *unmatched, sep="\n  ", file=sys.stderr)
        raise SystemExit(1)

    RECIPES_JSON.write_text(json.dumps(recipes, indent=2, ensure_ascii=False))
    if MOBILE_ASSET.parent.exists():
        shutil.copyfile(RECIPES_JSON, MOBILE_ASSET)

    OUT.mkdir(exist_ok=True)
    pd.DataFrame(changes).to_csv(OUT / "recipe_nutrition_changes.csv", index=False)
    kcal = pd.Series([r["Calories_kcal"] for r in recipes])
    report = {
        "recipes": len(recipes),
        "ingredient_lines": lines_total,
        "unmatched_lines": len(unmatched),
        "assumed_lines": sum(assumed_counter.values()),
        "assumed_line_texts": dict(assumed_counter.most_common()),
        "nutrient_rows": len(table),
        "nutrient_rows_verified": sum(i.verified for i in table.values()),
        "nutrient_rows_with_fcdb_code": sum(bool(i.fcdb_code) for i in table.values()),
        "confidence_counts": Counter(r["Nutrition_Confidence"] for r in recipes),
        "allergen_counts": Counter(a for r in recipes for a in r["Allergens"]),
        "diet_label_corrections": diet_fixes,
        "kcal_per_serving": {"min": int(kcal.min()), "median": float(kcal.median()),
                             "max": int(kcal.max())},
        "review_status_counts": Counter(r["Review"]["status"] for r in recipes),
    }
    (OUT / "dataset_build_report.json").write_text(json.dumps(report, indent=2, default=dict))
    return report


if __name__ == "__main__":
    rep = build()
    summary = {k: v for k, v in rep.items() if k not in ("assumed_line_texts",)}
    print(json.dumps(summary, indent=2, default=dict))
