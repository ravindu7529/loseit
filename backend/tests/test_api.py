"""End-to-end API tests: planner-driven recommendations, the safety layer,
and the access-control rules. MongoDB is switched off and the local
fallback database points at a temporary file, so no real data is touched."""

import pytest
from fastapi.testclient import TestClient

import db
import security


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setattr(db, "LOCAL_DB_PATH", tmp_path / "local_db.json")
    monkeypatch.setattr(db, "check_db_connection", lambda force_check=False: False)
    import serve
    monkeypatch.setattr(serve, "check_db_connection", lambda force_check=False: False)
    monkeypatch.setattr(serve, "LOGIN_THROTTLE", security.LoginThrottle())
    return TestClient(serve.app)


PROFILE = {
    "age": 30, "gender": "Female", "height_cm": 160, "weight_kg": 60,
    "target_weight_kg": 55, "activity_level": "Light", "dietary_pref": "Non-Vegetarian",
    "spice_pref": "Medium", "goal_date": "2027-04-05", "today": "2027-01-04",
}


def test_recommend_uses_the_plan_and_slot_budget(client):
    r = client.post("/recommend", json={**PROFILE, "meal_type": "Lunch", "top_n": 10})
    assert r.status_code == 200
    body = r.json()
    assert body["plan"]["status"] == "ok"
    budget = body["plan"]["meal_targets_kcal"]["Lunch"]
    assert body["recommendations"], body
    for rec in body["recommendations"]:
        assert rec["meal_type"] == "Lunch"
        assert rec["portion_kcal"] <= budget * 1.15 + 1
        assert 1 <= len(rec["reasons"]) <= 3
        assert rec["review_status"] in ("pending", "approved", "needs_revision")


@pytest.mark.parametrize("said, tag", [("dairy", "dairy"), ("prawns", "shellfish"),
                                       ("wheat", "gluten"), ("nuts", "tree_nut")])
def test_allergens_are_zero_tolerance(client, said, tag):
    r = client.post("/recommend", json={**PROFILE, "allergies": said, "top_n": 300,
                                        "goal_date": "2028-01-04"})
    recs = r.json()["recommendations"]
    assert recs
    assert all(tag not in rec["allergens"] for rec in recs)
    assert r.json()["excluded"]["allergen"] > 0


def test_unsafe_goal_date_is_never_used(client):
    r = client.post("/recommend", json={**PROFILE, "goal_date": "2027-01-11"})
    plan = r.json()["plan"]
    assert plan["status"] == "adjusted"
    assert plan["daily_target_kcal"] >= 1200
    assert plan["effective_goal_date"] > "2027-01-11"


def test_minors_are_rejected(client):
    assert client.post("/recommend", json={**PROFILE, "age": 16}).status_code == 422


def _register(client, email="a@example.com"):
    r = client.post("/auth/register", json={"name": "A", "email": email, "password": "correct-horse"})
    assert r.status_code == 200
    return r.json()["user_id"], r.json()["access_token"]


def test_per_user_routes_need_the_owners_token(client):
    uid, token = _register(client)
    other_uid, other_token = _register(client, "b@example.com")
    assert client.get(f"/users/{uid}/logs").status_code == 401
    assert client.get(f"/users/{uid}/logs", headers={"Authorization": "Bearer junk"}).status_code == 401
    assert client.get(f"/users/{uid}/logs",
                      headers={"Authorization": f"Bearer {other_token}"}).status_code == 403
    assert client.get(f"/users/{uid}/logs",
                      headers={"Authorization": f"Bearer {token}"}).status_code == 200


def test_tampered_and_expired_tokens_fail():
    good = security.issue_token("user_1")
    payload, sig = good.split(".")
    forged = security.issue_token("user_2").split(".")[0] + "." + sig
    with pytest.raises(Exception):
        security.verify_token(forged)
    old = security.issue_token("user_1", now=0, ttl=10)
    with pytest.raises(Exception):
        security.verify_token(old)
    assert security.verify_token(good) == "user_1"


def test_export_and_delete_account(client):
    uid, token = _register(client)
    auth = {"Authorization": f"Bearer {token}"}
    client.post(f"/users/{uid}/weights", json={"weight_kg": 70.5}, headers=auth)
    export = client.get(f"/users/{uid}/export", headers=auth).json()
    assert export["account"]["user_id"] == uid
    assert len(export["weight_logs"]) == 1
    assert "password_hash" not in str(export) and "salt" not in export["account"]

    assert client.delete(f"/users/{uid}", headers=auth).json()["status"] == "deleted"
    assert db.find_user_by_id(uid) is None
    assert db.get_user_weight_logs(uid) == []
    login = client.post("/auth/login", json={"email": "a@example.com", "password": "correct-horse"})
    assert login.status_code == 401


def test_login_is_throttled_after_repeated_failures(client):
    _register(client)
    for _ in range(5):
        r = client.post("/auth/login", json={"email": "a@example.com", "password": "wrong"})
        assert r.status_code == 401
    r = client.post("/auth/login", json={"email": "a@example.com", "password": "correct-horse"})
    assert r.status_code == 429


def test_generate_recipe_is_constrained(client):
    r = client.post("/generate-recipe", json={
        "prompt": "chicken curry", "dietary_pref": "Vegan", "allergies": "coconut",
        "meal_type": "Lunch", "slot_budget_kcal": 450})
    assert r.status_code == 200
    rec = r.json()["recipe"]
    assert rec["Dietary_Tag"] == "Vegan" and "coconut" not in rec["Allergens"]
    assert rec["Calories_kcal"] <= 450 * 1.15
    assert rec["Origin"] == "composed"


def test_generate_recipe_reports_impossible_requests(client):
    # Every template's base contains onion, so nothing can be composed.
    r = client.post("/generate-recipe", json={"prompt": "", "allergies": "onion"})
    assert r.status_code == 422
