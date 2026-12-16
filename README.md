# Spice & Scale (LoseIt)

A timeline-aware Sri Lankan recipe recommender and composer for adults who want to lose weight.

The user sets a goal weight and a goal date. The **timeline planner** turns those into a safe daily calorie target and per-meal budgets, and re-plans every week from the user's real weight trend. The **hybrid recommender** applies hard safety rules, then ranks with a learned model and explains each pick. The **constrained composer** creates new recipes that are safe by construction.

```
 Flutter app (Android / web)                      FastAPI backend
 ───────────────────────────                      ───────────────
 setup: safety screening, goal + date  ──/plan──▶ planner.py       (timeline, tiers, floors, re-planning)
 dashboard: timeline, meal budgets     ──/recommend▶ recommender.py (constraints → model → reasons)
 recipes: reasons, portions, badges    ──/generate-recipe▶ composer.py (templates, pools, checks)
 offline: same planner + rules in Dart  ◀─ token ─ security.py      (signed tokens, export, delete)
                                                   data/recipes.json (nutrition from ingredient grams)
```

## Quick start

```bash
cd backend
python3 -m venv .venv && .venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m uvicorn serve:app --port 8000 --host 0.0.0.0

cd ../mobile && flutter pub get && flutter run -d chrome
```

The app also works with the backend stopped. It runs the same planner and the same safety rules on the device and labels the results `OFFLINE`.

### Rebuilding everything from source

```bash
cd backend
.venv/bin/python tools/build_recipe_dataset.py      # xlsx -> grams -> nutrition, allergens, review status
.venv/bin/python generate_dataset.py                # synthetic (user, slot, recipe) labels
.venv/bin/python train.py                           # 5-fold by user; serves the best NDCG@10 model
.venv/bin/python tools/make_planner_reference_cases.py
.venv/bin/python tools/make_recommender_reference_cases.py
.venv/bin/python tools/evaluate_system.py all       # Chapter 6 numbers -> outputs/evaluation/
```

### Tests

```bash
cd backend && .venv/bin/python -m pytest     # 113 tests
cd mobile  && flutter analyze && flutter test  # 0 issues, 163 tests
```

Shared fixtures in `shared/` are replayed by both test suites, so the Python and Dart planners and recommender rules give identical results.

## Components

**Timeline planner** (`backend/planner.py`, `mobile/lib/services/energy_planner.dart`)
- Mifflin-St Jeor energy needs with five activity factors, and the 7,700 kcal/kg energy-balance rule.
- The daily target never goes below 1,200 kcal (women) or 1,500 kcal (men and other). Weight loss is capped at 1 kg a week. A goal weight below BMI 18.5 is refused.
- Paces are labelled gentle (≤0.25 kg/week), standard (≤0.75) or assertive (≤1.0). The assertive pace needs explicit acknowledgement.
- An unsafe goal date is never used. The plan switches to the earliest safe date and explains why.
- Weekly re-planning fits a 28-day weight trend. It needs at least 3 weigh-ins over at least 14 days. The correction is damped by 0.5, capped at ±300 kcal per step and ±600 kcal in total.
- The daily target is split into meal budgets: breakfast 25%, lunch 35%, dinner 30%, snack 10%.

**Recipe knowledge base** (`backend/tools/build_recipe_dataset.py`)
- All 3,420 ingredient lines of the 300 curated recipes are parsed into grams.
- Nutrition comes from `data/ingredient_nutrients.csv`, which holds approximate reference values marked unverified. Its `fcdb_code` column is left blank, to be filled from the Sri Lankan food composition database.
- Allergen tags and the strictest diet class are derived from the ingredients. Thirteen curated diet labels turned out to be too permissive and were corrected; for example, Pol Sambol contains Maldive fish.
- Every recipe starts with review status `pending`. Only `tools/nutritionist_review.py import` can set `approved`, and it requires a reviewer and a date.

**Hybrid recommender** (`backend/recommender.py`, `mobile/lib/services/recommender_rules.dart`)
1. Hard rules, never learned: diet, zero-tolerance allergen tags, avoided ingredients matched on the full ingredient text, rejected recipes, and the meal-slot budget. A recipe that fits only at ¾ or ½ portion is shown with that portion suggested.
2. Ranking: gradient-boosted trees, selected by cross-validation (see the results below). The rule-based baseline is used when no model is loaded.
3. Two or three plain-language reasons per recipe.

**Constrained composer** (`backend/composer.py`)
- Five dish-family templates, approved ingredient pools and a pairing matrix. The amount of the main ingredient is scaled to the meal budget.
- Each composed recipe must pass safety, energy, compatibility and novelty checks. The prompt cannot loosen the user's diet.
- Results are shown as "System-composed" and are never presented as nutritionist-approved.

**Security and privacy** (`backend/security.py`)
- HMAC-signed tokens that expire after 7 days. Every `/users/{id}` route checks that the token belongs to that user.
- Logins are throttled after 5 failures.
- `GET /users/{id}/export` and `DELETE /users/{id}`, with matching app actions under Profile → Your data.
- The recommendation log stores no personal fields.
- The optional external AI assistant receives only an age band, BMI category, plan, budgets and allergens: no name, email, exact weight or weight history.
- Setup screens out people under 18, pregnancy or breastfeeding, and eating disorders, and requires accepting the disclaimer.

## Results (`outputs/metrics.json`, `outputs/evaluation/`)

> **Label provenance.** The ranking labels are **synthetic** (programmed utility plus noise) until expert ratings are imported with `tools/expert_labels.py`. They test the pipeline. They are not evidence of real-world recommendation quality.

Five-fold cross-validation, split by user (274,565 rows, 1,993 users, 3,986 user-and-meal queries):

| Model | MAE | RMSE | R² | NDCG@10 |
|---|---|---|---|---|
| Rule-based baseline | 14.65 | 18.29 | −0.96 | 0.892 |
| Linear regression | 5.94 | 7.44 | 0.68 | 0.961 |
| **Gradient-boosted trees (served)** | **5.90** | **7.41** | **0.68** | **0.965** |
| Neural network (MLP) | 6.64 | 8.35 | 0.59 | 0.960 |

The MLP was the planned model, but it did not beat the tree model, even after a second configuration was tried. The served model is therefore chosen by NDCG@10. The R² ceiling is set by the noise built into the synthetic labels.

| Evaluation | Result |
|---|---|
| Planner safety, 20,000 random profiles | 0 floor violations, 0 rate-cap violations, 0 unsafe targets kept |
| Re-planning simulation, 269 people, true energy use ±8% of the formula | within 1 kg of target on the goal date: fixed plan 26%, weekly recalculation 70%, **re-planning 86%** |
| Recommender audit, 200 profiles × 4 meals | 0 allergen, 0 diet, 0 over-budget and 0 avoided-ingredient violations; 72% of the catalogue shown |
| Composer, 50 composed vs 50 random baseline | all checks passed: 100% vs 18% (blinded expert sheet in `outputs/evaluation/`) |
| Latency, in-process | `/recommend` median 77 ms (p95 188 ms); requirement is under 1 s |

## Still needed from people (not software)

- A nutritionist works through `outputs/nutritionist_review_sheet.csv`. That includes the 7 recipes flagged `servings_check`, such as Biryani at 1,323 kcal per serving.
- FCDB codes and verified values for `data/ingredient_nutrients.csv`.
- Expert ratings for `tools/expert_labels.py export`, followed by `LABEL_SOURCE=expert python train.py`.
- Blinded ratings for the composer sheet.

## Known limitations

- The access token is stored in SharedPreferences, not in platform secure storage.
- The external assistant key is set on the client. A production build would route that call through the backend.
- iOS is untested.
- `backend/legacy/` holds the retired first-version scripts; its README explains why each one was retired.
