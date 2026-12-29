from app.climate import simulate_intervention, spatial_hotspots


def test_spatial_hotspots_group_rank_and_ignore_unmapped():
    rows = [
        {"category":"Organic", "weight_kg":2, "latitude":23.78, "longitude":90.41, "community_zone":"North"},
        {"category":"Organic", "weight_kg":4, "latitude":23.781, "longitude":90.411, "community_zone":"North"},
        {"category":"Recyclable", "weight_kg":500, "latitude":23.78, "longitude":90.41, "community_zone":"North"},
        {"category":"Organic", "weight_kg":100, "latitude":None, "longitude":None},
    ]
    items = spatial_hotspots(rows)
    assert len(items) == 1
    assert items[0]["submission_count"] == 2
    assert items[0]["total_organic_waste_kg"] == 6
    assert items[0]["priority_score"] == 100
    assert items[0]["ranking_explanation"]


def test_spatial_hotspots_empty_and_invalid_coordinates():
    assert spatial_hotspots([]) == []
    assert spatial_hotspots([{"category":"Organic", "weight_kg":2, "latitude":91, "longitude":0}]) == []


def test_intervention_is_deterministic_and_monotonic():
    args = (20, 5, 30, 40, 20)
    a = simulate_intervention(*args)
    b = simulate_intervention(*args)
    assert a == b
    interval = a["uncertainty"]["co2e_scenario_kg"]
    assert interval["p10"] <= interval["p50"] <= interval["p90"]
    assert a["scenario"]["organic_diverted_kg"] >= a["baseline"]["organic_diverted_kg"]
    zero = simulate_intervention(20, 5, 0, 0, 0)
    assert zero["scenario"]["co2e_kg"] == zero["baseline"]["co2e_kg"]
