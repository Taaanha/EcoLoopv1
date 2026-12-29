"""Explainable, deterministic climate scenario and hotspot calculations."""
from __future__ import annotations

import math
import random

from .impact import factors


def _quantile(values: list[float], q: float) -> float:
    ordered = sorted(values)
    if not ordered:
        return 0.0
    pos = (len(ordered) - 1) * q
    lo, hi = math.floor(pos), math.ceil(pos)
    return ordered[lo] if lo == hi else ordered[lo] * (hi - pos) + ordered[hi] * (pos - lo)


def simulate_intervention(organic_kg: float, rescued_kg: float, organic_pct: float,
                          rescue_pct: float, compost_pct: float,
                          runs: int = 800, seed: int = 20261221) -> dict:
    cfg = factors()
    organic_extra = organic_kg * organic_pct / 100 + organic_kg * cfg["eligible_organic_recovery_fraction"] * compost_pct / 100
    rescue_extra = rescued_kg * rescue_pct / 100
    organic_factor = cfg["co2e_uncertainty_factors_kg_per_kg"]["Organic"]
    rescue_factor = cfg["co2e_uncertainty_factors_kg_per_kg"]["Food rescue"]
    base_co2 = organic_kg * organic_factor["base"] + rescued_kg * rescue_factor["base"]
    rng = random.Random(seed)
    samples = [organic_extra * rng.triangular(organic_factor["low"], organic_factor["high"], organic_factor["base"])
               + rescue_extra * rng.triangular(rescue_factor["low"], rescue_factor["high"], rescue_factor["base"])
               for _ in range(runs)]
    add = {"p10": round(_quantile(samples, .1), 2), "p50": round(_quantile(samples, .5), 2), "p90": round(_quantile(samples, .9), 2)}
    scenario_co2 = {k: round(base_co2 + v, 2) for k, v in add.items()}
    result = {
        "baseline": {"organic_diverted_kg": round(organic_kg, 2), "food_rescued_kg": round(rescued_kg, 2), "co2e_kg": round(base_co2, 2)},
        "scenario": {"organic_diverted_kg": round(organic_kg + organic_extra, 2), "food_rescued_kg": round(rescued_kg + rescue_extra, 2), "co2e_kg": scenario_co2["p50"]},
        "additional": {"organic_diverted_kg": round(organic_extra, 2), "food_rescued_kg": round(rescue_extra, 2), "co2e_kg": add},
        "uncertainty": {"co2e_scenario_kg": {"p10": scenario_co2["p10"], "p50": scenario_co2["p50"], "p90": scenario_co2["p90"]}},
        "inputs_pct": {"organic_diversion_increase": organic_pct, "food_rescue_increase": rescue_pct, "compost_participation_increase": compost_pct},
        "iterations": runs, "seed": seed, "is_estimate": True,
        "assumptions": cfg["assumption"] + " Compost recovery is modeled as an additional eligible fraction; scenario inputs are relative increases over current recorded totals.",
        "factors": {"organic_kg_co2e_per_kg": organic_factor, "food_rescue_kg_co2e_per_kg": rescue_factor},
    }
    if cfg.get("household_savings_per_kg") is not None:
        result["scenario"]["savings_estimate"] = round((organic_extra + rescue_extra) * cfg["household_savings_per_kg"], 2)
        result["scenario"]["currency"] = cfg["currency"]
    return result


def spatial_hotspots(rows: list[dict]) -> list[dict]:
    cfg = factors(); grid = float(cfg["spatial_grid_degrees"]); groups = {}
    for row in rows:
        if row.get("category") != "Organic":
            continue
        try:
            lat, lon = float(row["latitude"]), float(row["longitude"])
            if not (-90 <= lat <= 90 and -180 <= lon <= 180):
                continue
            cell = (math.floor(lat / grid), math.floor(lon / grid))
            key = (row.get("community_zone") or "Mapped community", *cell)
            item = groups.setdefault(key, {"zone_name": f"{key[0]} · grid {cell[0]},{cell[1]}", "community_zone": key[0], "latitude": (cell[0] + .5) * grid, "longitude": (cell[1] + .5) * grid, "total_organic_waste_kg": 0.0, "submission_count": 0})
            item["total_organic_waste_kg"] += float(row["weight_kg"]); item["submission_count"] += 1
        except (KeyError, TypeError, ValueError):
            continue
    max_kg = max((x["total_organic_waste_kg"] for x in groups.values()), default=0)
    output = []
    for item in groups.values():
        lat = math.radians(item["latitude"])
        area = max(.01, (111.32 * grid) * (111.32 * grid) * abs(math.cos(lat)))
        density = item["total_organic_waste_kg"] / area
        volume_score = item["total_organic_waste_kg"] / max_kg if max_kg else 0
        density_score = min(1.0, density / max(1.0, max_kg / area))
        score = round(100 * (cfg["hotspot_volume_weight"] * volume_score + cfg["hotspot_density_weight"] * density_score), 1)
        item.update({"total_organic_waste_kg": round(item["total_organic_waste_kg"], 2), "average_kg_per_submission": round(item["total_organic_waste_kg"] / item["submission_count"], 2), "contribution_density_per_km2": round(density, 2), "priority_score": score, "intervention_priority": "High" if score >= 70 else "Medium" if score >= 35 else "Monitor", "ranking_explanation": "Ranked by 70% normalized organic volume and 30% normalized contribution density within mapped grid cells.", "recommended_intervention": "Prioritize community compost collection and food rescue outreach."})
        output.append(item)
    return sorted(output, key=lambda x: (-x["priority_score"], x["zone_name"]))


def rank_hotspot_summaries(rows: list[dict]) -> list[dict]:
    """Attach explainable priorities to privacy-thresholded database aggregates."""
    if not rows:
        return []
    cfg = factors()
    max_volume = max(float(r.get("total_organic_waste_kg", 0) or 0) for r in rows) or 1
    max_density = max(float(r.get("contribution_density_per_km2", 0) or 0) for r in rows) or 1
    ranked = []
    for raw in rows:
        row = dict(raw)
        volume = float(row.get("total_organic_waste_kg", 0) or 0)
        density = float(row.get("contribution_density_per_km2", 0) or 0)
        score = round(100 * (cfg["hotspot_volume_weight"] * volume / max_volume + cfg["hotspot_density_weight"] * density / max_density), 1)
        row.update({"priority_score": score, "intervention_priority": "High" if score >= 70 else "Medium" if score >= 35 else "Monitor", "ranking_explanation": "Ranked by 70% normalized organic volume and 30% normalized contribution density; location is shown only for grid cells with at least five participating households.", "recommended_intervention": "Prioritize community compost collection and food rescue outreach."})
        ranked.append(row)
    return sorted(ranked, key=lambda x: (-x["priority_score"], str(x.get("zone_name", ""))))


def recommendations(d):
    items = []
    if d["organic_diverted_kg"] < 20: items.append({"title":"Expand compost participation", "reason":"Organic diversion is still low; invite households to a shared collection point.", "priority":"high"})
    if d["food_rescued_kg"] < 10: items.append({"title":"Coordinate food rescue", "reason":"A regular market pickup can prevent edible surplus from becoming waste.", "priority":"medium"})
    return items or [{"title":"Keep the loop moving", "reason":"Maintain current sorting and rescue participation.", "priority":"medium"}]


def twin(d):
    return {"title":"Climate Action Twin", "baseline":d, "insights":["Increase organic diversion and food rescue to improve estimated avoided emissions.","Use hotspot rankings to prioritize collection routes."], "is_estimate":True}


def simulate(weekly_kg, participation_pct, compost_pct, runs=5000, seed=17):
    cfg=factors(); rng=random.Random(seed); base=weekly_kg*52*participation_pct/100
    vals=[base*(.55+rng.random()*.9)*compost_pct/100 for _ in range(runs)]
    co2=[x*cfg["co2e_avoided_kg_per_kg"]["Organic"] for x in vals]
    return {"annual_diverted_kg":{"p10":round(_quantile(vals,.1),2),"median":round(_quantile(vals,.5),2),"p90":round(_quantile(vals,.9),2)},"annual_co2e_avoided_kg":{"p10":round(_quantile(co2,.1),2),"median":round(_quantile(co2,.5),2),"p90":round(_quantile(co2,.9),2)},"iterations":runs,"assumptions":cfg["assumption"]}
