"""
security.py

Access tokens and request guards for the per-user endpoints.

Tokens are compact HMAC-SHA256 signed strings (same idea as an HS256 JWT,
without the dependency):  base64url(payload) "." base64url(signature)
where payload = {"sub": user_id, "iat": issued, "exp": expiry}.

  * The signing key comes from LOSEIT_TOKEN_SECRET, or else is generated
    once and kept in backend/data/.token_secret (git-ignored, mode 600).
  * Tokens expire after TOKEN_TTL_SECONDS (7 days).
  * require_owner() rejects a request unless its bearer token is valid AND
    names the same user as the {user_id} in the URL, so one user can never
    read or change another user's data by guessing an ID.
  * LoginThrottle locks an email for 15 minutes after 5 failed attempts.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets
import time
from collections import defaultdict, deque
from pathlib import Path
from typing import Optional

from fastapi import Header, HTTPException

TOKEN_TTL_SECONDS = 7 * 24 * 3600
SECRET_PATH = Path(__file__).resolve().parent / "data" / ".token_secret"


def _load_secret() -> bytes:
    env = os.environ.get("LOSEIT_TOKEN_SECRET")
    if env:
        return env.encode()
    if SECRET_PATH.exists():
        return SECRET_PATH.read_bytes().strip()
    SECRET_PATH.parent.mkdir(parents=True, exist_ok=True)
    key = secrets.token_hex(32).encode()
    SECRET_PATH.write_bytes(key)
    os.chmod(SECRET_PATH, 0o600)
    return key


_SECRET = _load_secret()


def _b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _unb64(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def issue_token(user_id: str, now: float | None = None, ttl: int = TOKEN_TTL_SECONDS) -> str:
    now = time.time() if now is None else now
    payload = _b64(json.dumps({"sub": user_id, "iat": int(now), "exp": int(now + ttl)},
                              separators=(",", ":")).encode())
    sig = _b64(hmac.new(_SECRET, payload.encode(), hashlib.sha256).digest())
    return f"{payload}.{sig}"


def verify_token(token: str, now: float | None = None) -> str:
    """Return the user_id in a valid token, else raise HTTPException(401)."""
    try:
        payload, sig = token.split(".")
        expected = _b64(hmac.new(_SECRET, payload.encode(), hashlib.sha256).digest())
        if not hmac.compare_digest(sig, expected):
            raise ValueError("bad signature")
        claims = json.loads(_unb64(payload))
    except Exception:
        raise HTTPException(status_code=401, detail="Invalid access token.")
    if claims.get("exp", 0) < (time.time() if now is None else now):
        raise HTTPException(status_code=401, detail="Access token expired. Please log in again.")
    return str(claims["sub"])


def _bearer(authorization: str | None) -> str:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=401, detail="Missing access token.",
                            headers={"WWW-Authenticate": "Bearer"})
    return authorization.split(" ", 1)[1].strip()


def require_owner(user_id: str, authorization: Optional[str] = Header(None)) -> str:
    """FastAPI dependency for /users/{user_id}/... routes."""
    sub = verify_token(_bearer(authorization))
    if not hmac.compare_digest(sub, user_id):
        raise HTTPException(status_code=403, detail="You can only access your own data.")
    return sub


def current_user(authorization: Optional[str] = Header(None)) -> str:
    """FastAPI dependency for routes that need a signed-in user but no path id."""
    return verify_token(_bearer(authorization))


def optional_user(authorization: Optional[str] = Header(None)) -> Optional[str]:
    """Signed-in user id if a valid token was sent, otherwise None (guests)."""
    if not authorization:
        return None
    try:
        return verify_token(_bearer(authorization))
    except HTTPException:
        return None


class LoginThrottle:
    """At most MAX_FAILURES failed logins per email in WINDOW seconds."""

    MAX_FAILURES = 5
    WINDOW = 15 * 60

    def __init__(self) -> None:
        self._failures: dict[str, deque] = defaultdict(deque)

    def _prune(self, key: str, now: float) -> deque:
        q = self._failures[key]
        while q and now - q[0] > self.WINDOW:
            q.popleft()
        return q

    def check(self, email: str, now: float | None = None) -> None:
        now = time.time() if now is None else now
        q = self._prune(email, now)
        if len(q) >= self.MAX_FAILURES:
            wait = int(self.WINDOW - (now - q[0])) // 60 + 1
            raise HTTPException(status_code=429,
                                detail=f"Too many failed attempts. Try again in about {wait} minutes.")

    def failed(self, email: str, now: float | None = None) -> None:
        self._failures[email].append(time.time() if now is None else now)

    def succeeded(self, email: str) -> None:
        self._failures.pop(email, None)
