"""Illustrative climate impact calculations; not measured emissions."""
from datetime import datetime
from pathlib import Path
import json

FACTORS_PATH = Path(__file__).parent / "factors.json"

def factors():
    return json.loads(FACTORS_PATH.read_text(encoding="utf-8"))

def estimate(weight_kg: float, category: str, rescued: bool = False) -> dict:
    cfg = factors()
    co2 = weight_kg * (cfg["food_rescue_kg_co2e_per_kg"] if rescued else cfg["co2e_avoided_kg_per_kg"].get(category, 0))
    return {"co2e_avoided_kg": round(co2, 2), "household_savings_estimate": round(weight_kg * cfg["household_savings_per_kg"], 2), "currency": cfg["currency"], "is_estimate": True, "assumption": cfg["assumption"]}

def monthly(rows):
    grouped = {}
    for r in rows:
        month = str(r["created_at"])[:7]
        item = grouped.setdefault(month, {"month": month, "diverted_kg": 0.0, "co2e_avoided_kg": 0.0, "contributions": 0})
        item["diverted_kg"] += float(r["weight_kg"])
        item["co2e_avoided_kg"] += float(r["co2e_avoided_kg"])
        item["contributions"] += 1
    return [{**v, "diverted_kg": round(v["diverted_kg"], 2), "co2e_avoided_kg": round(v["co2e_avoided_kg"], 2)} for _, v in sorted(grouped.items())]
