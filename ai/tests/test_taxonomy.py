import json
from pathlib import Path


def test_taco_source_labels_preserve_hazards_and_ambiguous_materials():
    taxonomy_path = Path(__file__).resolve().parents[1] / "taxonomy.json"
    taxonomy = json.loads(taxonomy_path.read_text(encoding="utf-8"))
    mapping = taxonomy["source_label_mappings"]["taco_v0.2"]

    assert mapping["Glass bottle"]["canonical_id"] == "glass"
    assert mapping["Battery"] == {"canonical_id": "electronic", "requires_manual_review": True}
    assert mapping["Aerosol"]["canonical_id"] == "hazardous_sanitary"
    assert mapping["Drink carton"]["canonical_id"] == "unmapped"
    assert mapping["Unlabeled litter"]["requires_manual_review"] is True
    assert len(mapping) == 60
