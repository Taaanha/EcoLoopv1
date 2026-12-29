from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
import csv, io, os, sqlite3, uuid

from fastapi import FastAPI, File, Form, Header, HTTPException, UploadFile
from starlette.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from .impact import estimate, monthly
from .classifier import get_classifier
from .waste_vision import (
    InvalidImageError,
    ModelUnavailableError,
    UnsupportedImageError,
)
from . import repository
from .climate import recommendations, simulate, twin, simulate_intervention, spatial_hotspots, rank_hotspot_summaries

ROOT = Path(__file__).resolve().parents[2]
DB = Path(os.getenv("ECOLOOP_DB", str(ROOT / "ecoloop.db")))
WEB = ROOT / "frontend" / "index.html"
UPLOADS = ROOT / "uploads"
CATEGORIES = {"Organic", "Recyclable", "Non-recyclable"}

def connect():
    DB.parent.mkdir(parents=True, exist_ok=True)
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; return c

def init_db():
    with connect() as c:
        c.executescript('''CREATE TABLE IF NOT EXISTS waste_records(id TEXT PRIMARY KEY,category TEXT NOT NULL,weight_kg REAL NOT NULL,description TEXT NOT NULL DEFAULT '',image_name TEXT,co2e_avoided_kg REAL NOT NULL,created_at TEXT NOT NULL,community_zone TEXT,latitude REAL,longitude REAL);
        CREATE TABLE IF NOT EXISTS food_rescue_records(id TEXT PRIMARY KEY,weight_kg REAL NOT NULL,description TEXT NOT NULL DEFAULT '',co2e_avoided_kg REAL NOT NULL,created_at TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS profiles(id TEXT PRIMARY KEY,display_name TEXT,created_at TEXT NOT NULL,updated_at TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS impact_metrics(id TEXT PRIMARY KEY,metric_month TEXT NOT NULL,diverted_kg REAL NOT NULL DEFAULT 0,rescued_kg REAL NOT NULL DEFAULT 0,estimated_co2e_kg REAL NOT NULL DEFAULT 0,created_at TEXT NOT NULL,updated_at TEXT NOT NULL);''')
        cols={r[1] for r in c.execute('PRAGMA table_info(waste_records)')}
        for name, kind in (("community_zone","TEXT"),("latitude","REAL"),("longitude","REAL")):
            if name not in cols: c.execute(f"ALTER TABLE waste_records ADD COLUMN {name} {kind}")
        if not repository.SUPABASE_ENABLED and c.execute('SELECT COUNT(*) FROM waste_records').fetchone()[0] == 0:
            now = datetime.now(timezone.utc)
            seeds = [("Organic", 2.4, "Vegetable scraps composted", 1,"Synthetic Demo Zone A",23.78,90.41),("Recyclable",1.1,"Sorted paper and cans",5,None,None,None),("Organic",3.2,"Market produce scraps",18,"Synthetic Demo Zone A",23.781,90.411),("Non-recyclable",0.7,"Mixed residual waste",35,None,None,None),("Organic",1.8,"Home compost contribution",63,"Synthetic Demo Zone B",23.79,90.42),("Recyclable",2.0,"Cardboard packaging",97,None,None,None)]
            for cat, w, desc, days, zone, lat, lon in seeds:
                stamp=(now-timedelta(days=days)).isoformat(); impact=estimate(w,cat)
                c.execute('INSERT INTO waste_records(id,category,weight_kg,description,image_name,co2e_avoided_kg,created_at,community_zone,latitude,longitude) VALUES(?,?,?,?,?,?,?,?,?,?)',(str(uuid.uuid4()),cat,w,desc,None,impact['co2e_avoided_kg'],stamp,zone,lat,lon))
            c.execute('INSERT INTO food_rescue_records VALUES(?,?,?,?,?)',(str(uuid.uuid4()),4.0,"Surplus produce shared with neighbors",6.0,(now-timedelta(days=3)).isoformat()))

@asynccontextmanager
async def lifespan(app):
    if not repository.SUPABASE_ENABLED:
        init_db()
    yield

app = FastAPI(title="EcoLoop Climate Intelligence", version="1.0.0", lifespan=lifespan)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

class WasteInput(BaseModel):
    category: str
    weight_kg: float = Field(gt=0, le=10000)
    description: str = Field(default="", max_length=500)
    image_name: str | None = None
    community_zone: str | None = Field(default=None, max_length=120)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)

class RescueInput(BaseModel):
    weight_kg: float = Field(gt=0, le=10000)
    description: str = Field(default="", max_length=500)

class ScenarioInput(BaseModel):
    weekly_organic_kg: float = Field(gt=0, le=10000)
    participation_pct: float = Field(ge=1, le=100)
    compost_pct: float = Field(ge=1, le=100)

class ImpactInput(BaseModel):
    category: str = "Organic"
    weight_kg: float = Field(gt=0, le=10000)
    rescued: bool = False

class IntelligenceScenarioInput(BaseModel):
    organic_diversion_increase_pct: float = Field(ge=0, le=100)
    food_rescue_increase_pct: float = Field(ge=0, le=100)
    compost_participation_increase_pct: float = Field(ge=0, le=100)

def records(token=None):
    if repository.SUPABASE_ENABLED:
        if not token: raise HTTPException(401, "Sign in to access private records")
        return repository.select("waste_records", token, "select=*&order=created_at.desc")
    with connect() as c: return [dict(x) for x in c.execute('SELECT * FROM waste_records ORDER BY created_at DESC')]

def rescue_records(token=None):
    if repository.SUPABASE_ENABLED:
        if not token: raise HTTPException(401, "Sign in to access private records")
        return repository.select("food_rescue_records", token, "select=*&order=created_at.desc")
    with connect() as c: return [dict(x) for x in c.execute('SELECT * FROM food_rescue_records ORDER BY created_at DESC')]

def _dashboard(token=None):
    rows=records(token); rescue=rescue_records(token)
    return {"organic_diverted_kg":round(sum(float(r['weight_kg']) for r in rows if r['category']=='Organic'),2),"total_diverted_kg":round(sum(float(r['weight_kg']) for r in rows),2),"food_rescued_kg":round(sum(float(r['weight_kg']) for r in rescue),2),"co2e_avoided_kg":round(sum(float(r['co2e_avoided_kg']) for r in rows)+sum(float(r['co2e_avoided_kg']) for r in rescue),2),"contributions":len(rows)+len(rescue),"monthly":monthly(rows+[{**r,"category":"Organic"} for r in rescue]),"recent":rows[:5],"rescue_recent":rescue[:2],"mode":"Supabase + FastAPI" if repository.SUPABASE_ENABLED else "Demo data + local SQLite"}

@app.get("/")
def home(): return FileResponse(WEB)

@app.get("/health")
def health(): return {"status":"ok","mode":"supabase" if repository.SUPABASE_ENABLED else "local demo","database":"supabase" if repository.SUPABASE_ENABLED else "sqlite"}

@app.get("/api/config")
def public_config():
    return {"storage":"supabase" if repository.SUPABASE_ENABLED else "sqlite", "supabase_url":repository.SUPABASE_URL if repository.SUPABASE_ENABLED else None, "supabase_publishable_key":repository.SUPABASE_KEY if repository.SUPABASE_ENABLED else None}

@app.get("/api/waste")
def get_waste(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization); return {"items":records(token)}

@app.post("/api/waste")
def create_waste(payload: WasteInput, authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization)
    if payload.category not in CATEGORIES: raise HTTPException(422,"Choose a supported category")
    if (payload.latitude is None) != (payload.longitude is None): raise HTTPException(422,"Latitude and longitude must be provided together")
    if repository.SUPABASE_ENABLED:
        uid=repository.user_id(token); impact=estimate(payload.weight_kg,payload.category)
        row=repository.insert("waste_records",token,{"user_id":uid,"category":payload.category,"weight_kg":payload.weight_kg,"description":payload.description,"image_path":payload.image_name,"community_zone":payload.community_zone,"latitude":payload.latitude,"longitude":payload.longitude,"co2e_avoided_kg":impact["co2e_avoided_kg"]})
        return {"item":{**row,**impact},"classification":{"mode":"manual_demo","category":payload.category,"message":"Manual category selection · demo mode"}}
    if payload.image_name and (Path(payload.image_name).name != payload.image_name or not (UPLOADS / payload.image_name).is_file()): raise HTTPException(422,"Uploaded image reference is invalid")
    impact=estimate(payload.weight_kg,payload.category); item={"id":str(uuid.uuid4()),"category":payload.category,"weight_kg":payload.weight_kg,"description":payload.description,"image_name":payload.image_name,"community_zone":payload.community_zone,"latitude":payload.latitude,"longitude":payload.longitude,"created_at":datetime.now(timezone.utc).isoformat(),**impact}
    with connect() as c: c.execute('INSERT INTO waste_records(id,category,weight_kg,description,image_name,co2e_avoided_kg,created_at,community_zone,latitude,longitude) VALUES(?,?,?,?,?,?,?,?,?,?)',(item['id'],item['category'],item['weight_kg'],item['description'],payload.image_name,item['co2e_avoided_kg'],item['created_at'],payload.community_zone,payload.latitude,payload.longitude))
    return {"item":item,"classification":{"mode":"manual_demo","category":payload.category,"message":"Manual category selection · demo mode"}}

@app.post("/api/waste/classify")
async def classify(image: UploadFile = File(...), category: str | None = Form(default=None), authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization)
    if category is not None and category not in CATEGORIES: raise HTTPException(422,"Choose a supported EcoLoop category")
    content_type=(image.content_type or "").split(";",1)[0].lower()
    if content_type not in {"image/jpeg","image/png","image/webp"}: raise HTTPException(415,"Upload a JPEG, PNG, or WebP image")
    data=await image.read(5*1024*1024+1)
    if len(data)>5*1024*1024: raise HTTPException(413,"Image must be 5 MB or smaller")
    if not data: raise HTTPException(400,"Image is empty")
    try:
        prediction = await run_in_threadpool(get_classifier().classify, data, category)
    except UnsupportedImageError as exc:
        raise HTTPException(415, str(exc)) from exc
    except InvalidImageError as exc:
        raise HTTPException(400, str(exc)) from exc
    except ModelUnavailableError as exc:
        if category is None:
            raise HTTPException(503, str(exc)) from exc
        prediction = {
            "mode": "manual_fallback",
            "model": "watersplash/waste-classification",
            "model_category": None,
            "confidence": None,
            "ecoloop_category": category,
            "mapping_status": "manual_user_selection",
            "requires_manual_confirmation": True,
            "manual_category": category,
            "message": "AI inference was unavailable. Saved category is the user's explicit manual choice.",
        }
    safe=None
    if not repository.SUPABASE_ENABLED:
        UPLOADS.mkdir(exist_ok=True); safe=f"{uuid.uuid4().hex}{Path(image.filename or 'upload').suffix.lower()}"; (UPLOADS/safe).write_bytes(data)
    return {**prediction,"image_name":safe}

@app.get("/api/dashboard")
def dashboard(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization); return _dashboard(token)

@app.get("/api/analytics")
def analytics(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization); rows=records(token); cats={k:sum(float(r['weight_kg']) for r in rows if r['category']==k) for k in sorted(CATEGORIES)}; rescue=rescue_records(token)
    trend=monthly(rows+[{**r,"category":"Organic"} for r in rescue])
    return {"categories":cats,"monthly":trend,"community_trend":trend,"co2e_avoided_kg":round(sum(r['co2e_avoided_kg'] for r in rows)+sum(r['co2e_avoided_kg'] for r in rescue),2)}

@app.get("/api/analytics/monthly")
def analytics_monthly(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization); return {"items":monthly(records(token)+[{**r,"category":"Organic"} for r in rescue_records(token)])}

@app.get("/api/community/activity")
def activity(authorization: str | None = Header(default=None)):
    if repository.SUPABASE_ENABLED:
        # Only monthly aggregates cross the privacy boundary; names, descriptions and record IDs stay private.
        return {"items":[{"kind":"achievement","label":"Community impact","detail":f"{x['diverted_kg']} kg diverted · {x['contributions']} contributions","created_at":str(x['month'])} for x in repository.community_months()]}
    rows=records(); rescues=rescue_records()
    feed=[{"kind":"waste","label":r['category']+" diversion","detail":f"{r['weight_kg']:.1f} kg · {r['description']}","created_at":r['created_at']} for r in rows]+[{"kind":"rescue","label":"Food rescue","detail":f"{r['weight_kg']:.1f} kg shared · {r['description']}","created_at":r['created_at']} for r in rescues]
    feed.sort(key=lambda x:x['created_at'],reverse=True); return {"items":feed[:20]}

@app.post("/api/food-rescue")
def food_rescue(payload: RescueInput, authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization)
    impact=estimate(payload.weight_kg,"Organic",True); item={"id":str(uuid.uuid4()),"weight_kg":payload.weight_kg,"description":payload.description,"co2e_avoided_kg":impact['co2e_avoided_kg'],"created_at":datetime.now(timezone.utc).isoformat()}
    if repository.SUPABASE_ENABLED:
        row=repository.insert("food_rescue_records",token,{"user_id":repository.user_id(token),"weight_kg":payload.weight_kg,"description":payload.description,"co2e_avoided_kg":impact['co2e_avoided_kg']})
        return {"item":{**row,**impact},"impact":impact}
    with connect() as c: c.execute('INSERT INTO food_rescue_records VALUES(?,?,?,?,?)',(item['id'],item['weight_kg'],item['description'],item['co2e_avoided_kg'],item['created_at']))
    return {"item":item,"impact":impact}

@app.get("/api/reports/export")
def export(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization)
    output=io.StringIO(); writer=csv.writer(output); writer.writerow(["id","record_type","category","weight_kg","description","co2e_avoided_kg","created_at"])
    for r in records(token): writer.writerow([r["id"],"waste",r["category"],r["weight_kg"],r["description"],r["co2e_avoided_kg"],r["created_at"]])
    rescue=rescue_records(token)
    for r in rescue: writer.writerow([r["id"],"food_rescue","Food rescue",r["weight_kg"],r["description"],r["co2e_avoided_kg"],r["created_at"]])
    return StreamingResponse(iter([output.getvalue()]),media_type="text/csv",headers={"Content-Disposition":"attachment; filename=ecoloop-report.csv"})

@app.post("/api/climate/impact")
def climate_impact(payload: ImpactInput):
    if payload.category not in CATEGORIES: raise HTTPException(422,"Choose a supported category")
    return estimate(payload.weight_kg,payload.category,payload.rescued)

@app.get("/api/climate/twin")
def climate_twin(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization); return twin(_dashboard(token))

@app.post("/api/climate/simulate")
def climate_simulate(payload: ScenarioInput):
    return simulate(payload.weekly_organic_kg,payload.participation_pct,payload.compost_pct)

@app.get("/api/climate/recommendations")
def climate_recommendations(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization); return {"items":recommendations(_dashboard(token))}

@app.get("/api/climate/hotspots")
def climate_hotspots(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization)
    if repository.SUPABASE_ENABLED:
        return {"scope":"privacy-safe community aggregates","items":repository.community_hotspots()}
    rows=records(); grouped={cat:sum(float(r['weight_kg']) for r in rows if r['category']==cat) for cat in CATEGORIES}
    return {"scope":"demo category hotspots; location data is not configured","items":[{"hotspot":k,"diverted_kg":round(v,2),"contributions":sum(1 for r in rows if r['category']==k)} for k,v in sorted(grouped.items(),key=lambda x:x[1],reverse=True)]}

@app.get("/api/intelligence/hotspots")
def intelligence_hotspots(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization)
    if repository.SUPABASE_ENABLED:
        return {"scope":"privacy-safe community aggregates (five-household threshold)","is_synthetic":False,"items":rank_hotspot_summaries(repository.community_hotspots())}
    return {"scope":"synthetic demo coordinates; replace with consented community locations","is_synthetic":True,"items":spatial_hotspots(records())}

@app.post("/api/intelligence/simulate")
def intelligence_simulate(payload: IntelligenceScenarioInput, authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization); waste=records(token); rescue=rescue_records(token)
    organic=sum(float(r['weight_kg']) for r in waste if r['category']=='Organic')
    rescued=sum(float(r['weight_kg']) for r in rescue)
    return simulate_intervention(organic,rescued,payload.organic_diversion_increase_pct,payload.food_rescue_increase_pct,payload.compost_participation_increase_pct)

@app.get("/api/profile")
def profile(authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization)
    if not repository.SUPABASE_ENABLED: raise HTTPException(404,"Profile settings are available after Supabase sign-in")
    uid=repository.user_id(token); items=repository.select("profiles",token,f"select=*&id=eq.{uid}")
    return items[0] if items else {"id":uid,"display_name":"","community_area":""}

@app.patch("/api/profile")
def profile_update(payload: dict, authorization: str | None = Header(default=None)):
    token=repository.token_from_header(authorization)
    if not repository.SUPABASE_ENABLED: raise HTTPException(404,"Profile settings are available after Supabase sign-in")
    allowed={k:v for k,v in payload.items() if k in {"display_name","community_area"}}
    return repository.update_profile(token,allowed)

app.mount("/static", StaticFiles(directory=str(WEB.parent)), name="static")
