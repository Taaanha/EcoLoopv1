"""Persistence selection: Supabase is authoritative when configured; SQLite is demo-only."""
import json
import os
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from fastapi import HTTPException

SUPABASE_URL = os.getenv("SUPABASE_URL", "").rstrip("/")
SUPABASE_KEY = os.getenv("SUPABASE_PUBLISHABLE_KEY", os.getenv("SUPABASE_ANON_KEY", ""))
SUPABASE_ENABLED = bool(SUPABASE_URL and SUPABASE_KEY)

def _request(path: str, *, method="GET", token=None, payload=None, prefer=None):
    headers = {"apikey": SUPABASE_KEY, "Authorization": f"Bearer {token or SUPABASE_KEY}"}
    if payload is not None: headers["Content-Type"] = "application/json"
    if prefer: headers["Prefer"] = prefer
    data = json.dumps(payload).encode() if payload is not None else None
    req = Request(f"{SUPABASE_URL}{path}", data=data, headers=headers, method=method)
    try:
        with urlopen(req, timeout=12) as resp:
            body = resp.read()
            return json.loads(body) if body else None
    except HTTPError as e:
        if e.code in (401, 403): raise HTTPException(401, "Sign in again to access your records")
        raise HTTPException(502, f"Supabase request failed ({e.code})")
    except (URLError, TimeoutError) as e:
        raise HTTPException(503, f"Supabase is unavailable: {e.reason if isinstance(e, URLError) else 'request timed out'}")

def token_from_header(authorization: str | None) -> str | None:
    if not SUPABASE_ENABLED: return None
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(401, "Sign in to access private records")
    token = authorization[7:].strip()
    user = _request("/auth/v1/user", token=token)
    if not isinstance(user, dict) or not user.get("id"):
        raise HTTPException(401, "Session is invalid; sign in again")
    return token

def user_id(token: str) -> str:
    user = _request("/auth/v1/user", token=token)
    if not isinstance(user, dict) or not user.get("id"):
        raise HTTPException(401, "Session is invalid; sign in again")
    return str(user["id"])

def select(table: str, token: str, query: str):
    return _request(f"/rest/v1/{table}?{query}", token=token) or []

def insert(table: str, token: str, payload: dict):
    result = _request(f"/rest/v1/{table}", method="POST", token=token, payload=payload, prefer="return=representation")
    return result[0] if isinstance(result, list) and result else result

def update_profile(token: str, payload: dict):
    uid = user_id(token)
    return _request(f"/rest/v1/profiles?id=eq.{uid}", method="PATCH", token=token, payload=payload, prefer="return=representation")

def community_months():
    return _request("/rest/v1/community_monthly_aggregates?select=*&order=month.desc") or []

def community_hotspots():
    return _request("/rest/v1/community_hotspot_summary?select=*&order=contributions.desc") or []
