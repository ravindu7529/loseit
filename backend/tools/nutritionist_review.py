"""
nutritionist_review.py

The validation loop between the recipe knowledge base and the consulting
nutritionist (proposal: "nutritionist-validated").

  export  Write outputs/nutritionist_review_sheet.csv: one row per recipe with
          the computed per-serving nutrition, allergens, data flags and the
          full ingredient list, plus empty columns for the reviewer.
  import  Read a completed sheet, validate every decision and write
          data/recipe_reviews.json. tools/build_recipe_dataset.py merges that
          file into recipes.json, so the app only shows "Nutritionist-approved"
          for recipes a named reviewer actually approved on a stated date.

Reviewer columns:
  decision           approve | revise | reject   (blank = not reviewed yet)
  corrected_servings integer, optional (fixes "servings_check" flags)
  reviewer           reviewer's name or initials (required with a decision)
  reviewed_on        YYYY-MM-DD (required with a decision)
  notes              free text

Usage:
  python tools/nutritionist_review.py export
  python tools/nutritionist_review.py import path/to/completed_sheet.csv
"""

from __future__ import annotations

import argparse
import csv
import json
from datetime import date
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
RECIPES_JSON = BACKEND / "data" / "recipes.json"
REVIEWS_JSON = BACKEND / "data" / "recipe_reviews.json"
SHEET = BACKEND / "outputs" / "nutritionist_review_sheet.csv"

DECISIONS = {"approve": "approved", "revise": "needs_revision", "reject": "rejected"}
REVIEW_COLUMNS = ["decision", "corrected_servings", "reviewer", "reviewed_on", "notes"]


def export(path: Path = SHEET) -> Path:
    recipes = json.loads(RECIPES_JSON.read_text())
    path.parent.mkdir(exist_ok=True)
    with open(path, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow([
            "recipe_id", "name", "meal_type", "dietary_tag", "servings", "serving_g",
            "kcal", "protein_g", "carbs_g", "fat_g", "fibre_g", "allergens",
            "data_flags", "nutrition_confidence", "ingredients", *REVIEW_COLUMNS,
        ])
        for r in recipes:
            w.writerow([
                r["Recipe_ID"], r["Recipe_Name"], r["Meal_Type"], r["Dietary_Tag"],
                r["Servings"], r["Serving_g"], r["Calories_kcal"], r["Protein_g"],
                r["Carbs_g"], r["Fat_g"], r["Fiber_g"], "; ".join(r["Allergens"]),
                "; ".join(r.get("Data_Flags", [])), r["Nutrition_Confidence"],
                r["Ingredients_Full"], "", "", "", "", "",
            ])
    return path


def parse_sheet(path: Path) -> dict[str, dict]:
    known = {r["Recipe_ID"] for r in json.loads(RECIPES_JSON.read_text())}
    reviews, errors = {}, []
    with open(path, newline="") as f:
        for n, row in enumerate(csv.DictReader(f), start=2):
            decision = (row.get("decision") or "").strip().lower()
            if not decision:
                continue
            rid = row["recipe_id"].strip()
            where = f"row {n} ({rid})"
            if rid not in known:
                errors.append(f"{where}: unknown recipe_id")
                continue
            if decision not in DECISIONS:
                errors.append(f"{where}: decision must be approve, revise or reject")
                continue
            reviewer = (row.get("reviewer") or "").strip()
            if not reviewer:
                errors.append(f"{where}: reviewer is required")
                continue
            try:
                reviewed_on = date.fromisoformat((row.get("reviewed_on") or "").strip())
            except ValueError:
                errors.append(f"{where}: reviewed_on must be YYYY-MM-DD")
                continue
            servings = (row.get("corrected_servings") or "").strip()
            if servings and (not servings.isdigit() or int(servings) < 1):
                errors.append(f"{where}: corrected_servings must be a positive integer")
                continue
            reviews[rid] = {
                "status": DECISIONS[decision],
                "reviewer": reviewer,
                "reviewed_at": reviewed_on.isoformat(),
                "notes": (row.get("notes") or "").strip() or None,
                "corrected_servings": int(servings) if servings else None,
            }
    if errors:
        raise ValueError("Review sheet has errors:\n  " + "\n  ".join(errors))
    return reviews


def import_sheet(path: Path) -> dict[str, dict]:
    reviews = parse_sheet(path)
    existing = json.loads(REVIEWS_JSON.read_text()) if REVIEWS_JSON.exists() else {}
    existing.update(reviews)
    REVIEWS_JSON.write_text(json.dumps(existing, indent=2, sort_keys=True))
    return reviews


def load_reviews() -> dict[str, dict]:
    return json.loads(REVIEWS_JSON.read_text()) if REVIEWS_JSON.exists() else {}


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("export")
    imp = sub.add_parser("import")
    imp.add_argument("sheet", type=Path)
    args = ap.parse_args()
    if args.cmd == "export":
        print(f"Wrote {export()}")
    else:
        got = import_sheet(args.sheet)
        print(f"Imported {len(got)} decisions into {REVIEWS_JSON}. "
              "Re-run tools/build_recipe_dataset.py to apply them.")
