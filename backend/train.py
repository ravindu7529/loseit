"""
train.py

Trains and compares the ranking models of the hybrid recommender.

Design (Chapter 5):
  * Features come from recommender.build_features, the same function used
    at serving time, so there is no train/serve skew.
  * Splits are by USER (GroupKFold, 5 folds). A user's rows never appear in
    both training and test data, so results measure generalisation to new
    people, not memorisation of known ones.
  * Models: rule-based baseline (no training), linear regression,
    gradient-boosted trees (HistGradientBoostingRegressor) and the proposed
    MLP. Each is scored per fold on MAE, RMSE, R^2 and NDCG@10, where
    NDCG@10 is computed per (user, meal slot) query, i.e. on the ranked list
    the user would actually see, and averaged.
  * The served model is the one with the best mean NDCG@10 across folds
    (ranking quality is what users experience); ties are not broken in
    favour of the MLP. Permutation importance (on held-out users)
    explains what the served model uses.
  * outputs/model_card.json records the label source. With synthetic labels
    every number describes the pipeline, not real-world quality.

Env vars:
  LABEL_SOURCE=synthetic|expert   (default synthetic)
  MAX_TRAIN_ROWS=120000           (cap per fold, 0 = no cap)
"""

from __future__ import annotations

import json
import os
import time
from pathlib import Path

import joblib
import matplotlib
import numpy as np
import pandas as pd

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from sklearn.compose import ColumnTransformer  # noqa: E402
from sklearn.ensemble import HistGradientBoostingRegressor  # noqa: E402
from sklearn.inspection import permutation_importance  # noqa: E402
from sklearn.linear_model import LinearRegression  # noqa: E402
from sklearn.metrics import mean_absolute_error, mean_squared_error, ndcg_score, r2_score  # noqa: E402
from sklearn.model_selection import GroupKFold  # noqa: E402
from sklearn.neural_network import MLPRegressor  # noqa: E402
from sklearn.pipeline import Pipeline  # noqa: E402
from sklearn.preprocessing import OneHotEncoder, StandardScaler  # noqa: E402

from recommender import CATEGORICAL_FEATURES, FEATURES, NUMERIC_FEATURES

BASE = Path(__file__).resolve().parent
OUT = BASE / "outputs"
SEED = 42
LABEL_SOURCE = os.environ.get("LABEL_SOURCE", "synthetic")
MAX_TRAIN_ROWS = int(os.environ.get("MAX_TRAIN_ROWS", 120_000))
N_FOLDS = int(os.environ.get("N_FOLDS", 5))

_t0 = time.time()


def tick(msg: str) -> None:
    print(f"[{time.time() - _t0:6.1f}s] {msg}", flush=True)


def load() -> pd.DataFrame:
    if LABEL_SOURCE == "expert":
        path = OUT / "expert_labels.csv"
        if not path.exists():
            raise SystemExit("No expert labels yet: run tools/expert_labels.py import first.")
    else:
        path = OUT / "training_dataset.csv"
    df = pd.read_csv(path)
    tick(f"loaded {len(df):,} rows from {path.name} (label_source={LABEL_SOURCE})")
    return df


def preprocessor() -> ColumnTransformer:
    return ColumnTransformer([
        ("num", StandardScaler(), NUMERIC_FEATURES),
        ("cat", OneHotEncoder(handle_unknown="ignore"), CATEGORICAL_FEATURES),
    ])


def make_models() -> dict:
    return {
        "Linear Regression": Pipeline([("prep", preprocessor()), ("model", LinearRegression())]),
        "Gradient-Boosted Trees": Pipeline([("prep", preprocessor()), ("model", HistGradientBoostingRegressor(
            max_iter=300, learning_rate=0.08, max_leaf_nodes=31, random_state=SEED))]),
        "Neural Network (MLP)": Pipeline([("prep", preprocessor()), ("model", MLPRegressor(
            hidden_layer_sizes=(64, 32), activation="relu", solver="adam", alpha=1e-4,
            learning_rate_init=1e-3, max_iter=200, early_stopping=True,
            validation_fraction=0.1, n_iter_no_change=10, random_state=SEED))]),
    }


def mean_ndcg_at_10(query_ids: np.ndarray, y_true: np.ndarray, y_pred: np.ndarray) -> float:
    scores = []
    frame = pd.DataFrame({"q": query_ids, "t": y_true, "p": y_pred})
    for _, g in frame.groupby("q"):
        if len(g) < 2:
            continue
        scores.append(ndcg_score([g["t"].to_numpy()], [g["p"].to_numpy()], k=10))
    return float(np.mean(scores))


def metrics(test: pd.DataFrame, pred: np.ndarray) -> dict:
    y = test["label"].to_numpy()
    return {
        "MAE": mean_absolute_error(y, pred),
        "RMSE": float(np.sqrt(mean_squared_error(y, pred))),
        "R2": r2_score(y, pred),
        "NDCG@10": mean_ndcg_at_10(test["query_id"].to_numpy(), y, pred),
    }


def cross_validate(df: pd.DataFrame) -> tuple[dict, dict]:
    folds = GroupKFold(n_splits=N_FOLDS)
    per_fold: dict[str, list] = {}
    last = {}
    for k, (tr, te) in enumerate(folds.split(df, groups=df["user_id"])):
        train, test = df.iloc[tr], df.iloc[te]
        assert not set(train.user_id) & set(test.user_id)
        if MAX_TRAIN_ROWS and len(train) > MAX_TRAIN_ROWS:
            train = train.sample(MAX_TRAIN_ROWS, random_state=SEED + k)
        per_fold.setdefault("Rule-based baseline", []).append(metrics(test, test["baseline_score"].to_numpy()))
        for name, model in make_models().items():
            model.fit(train[FEATURES], train["label"])
            per_fold.setdefault(name, []).append(metrics(test, model.predict(test[FEATURES])))
            last[name] = (model, test)
        tick(f"fold {k + 1}/{N_FOLDS} done")
    summary = {
        name: {m: {"mean": float(np.mean([f[m] for f in fs])), "std": float(np.std([f[m] for f in fs]))}
               for m in fs[0]}
        for name, fs in per_fold.items()
    }
    return summary, last


def importance(model, test: pd.DataFrame) -> dict:
    sample = test.sample(min(8000, len(test)), random_state=SEED)
    r = permutation_importance(model, sample[FEATURES], sample["label"], n_repeats=5,
                               random_state=SEED, scoring="neg_mean_absolute_error")
    order = np.argsort(-r.importances_mean)
    return {FEATURES[i]: {"mae_increase": float(r.importances_mean[i]),
                          "std": float(r.importances_std[i])} for i in order}


def plots(summary: dict, imp: dict, served: str) -> None:
    names = list(summary)
    fig, axes = plt.subplots(1, 2, figsize=(11, 4.2))
    for ax, metric in zip(axes, ("MAE", "NDCG@10")):
        vals = [summary[n][metric]["mean"] for n in names]
        errs = [summary[n][metric]["std"] for n in names]
        ax.bar(names, vals, yerr=errs, color=["#9a9a9a", "#a9c9b8", "#5f9f7f", "#1b4d3e"], capsize=4)
        ax.set_title(f"{metric} ({N_FOLDS}-fold, split by user)")
        ax.tick_params(axis="x", rotation=20)
        for i, v in enumerate(vals):
            ax.text(i, v, f"{v:.3f}", ha="center", va="bottom", fontsize=8)
    fig.suptitle(f"Model comparison - label source: {LABEL_SOURCE}")
    fig.tight_layout()
    fig.savefig(OUT / "model_comparison.png", dpi=150)
    plt.close(fig)

    top = list(imp.items())[:12][::-1]
    fig, ax = plt.subplots(figsize=(7, 4.5))
    ax.barh([k for k, _ in top], [v["mae_increase"] for _, v in top],
            xerr=[v["std"] for _, v in top], color="#1b4d3e")
    ax.set_xlabel("Increase in MAE when the feature is shuffled")
    ax.set_title(f"{served}: permutation importance (held-out users)")
    fig.tight_layout()
    fig.savefig(OUT / "permutation_importance.png", dpi=150)
    plt.close(fig)


def main() -> None:
    df = load()
    summary, last = cross_validate(df)
    for name, s in summary.items():
        print(f"{name:24s} " + "  ".join(f"{m}={v['mean']:.3f}±{v['std']:.3f}" for m, v in s.items()))

    trained = [n for n in summary if n != "Rule-based baseline"]
    best = max(trained, key=lambda n: summary[n]["NDCG@10"]["mean"])
    print(f"Selected for serving (best mean NDCG@10): {best}")
    model, held_out = last[best]
    imp = importance(model, held_out)
    tick("permutation importance done")
    plots(summary, imp, best)

    final = make_models()[best]
    train = df.sample(MAX_TRAIN_ROWS, random_state=SEED) if MAX_TRAIN_ROWS and len(df) > MAX_TRAIN_ROWS else df
    final.fit(train[FEATURES], train["label"])
    joblib.dump(final, OUT / "loseit_recommender_model.joblib")
    tick(f"final {best} trained on all users and saved")

    (OUT / "metrics.json").write_text(json.dumps(summary, indent=2))
    (OUT / "permutation_importance.json").write_text(json.dumps(imp, indent=2))
    (OUT / "model_card.json").write_text(json.dumps({
        "model": best,
        "selection": "highest mean NDCG@10 over GroupKFold folds",
        "candidates": {n: round(summary[n]["NDCG@10"]["mean"], 4) for n in trained},
        "features": FEATURES,
        "label_source": LABEL_SOURCE,
        "label_note": ("Synthetic programmed labels for pipeline testing only; not evidence of "
                       "real-world recommendation quality.") if LABEL_SOURCE == "synthetic"
        else "Mean nutritionist rating, see outputs/expert_agreement.json",
        "rows": int(len(df)), "users": int(df.user_id.nunique()),
        "queries": int(df.query_id.nunique()), "cv": f"GroupKFold({N_FOLDS}) by user",
        "trained_at": time.strftime("%Y-%m-%d"),
    }, indent=2))
    print("Saved metrics.json, permutation_importance.json, model_card.json, plots and model.")


if __name__ == "__main__":
    main()
