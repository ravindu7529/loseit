# Legacy scripts (previous pipeline)

These files belong to the first version of the system. They are kept for the record but are not part of the current build, and most no longer run.

What replaced them:

| Legacy file | Why it was retired | Replacement |
|---|---|---|
| `generate_recipes.py` | Gave every recipe random nutrition values (`random.uniform`). | `tools/build_recipe_dataset.py` computes nutrition from ingredient grams. |
| `recipe_generator.py` | A prompt such as "chicken" could override a vegan diet. Its fallbacks ignored the avoid list. Its nutrition values were fixed constants. | `composer.py`, the constrained composer. |
| `tune.py`, `generate_evaluation_figures.py`, `compute_table_6_2.py`, `compute_table_6_3.py` | Built for the old 18-column feature set and the fixed 500 kcal deficit. | `train.py` (GroupKFold, NDCG@10, permutation importance) and `tools/evaluate_system.py`. |
| `compute_table_6_7.py` | **Do not cite.** All of its values are typed into the code. The two raters' individual scores are described in the code as an "example" chosen to produce the stated means, and the "model scores" do not come from the model. | `tools/expert_labels.py`. It exports a real rating sheet, imports completed sheets and computes ICC and Fleiss' kappa. |
| `benchmark_system_performance.py` | Imports helpers that `serve.py` no longer has. | `python tools/evaluate_system.py latency` |
| `test_auth.py`, `test_auth_logic.py`, `test_comprehensive_scenarios.py` | Written before token authentication existed. | `tests/` (run `pytest`). |
| `generate_ai_architecture_pdf.py` | Documents models that are no longer served. | n/a |

`outputs/` holds figures from the old model. They do not describe the current system.
