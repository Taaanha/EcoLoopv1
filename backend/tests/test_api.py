import io
import pytest
from PIL import Image
from fastapi.testclient import TestClient
from app import main, repository
from app.waste_vision import ModelUnavailableError

@pytest.fixture
def client(tmp_path, monkeypatch):
    monkeypatch.setattr(main, "DB", tmp_path / "test.db")
    with TestClient(main.app) as c:
        yield c

def test_health_and_home(client):
    assert client.get("/health").json()["status"] == "ok"
    assert "EcoLoop" in client.get("/").text
    assert client.get("/static/app.js").status_code == 200

def test_climate_tools_are_explainable(client):
    impact=client.post("/api/climate/impact",json={"category":"Organic","weight_kg":2})
    assert impact.status_code == 200 and impact.json()["is_estimate"] is True
    scenario=client.post("/api/climate/simulate",json={"weekly_organic_kg":8,"participation_pct":60,"compost_pct":70})
    assert scenario.status_code == 200
    assert scenario.json()["iterations"] == 5000
    assert scenario.json()["annual_diverted_kg"]["p10"] <= scenario.json()["annual_diverted_kg"]["median"]
    assert client.get("/api/climate/twin").status_code == 200
    assert client.get("/api/climate/hotspots").status_code == 200

def test_intelligence_simulation_and_geospatial_hotspots(client):
    result=client.post("/api/intelligence/simulate",json={"organic_diversion_increase_pct":40,"food_rescue_increase_pct":25,"compost_participation_increase_pct":30})
    assert result.status_code == 200
    data=result.json()
    assert data["iterations"] == 800 and data["is_estimate"]
    interval=data["uncertainty"]["co2e_scenario_kg"]
    assert interval["p10"] <= interval["p50"] <= interval["p90"]
    assert client.post("/api/intelligence/simulate",json={"organic_diversion_increase_pct":101,"food_rescue_increase_pct":0,"compost_participation_increase_pct":0}).status_code == 422
    hotspots=client.get("/api/intelligence/hotspots").json()
    assert hotspots["is_synthetic"] is True
    assert hotspots["items"] and hotspots["items"][0]["priority_score"] > 0

def test_supabase_private_routes_require_and_forward_user_token(client, monkeypatch):
    monkeypatch.setattr(repository, "SUPABASE_ENABLED", True)
    assert client.get("/api/dashboard").status_code == 401
    calls=[]
    def fake_request(path, **kwargs):
        calls.append((path,kwargs))
        if path == "/auth/v1/user": return {"id":"user-a"}
        if path.startswith("/rest/v1/waste_records?"): return []
        if path.startswith("/rest/v1/food_rescue_records?"): return []
        return []
    monkeypatch.setattr(repository, "_request", fake_request)
    response=client.get("/api/dashboard",headers={"Authorization":"Bearer user-session"})
    assert response.status_code == 200
    assert all(kwargs.get("token") == "user-session" for path,kwargs in calls if path.startswith("/rest/v1/"))

def test_supabase_write_is_owned_by_authenticated_user(client, monkeypatch):
    monkeypatch.setattr(repository, "SUPABASE_ENABLED", True)
    inserted=[]
    def fake_request(path, **kwargs):
        if path == "/auth/v1/user": return {"id":"verified-user"}
        if path == "/rest/v1/waste_records":
            inserted.append((kwargs["token"],kwargs["payload"]))
            return [{"id":"record-1",**kwargs["payload"],"created_at":"2026-12-21T00:00:00+00:00"}]
        return []
    monkeypatch.setattr(repository,"_request",fake_request)
    response=client.post("/api/waste",headers={"Authorization":"Bearer signed-user-token"},json={"category":"Organic","weight_kg":1.25,"description":"Peels"})
    assert response.status_code == 200
    assert inserted[0][0] == "signed-user-token"
    assert inserted[0][1]["user_id"] == "verified-user"

def test_waste_submission_updates_analytics_and_export(client):
    before = client.get("/api/dashboard").json()
    response = client.post("/api/waste", json={"category":"Organic","weight_kg":2.5,"description":"Peels"})
    assert response.status_code == 200
    assert response.json()["classification"]["mode"] == "manual_demo"
    after = client.get("/api/dashboard").json()
    assert after["organic_diverted_kg"] == pytest.approx(before["organic_diverted_kg"] + 2.5)
    assert after["co2e_avoided_kg"] > before["co2e_avoided_kg"]
    assert len(client.get("/api/analytics").json()["monthly"]) >= 1
    assert "Peels" in client.get("/api/reports/export").text

def test_validation_and_food_rescue(client):
    assert client.post("/api/waste", json={"category":"Mystery","weight_kg":1}).status_code == 422
    assert client.post("/api/waste", json={"category":"Organic","weight_kg":0}).status_code == 422
    r=client.post("/api/food-rescue",json={"weight_kg":1.2,"description":"Apples"})
    assert r.status_code == 200
    assert client.get("/api/community/activity").json()["items"][0]["label"] == "Food rescue"
    assert "food_rescue" in client.get("/api/reports/export").text

def test_image_upload_checks_content(client, monkeypatch, tmp_path):
    actual_classifier_factory = main.get_classifier
    class MockVisionClassifier:
        def classify(self, data, manual_category=None):
            assert data.startswith(b"\x89PNG")
            return {"mode":"vision_transformer","model_category":"Biological","confidence":0.94,"ecoloop_category":"Organic","requires_manual_confirmation":False}

    monkeypatch.setattr(main, "get_classifier", lambda: MockVisionClassifier())
    monkeypatch.setattr(main, "UPLOADS", tmp_path / "uploads")
    buffer=io.BytesIO(); Image.new("RGB",(12,8),(10,80,20)).save(buffer,format="PNG")
    ok=client.post("/api/waste/classify",data={"category":"Organic"},files={"image":("scraps.png",io.BytesIO(buffer.getvalue()),"image/png")})
    assert ok.status_code == 200
    assert ok.json()["model_category"] == "Biological"
    assert ok.json()["confidence"] == 0.94
    assert ok.json()["ecoloop_category"] == "Organic"
    assert ok.json()["image_name"]

    monkeypatch.setattr(main, "get_classifier", actual_classifier_factory)
    bad=client.post("/api/waste/classify",files={"image":("bad.png",io.BytesIO(b"nope"),"image/png")})
    assert bad.status_code == 400
    unsupported=client.post("/api/waste/classify",files={"image":("x.gif",io.BytesIO(b"GIF89a"),"image/gif")})
    assert unsupported.status_code == 415
    oversized=client.post("/api/waste/classify",files={"image":("large.png",io.BytesIO(b"x"*(5*1024*1024+1)),"image/png")})
    assert oversized.status_code == 413

def test_classification_endpoint_returns_manual_choice_for_unmapped_prediction(client, monkeypatch):
    class UnmappedClassifier:
        def classify(self, data, manual_category=None):
            return {"mode":"vision_transformer","model_category":"Green-Glass","confidence":0.99,"ecoloop_category":None,"mapping_status":"unmapped_manual_choice_required","requires_manual_confirmation":True}
    monkeypatch.setattr(main,"get_classifier",lambda:UnmappedClassifier())
    buffer=io.BytesIO(); Image.new("RGB",(3,3)).save(buffer,format="PNG")
    response=client.post("/api/waste/classify",files={"image":("jar.png",io.BytesIO(buffer.getvalue()),"image/png")})
    assert response.status_code == 200
    assert response.json()["model_category"] == "Green-Glass"
    assert response.json()["ecoloop_category"] is None
    assert response.json()["requires_manual_confirmation"] is True

def test_model_failure_is_reported_or_uses_explicit_manual_category(client, monkeypatch, tmp_path):
    class BrokenClassifier:
        def classify(self, data, manual_category=None):
            raise ModelUnavailableError("model unavailable")
    monkeypatch.setattr(main,"get_classifier",lambda:BrokenClassifier())
    monkeypatch.setattr(main,"UPLOADS",tmp_path / "uploads")
    buffer=io.BytesIO(); Image.new("RGB",(3,3)).save(buffer,format="PNG")
    data=buffer.getvalue()
    unavailable=client.post("/api/waste/classify",files={"image":("x.png",io.BytesIO(data),"image/png")})
    assert unavailable.status_code == 503
    manual=client.post("/api/waste/classify",data={"category":"Recyclable"},files={"image":("x.png",io.BytesIO(data),"image/png")})
    assert manual.status_code == 200
    assert manual.json()["mode"] == "manual_fallback"
    assert manual.json()["ecoloop_category"] == "Recyclable"
