"""
serve.py

FastAPI service that loads the trained MLP recommender and exposes it to
the Flutter app, integrated with a MongoDB database for recipes, user
profiles, recommendation logs, meal tracking, and favorites.

Run locally with:
    uvicorn serve:app --reload --port 8000 --host 0.0.0.0

Then test with:
    curl http://127.0.0.1:8000/health
    curl -X POST http://127.0.0.1:8000/recommend \
      -H "Content-Type: application/json" -d '{
        "age": 28, "gender": "Female", "height_cm": 162, "weight_kg": 78,
        "activity_level": "Light", "dietary_pref": "Vegetarian",
        "spice_pref": "Medium"
      }'
"""

from datetime import date, datetime, timedelta
import json
import logging
import os
from pathlib import Path
import re
from typing import Any, Dict, List, Literal, Optional

import joblib
import pandas as pd
from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from db import (
    check_db_connection,
    create_user,
    delete_meal_log,
    delete_user_data,
    fetch_all_recipes_from_db,
    find_user_by_email,
    find_user_by_id,
    get_db,
    get_user_favorites,
    get_user_meal_logs,
    get_user_sync_data,
    get_user_weight_logs,
    save_meal_log,
    save_weight_log,
    seed_recipes_if_empty,
    toggle_favorite,
    update_user_profile,
    verify_password,
)
import planner as energy_planner
import composer
import recommender
import security

LOGIN_THROTTLE = security.LoginThrottle()

logger = logging.getLogger("loseit_api")

BASE_DIR = Path(__file__).resolve().parent
MODEL_PATH = BASE_DIR / "outputs" / "loseit_recommender_model.joblib"
RECIPES_PATH = BASE_DIR / "data" / "recipes.json"
METRICS_PATH = BASE_DIR / "outputs" / "metrics.json"

app = FastAPI(
    title="Spice & Scale Recommendation API with MongoDB",
    version="1.1.0",
    description="Serves the trained neural-network recipe recommender backed by MongoDB database.",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

if not MODEL_PATH.exists():
    raise RuntimeError(
        f"Trained model not found at {MODEL_PATH}. "
        "Run: python3 generate_dataset.py && python3 train.py"
    )

MODEL = joblib.load(MODEL_PATH)
with open(RECIPES_PATH) as f:
    RECIPES = pd.DataFrame(json.load(f))
RECIPES_PREPARED = recommender.prepare_recipes(RECIPES)
MODEL_CARD_PATH = BASE_DIR / "outputs" / "model_card.json"
MODEL_CARD = json.loads(MODEL_CARD_PATH.read_text()) if MODEL_CARD_PATH.exists() else {}

METRICS = {}
if METRICS_PATH.exists():
    with open(METRICS_PATH) as f:
        METRICS = json.load(f)

class UserProfileRequest(BaseModel):
    user_id: Optional[str] = "default_user"
    name: Optional[str] = None
    email: Optional[str] = None
    age: int = Field(..., ge=18, le=100)
    gender: Literal["Male", "Female", "Other"]
    height_cm: float = Field(..., ge=100, le=250)
    weight_kg: float = Field(..., ge=25, le=300)
    target_weight_kg: Optional[float] = Field(None, ge=25, le=300)
    activity_level: Literal["Sedentary", "Light", "Moderate", "Active", "Very Active"]
    goal_date: Optional[date] = None
    today: Optional[date] = None
    acknowledged_assertive: Optional[bool] = False
    tdee_adjustment: Optional[float] = Field(0, ge=-600, le=600)
    allergens: Optional[List[str]] = None
    dietary_pref: Literal["Vegan", "Vegetarian", "Pescatarian", "Non-Vegetarian"]
    spice_pref: Literal["Mild", "Medium", "Hot"]
    top_n: Optional[int] = Field(20, ge=1, le=300)
    meal_type: Optional[Literal["Breakfast", "Lunch", "Dinner", "Snack"]] = None
    allergies: Optional[str] = ""
    avoid_ingredients: Optional[List[str]] = None


class MealLogModel(BaseModel):
    id: Optional[str] = None
    recipe_id: str
    recipe_name: str
    calories: int
    protein: Optional[float] = 0.0
    carbs: Optional[float] = 0.0
    fat: Optional[float] = 0.0
    meal_type: Optional[str] = "Lunch"
    logged_at: Optional[str] = None


class WeightLogModel(BaseModel):
    id: Optional[str] = None
    weight_kg: float
    recorded_at: Optional[str] = None


class RegisterRequest(BaseModel):
    name: str = Field(..., min_length=1, max_length=100)
    email: str = Field(..., min_length=3, max_length=150)
    password: str = Field(..., min_length=6, max_length=100)


class LoginRequest(BaseModel):
    email: str = Field(..., min_length=3, max_length=150)
    password: str = Field(..., min_length=1)


class GenerateRecipeRequest(BaseModel):
    prompt: str = Field(..., description="Craving or mood description, e.g. 'something sweet' or 'spicy kottu'")
    dietary_pref: Literal["Vegan", "Vegetarian", "Pescatarian", "Non-Vegetarian"] = "Vegetarian"
    spice_pref: Literal["Mild", "Medium", "Hot"] = "Medium"
    meal_type: Literal["Breakfast", "Lunch", "Dinner", "Snack"] = "Dinner"
    allergies: Optional[str] = ""
    avoid_ingredients: Optional[List[str]] = None
    allergens: Optional[List[str]] = None
    # The meal slot's calorie budget from the user's plan (the app sends it).
    slot_budget_kcal: float = Field(500, ge=80, le=1500)


class PlanRequest(BaseModel):
    gender: Literal["Male", "Female", "Other"]
    age: int = Field(..., ge=18, le=100)
    height_cm: float = Field(..., ge=120, le=230)
    weight_kg: float = Field(..., ge=30, le=300)
    target_weight_kg: float = Field(..., ge=30, le=300)
    activity_level: Literal["Sedentary", "Light", "Moderate", "Active", "Very Active"]
    goal_date: date
    today: Optional[date] = None
    acknowledged_assertive: bool = False
    tdee_adjustment: float = Field(0.0, ge=-600, le=600)


class WeighIn(BaseModel):
    date: date
    weight_kg: float = Field(..., ge=30, le=300)


class ReplanRequest(PlanRequest):
    weigh_ins: List[WeighIn] = Field(default_factory=list)
    daily_intake_kcal: Dict[date, float] = Field(default_factory=dict)


def _planner_profile(req: PlanRequest) -> energy_planner.PlannerProfile:
    return energy_planner.PlannerProfile(
        sex=req.gender, age=req.age, height_cm=req.height_cm, weight_kg=req.weight_kg,
        target_weight_kg=req.target_weight_kg, activity_level=req.activity_level,
    )


@app.post("/plan")
def plan_endpoint(req: PlanRequest):
    """Timeline-aware daily calorie target with safety tiers (RQ1)."""
    today = req.today or date.today()
    try:
        result = energy_planner.plan(
            _planner_profile(req), req.goal_date, today,
            tdee_adjustment=req.tdee_adjustment,
            acknowledged_assertive=req.acknowledged_assertive,
        )
    except ValueError as e:
        raise HTTPException(status_code=422, detail=str(e))
    return result.to_dict()


@app.post("/plan/replan")
def replan_endpoint(req: ReplanRequest):
    """Weekly re-plan from logged weights (and logged meals when available)."""
    today = req.today or date.today()
    try:
        result = energy_planner.replan(
            _planner_profile(req), req.goal_date, today,
            weigh_ins=[(w.date, w.weight_kg) for w in req.weigh_ins],
            daily_intake=req.daily_intake_kcal or None,
            previous_adjustment=req.tdee_adjustment,
            acknowledged_assertive=req.acknowledged_assertive,
        )
    except ValueError as e:
        raise HTTPException(status_code=422, detail=str(e))
    return result.to_dict()


@app.on_event("startup")
def startup_db_seed():
    """Attempt MongoDB connection & recipe seeding on backend startup."""
    if check_db_connection():
        seed_recipes_if_empty(RECIPES_PATH)


@app.get("/health")
def health():
    db_connected = check_db_connection()
    db_recipe_count = 0
    if db_connected:
        try:
            db_recipe_count = get_db()["recipes"].count_documents({})
        except Exception:
            pass

    return {
        "status": "ok",
        "model_loaded": MODEL is not None,
        "model": "Neural Network (MLP)",
        "recipes_loaded": int(len(RECIPES)),
        "mongodb_connected": db_connected,
        "mongodb_recipes_count": db_recipe_count,
        "metrics": METRICS.get("Neural Network (MLP)", {}),
    }


@app.get("/metrics")
def metrics():
    return METRICS


@app.get("/recipes")
def all_recipes():
    db_recipes = fetch_all_recipes_from_db()
    if db_recipes:
        return db_recipes
    return RECIPES.drop(columns=[c for c in RECIPES.columns if c.startswith("_")]).to_dict("records")


def _goal_date_or_default(req: "UserProfileRequest", today: date) -> date:
    """Mirror of UserProfile.goalDateOrDefault in the app: no date -> 0.5 kg/week."""
    if req.goal_date:
        return req.goal_date
    target = req.target_weight_kg if req.target_weight_kg is not None else req.weight_kg
    kg = max(req.weight_kg - target, 0)
    return today + timedelta(days=max(7, int(round(kg / 0.5 * 7))))


def _user_plan(req: "UserProfileRequest", today: date) -> dict:
    profile = energy_planner.PlannerProfile(
        sex=req.gender, age=req.age, height_cm=req.height_cm, weight_kg=req.weight_kg,
        target_weight_kg=req.target_weight_kg if req.target_weight_kg is not None else req.weight_kg,
        activity_level=req.activity_level,
    )
    return energy_planner.plan(
        profile, _goal_date_or_default(req, today), today,
        tdee_adjustment=req.tdee_adjustment or 0,
        acknowledged_assertive=bool(req.acknowledged_assertive),
    ).to_dict()


def _recipes_frame():
    db_recipes = fetch_all_recipes_from_db()
    if db_recipes:
        return recommender.prepare_recipes(db_recipes), True
    return RECIPES_PREPARED, False


@app.post("/recommend")
def recommend(req: UserProfileRequest, signed_in: Optional[str] = Depends(security.optional_user)):
    """Hybrid recommendation: plan -> hard constraints -> model ranking -> reasons."""
    today = req.today or date.today()
    plan = _user_plan(req, today)
    user = recommender.UserContext.from_plan(
        age=req.age, gender=req.gender, height_cm=req.height_cm, weight_kg=req.weight_kg,
        activity_level=req.activity_level, dietary_pref=req.dietary_pref,
        spice_pref=req.spice_pref, plan=plan, allergens=req.allergens,
        allergies_text=req.allergies, avoid_list=req.avoid_ingredients,
    )
    recipes, from_db = _recipes_frame()
    top, excluded, scorer = recommender.rank(recipes, user, req.meal_type, model=MODEL,
                                             top_n=req.top_n or 20)

    recommendations_list = []
    for _, row in top.iterrows():
        review = row.get("Review") if isinstance(row.get("Review"), dict) else {}
        recommendations_list.append({
            "recipe_id": str(row["Recipe_ID"]),
            "name": row["Recipe_Name"],
            "calories": int(row["Calories_kcal"]),
            "portion": float(row["portion"]),
            "portion_kcal": int(round(row["portion_kcal"])),
            "protein_g": float(row["Protein_g"]),
            "carbs_g": float(row["Carbs_g"]),
            "fat_g": float(row["Fat_g"]),
            "meal_type": row["Meal_Type"],
            "spice_level": row["Spice_Level"],
            "allergens": list(row["Allergens"]),
            "review_status": review.get("status", "pending"),
            "origin": row.get("Origin", "curated"),
            "slot_budget_kcal": int(round(row["slot_budget_kcal"])),
            "predicted_score": round(float(row["score"]), 1),
            "reasons": recommender.reasons(row, user),
        })

    response_payload = {
        "source": "mongodb-neural-network-api" if from_db else "trained-model-api",
        "model": MODEL_CARD.get("model", "Neural Network (MLP)") if scorer == "model" else "Rule-based baseline",
        "label_source": MODEL_CARD.get("label_source", "unknown"),
        "plan": {k: plan[k] for k in ("status", "tier", "daily_target_kcal", "weekly_rate_kg",
                                       "effective_goal_date", "meal_targets_kcal", "messages")},
        "bmr": plan["bmr"],
        "maintenance_calories": plan["maintenance_kcal"],
        "daily_calorie_target": plan["daily_target_kcal"],
        "per_meal_target": plan["meal_targets_kcal"][req.meal_type or "Dinner"],
        "bmi": round(user.bmi, 1),
        "excluded": excluded,
        "eligible_recipe_count": int(len(recipes)) - sum(excluded.values()),
        "recommendations": recommendations_list,
        "disclaimer": energy_planner.DISCLAIMER,
    }
    if not recommendations_list:
        response_payload["message"] = (
            "No recipe passes your safety filters for this meal. Allergen and diet "
            "filters are never relaxed; try another meal slot or review your avoid list."
        )

    if check_db_connection():
        try:
            get_db()["recommendations_log"].insert_one({
                # Only a verified account id is logged; guests stay anonymous.
                "user_id": signed_in or "anonymous",
                "timestamp": datetime.utcnow().isoformat(),
                # No name, email or free-text allergy notes in the log.
                "plan_tier": plan["tier"],
                "meal_type": req.meal_type,
                "excluded": excluded,
                "recommended_recipe_ids": [r["recipe_id"] for r in recommendations_list],
            })
        except Exception as e:
            logger.error(f"Failed to write recommendation log to MongoDB: {e}")

    return response_payload


@app.post("/generate-recipe")
def generate_recipe_endpoint(req: GenerateRecipeRequest):
    """
    Composes a NEW Sri Lankan recipe with the constrained composer
    (composer.py): dish-family template, approved ingredient pools,
    compatibility matrix, nutrition computed from grams, and safety, energy,
    compatibility and novelty checks. The prompt can choose the dish but can
    never loosen the user's diet or allergen settings.
    """
    tags, terms = recommender.parse_avoidances(req.allergens, req.allergies, req.avoid_ingredients)
    request = composer.Request(
        dietary_pref=req.dietary_pref, spice_pref=req.spice_pref, meal_type=req.meal_type,
        slot_budget_kcal=req.slot_budget_kcal, allergen_tags=tags, avoid_terms=terms,
        prompt=req.prompt[:200],
    )
    recipe = composer.compose(request)
    if recipe is None:
        raise HTTPException(
            status_code=422,
            detail="No recipe could be composed that meets your diet, allergen and calorie "
                   "limits for this meal. Try a larger meal slot or fewer exclusions.",
        )
    return {"status": "success", "model": "Constrained recipe composer", "recipe": recipe}


# ==============================================================================
# Authentication & MongoDB User Profile Management Endpoints
# ==============================================================================

@app.post("/auth/register")
def register_endpoint(req: RegisterRequest):
    """Registers a new user account with hashed credentials."""
    email_clean = req.email.strip().lower()
    if "@" not in email_clean or "." not in email_clean:
        raise HTTPException(status_code=400, detail="Please provide a valid email address.")

    existing = find_user_by_email(email_clean)
    if existing:
        raise HTTPException(status_code=400, detail="An account with this email address already exists.")

    try:
        user = create_user(name=req.name, email=email_clean, password=req.password)
        return {
            "status": "success",
            "message": "Account created successfully",
            "user_id": user["user_id"],
            "access_token": security.issue_token(user["user_id"]),
            "token_type": "bearer",
            "name": user["name"],
            "email": user["email"],
            "is_onboarded": user.get("is_onboarded", False),
            "profile": user.get("profile"),
        }
    except Exception as e:
        logger.error(f"Registration error: {e}")
        raise HTTPException(status_code=500, detail="Failed to register account.")


@app.post("/auth/login")
def login_endpoint(req: LoginRequest):
    """Logs in an existing user with email and password, returning their saved profile."""
    email_clean = req.email.strip().lower()
    LOGIN_THROTTLE.check(email_clean)
    user = find_user_by_email(email_clean)
    salt = user.get("salt") if user else None
    password_hash = user.get("password_hash") if user else None
    if not salt or not password_hash or not verify_password(req.password, salt, password_hash):
        LOGIN_THROTTLE.failed(email_clean)
        raise HTTPException(status_code=401, detail="Invalid email or password.")
    LOGIN_THROTTLE.succeeded(email_clean)

    user_name = user.get("name", "Friend")
    user_email = user.get("email", email_clean)
    raw_profile = user.get("profile")
    profile = None
    if raw_profile and isinstance(raw_profile, dict):
        profile = dict(raw_profile)
        if not profile.get("name") or profile.get("name") == "Guest":
            profile["name"] = user_name
        if not profile.get("email"):
            profile["email"] = user_email

    return {
        "status": "success",
        "message": "Logged in successfully",
        "user_id": user["user_id"],
        "access_token": security.issue_token(user["user_id"]),
        "token_type": "bearer",
        "name": user_name,
        "email": user_email,
        "is_onboarded": user.get("is_onboarded", False),
        "profile": profile,
    }


@app.get("/auth/me")
def current_user_endpoint(user_id: str = Depends(security.current_user)):
    """Fetches user details and onboarded status."""
    user = find_user_by_id(user_id)
    if not user:
        raise HTTPException(status_code=404, detail="User not found.")

    user_name = user.get("name", "Friend")
    user_email = user.get("email", "")
    raw_profile = user.get("profile")
    profile = None
    if raw_profile and isinstance(raw_profile, dict):
        profile = dict(raw_profile)
        if not profile.get("name") or profile.get("name") == "Guest":
            profile["name"] = user_name
        if not profile.get("email"):
            profile["email"] = user_email

    return {
        "status": "success",
        "user_id": user["user_id"],
        "name": user_name,
        "email": user_email,
        "is_onboarded": user.get("is_onboarded", False),
        "profile": profile,
    }


@app.get("/users/{user_id}")
def get_user_profile(user_id: str, _owner: str = Depends(security.require_owner)):
    user_doc = find_user_by_id(user_id)
    if not user_doc and check_db_connection():
        # Fallback to searching direct user_id key in mongo
        user_doc = get_db()["users"].find_one({"user_id": user_id})

    if not user_doc:
        raise HTTPException(status_code=404, detail=f"User '{user_id}' profile not found")

    safe_doc = dict(user_doc)
    safe_doc.pop("password_hash", None)
    safe_doc.pop("salt", None)
    safe_doc.pop("_id", None)
    return safe_doc


@app.post("/users/{user_id}")
def save_user_profile(user_id: str, profile: UserProfileRequest, _owner: str = Depends(security.require_owner)):
    profile_data = profile.model_dump() if hasattr(profile, "model_dump") else profile.dict()
    profile_data["user_id"] = user_id
    profile_data["updated_at"] = datetime.utcnow().isoformat()

    user_doc = find_user_by_id(user_id)
    if user_doc:
        if not profile_data.get("name") or profile_data.get("name") == "Guest":
            profile_data["name"] = user_doc.get("name", "Friend")
        if not profile_data.get("email"):
            profile_data["email"] = user_doc.get("email", "")

    success = update_user_profile(user_id, profile_data, is_onboarded=True)
    if not success and check_db_connection():
        try:
            get_db()["users"].update_one(
                {"user_id": user_id},
                {
                    "$set": {
                        "user_id": user_id,
                        "profile": profile_data,
                        "is_onboarded": True,
                        "updated_at": datetime.utcnow().isoformat(),
                    }
                },
                upsert=True,
            )
        except Exception as e:
            logger.error(f"Failed to upsert user profile in MongoDB: {e}")

    return {"status": "success", "message": f"Profile saved for user '{user_id}'", "profile": profile_data}


# ==============================================================================
# Multi-User Data Persistence Endpoints (MongoDB with Local Persistent Fallback)
# ==============================================================================

@app.post("/users/{user_id}/logs")
def log_meal(user_id: str, log: MealLogModel, _owner: str = Depends(security.require_owner)):
    """Saves a meal log for a specific user."""
    try:
        log_dict = log.model_dump() if hasattr(log, "model_dump") else log.dict()
        saved_entry = save_meal_log(user_id=user_id, log_data=log_dict)
        return {"status": "success", "message": "Meal logged successfully", "log": saved_entry}
    except Exception as e:
        logger.error(f"Failed to log meal for user {user_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to log meal.")


@app.get("/users/{user_id}/logs")
def get_user_meals(user_id: str, _owner: str = Depends(security.require_owner)):
    """Fetches all meal logs for a specific user."""
    try:
        logs = get_user_meal_logs(user_id=user_id)
        return {"user_id": user_id, "count": len(logs), "logs": logs}
    except Exception as e:
        logger.error(f"Failed to fetch meal logs for user {user_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch meal logs.")


@app.delete("/users/{user_id}/logs/{log_id}")
def delete_user_meal(user_id: str, log_id: str, _owner: str = Depends(security.require_owner)):
    """Deletes a specific meal log for a user."""
    try:
        deleted = delete_meal_log(user_id=user_id, log_id=log_id)
        return {"status": "success" if deleted else "not_found", "deleted": deleted}
    except Exception as e:
        logger.error(f"Failed to delete meal log {log_id} for user {user_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to delete meal log.")


@app.post("/users/{user_id}/weights")
def log_weight(user_id: str, weight: WeightLogModel, _owner: str = Depends(security.require_owner)):
    """Saves a weight entry for a specific user."""
    try:
        weight_dict = weight.model_dump() if hasattr(weight, "model_dump") else weight.dict()
        saved_entry = save_weight_log(user_id=user_id, weight_data=weight_dict)
        return {"status": "success", "message": "Weight recorded successfully", "weight": saved_entry}
    except Exception as e:
        logger.error(f"Failed to record weight for user {user_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to record weight.")


@app.get("/users/{user_id}/weights")
def get_user_weights(user_id: str, _owner: str = Depends(security.require_owner)):
    """Fetches all weight history for a specific user."""
    try:
        weights = get_user_weight_logs(user_id=user_id)
        return {"user_id": user_id, "count": len(weights), "weights": weights}
    except Exception as e:
        logger.error(f"Failed to fetch weight logs for user {user_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch weight logs.")


@app.post("/users/{user_id}/favorites/{recipe_id}")
def toggle_user_favorite(user_id: str, recipe_id: str, _owner: str = Depends(security.require_owner)):
    """Toggles favorite recipe for a specific user."""
    try:
        res = toggle_favorite(user_id=user_id, recipe_id=recipe_id)
        return res
    except Exception as e:
        logger.error(f"Failed to toggle favorite for user {user_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to toggle favorite.")


@app.get("/users/{user_id}/favorites")
def get_favorites(user_id: str, _owner: str = Depends(security.require_owner)):
    """Fetches all favorited recipe IDs for a specific user."""
    try:
        favs = get_user_favorites(user_id=user_id)
        return {"user_id": user_id, "count": len(favs), "favorites": favs}
    except Exception as e:
        logger.error(f"Failed to fetch favorites for user {user_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch favorites.")


@app.get("/users/{user_id}/sync")
def get_user_sync(user_id: str, _owner: str = Depends(security.require_owner)):
    """Fetches all assets for a user (profile, meals, weights, favorites) in one call."""
    try:
        data = get_user_sync_data(user_id=user_id)
        return {"status": "success", "data": data}
    except Exception as e:
        logger.error(f"Failed to fetch sync data for user {user_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch sync data.")


@app.get("/users/{user_id}/export")
def export_user_data(user_id: str, _owner: str = Depends(security.require_owner)):
    """Everything stored about the user, as one JSON document (data portability)."""
    data = get_user_sync_data(user_id=user_id)
    recs = []
    if check_db_connection():
        try:
            recs = list(get_db()["recommendations_log"].find({"user_id": user_id}, {"_id": 0}))
        except Exception as e:
            logger.error(f"Failed to read recommendation log for export: {e}")
    return {
        "exported_at": datetime.utcnow().isoformat(),
        "account": {k: data.get(k) for k in ("user_id", "name", "email", "is_onboarded")},
        "profile": data.get("profile"),
        "meal_logs": data.get("meal_logs", []),
        "weight_logs": data.get("weight_logs", []),
        "favorites": data.get("favorites", []),
        "recommendation_history": recs,
    }


@app.delete("/users/{user_id}")
def delete_account(user_id: str, _owner: str = Depends(security.require_owner)):
    """Permanently deletes the account and all data linked to it."""
    removed = delete_user_data(user_id)
    return {"status": "deleted", "user_id": user_id, "removed": removed}


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="0.0.0.0", port=int(os.environ.get("PORT", 8000)))
