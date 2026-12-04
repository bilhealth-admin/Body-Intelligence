"""Opt-in operator intake for licensed partner foods and published composition studies.
Run from the project root:

python -m tool.nutrition_platform.partner_importer --queue review.sqlite stage foods.csv --kind restaurant --supplier example --rights-file permission.txt --license contract-2026
python -m tool.nutrition_platform.partner_importer --queue review.sqlite pending
python -m tool.nutrition_platform.partner_importer --queue review.sqlite decide 1 approve --reviewer operator --reason "Checked label, serving and QA rights"
python -m tool.nutrition_platform.partner_importer --queue review.sqlite export --supplier example --market JO --rights-sha256 HASH --output qa-master.sqlite

CSV headers: source_id,market,name,barcode,basis_grams,kcal,protein_g,carbs_g,fat_g.
Optional headers: name_ar, serving_grams, serving_label_en, serving_label_ar.
Nutrient values refer to basis_grams. When provided, a serving label and its
source-reported gram weight describe one separate labeled portion. Leave all
serving fields blank if the source lacks either term. Barcode may be blank for
menu items and must be blank for published studies of prepared dishes. For a
published study, use a traceable citation as the supplier. A rights file
identifies the evidence a trusted operator
must actually review. The local queue and its review decisions are private.
Each export is a fresh, single-supplier/market/grant canonical snapshot for QA.
Pass --mobile to export the standard FTS5 mobile layout with market and rights metadata.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import math
import os
import re
import sqlite3
import tempfile
from contextlib import closing
from pathlib import Path

from .canonical_model import create_canonical_database, stable_bil_food_id, utc_now
from .catalog_pack_publisher import sha256_file
from .mobile_catalog_builder import CatalogProfile, build_mobile_catalog
from .quality_engine import (
    NutritionQualityEngine, QualityInput, install_quality_schema,
    normalize_barcode, persist_assessment,
)

NUTRIENTS = {"energy": "kcal", "protein": "protein_g", "carbohydrate": "carbs_g", "fat": "fat_g"}
COLUMNS = {"source_id", "market", "name", "barcode", "basis_grams", *NUTRIENTS.values()}
SERVING_LABEL_COLUMNS = ("serving_label_en", "serving_label_ar")
SERVING_COLUMNS = {"serving_grams", *SERVING_LABEL_COLUMNS}
OPTIONAL_COLUMNS = {"name_ar", *SERVING_COLUMNS}
KINDS = ("manufacturer", "restaurant", "barcode_contribution", "published_study")
QUEUE_SCHEMA = """
CREATE TABLE IF NOT EXISTS partner_batch(
    batch_id TEXT PRIMARY KEY, kind TEXT NOT NULL, supplier TEXT NOT NULL,
    csv_sha256 TEXT NOT NULL, license TEXT NOT NULL, rights_sha256 TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS partner_submission(
    id INTEGER PRIMARY KEY, batch_id TEXT NOT NULL REFERENCES partner_batch,
    food_id TEXT NOT NULL, market TEXT NOT NULL, gtin14 TEXT, evidence TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending'
      CHECK(status IN ('pending','approved','rejected','withdrawn','superseded')),
    UNIQUE(batch_id,food_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS partner_approved_food
    ON partner_submission(food_id) WHERE status='approved';
CREATE UNIQUE INDEX IF NOT EXISTS partner_approved_gtin
    ON partner_submission(market,gtin14) WHERE status='approved' AND gtin14 IS NOT NULL;
CREATE TABLE IF NOT EXISTS partner_decision(
    submission INTEGER NOT NULL REFERENCES partner_submission, action TEXT NOT NULL,
    reviewer TEXT NOT NULL, reason TEXT NOT NULL, decided_at TEXT NOT NULL
);
"""


def digest(value: object) -> str:
    body = json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(body.encode()).hexdigest()


def market_code(value: str) -> str:
    value = value.strip().upper()
    if not re.fullmatch(r"[A-Z]{2}", value):
        raise ValueError("market must use a two-letter country code")
    return value


def normalized_row(row: dict, kind: str) -> dict:
    if None in row or any(value is None for value in row.values()):
        raise ValueError("unexpected column count")
    result = {key: value.strip() for key, value in row.items()}
    if not result["source_id"] or not result["name"]:
        raise ValueError("source_id and display name are required")
    result["market"] = market_code(result["market"])
    barcode = result["barcode"]
    if kind == "barcode_contribution" and not barcode:
        raise ValueError("barcode contributions require a GTIN")
    if kind == "published_study" and barcode:
        raise ValueError("published prepared-food studies cannot claim a GTIN")
    if barcode and (not re.fullmatch("[0-9]+", barcode) or normalize_barcode(barcode)[1] != "valid"):
        raise ValueError("invalid GTIN")
    for key in ("basis_grams", *NUTRIENTS.values()):
        value = float(result[key])
        if not math.isfinite(value) or value < 0:
            raise ValueError(f"invalid number for {key}")
        result[key] = value
    grams = result["basis_grams"]
    if grams <= 0 or result["kcal"] / grams > 9 or sum(result[key] / grams for key in ("protein_g", "carbs_g", "fat_g")) > 1.02:
        raise ValueError("nutrients or weight inconsistent with gram-based label")
    serving_grams = result.get("serving_grams")
    has_serving_label = any(result.get(key) for key in SERVING_LABEL_COLUMNS)
    if bool(serving_grams) != has_serving_label:
        raise ValueError("a verified serving requires its label and measured gram weight")
    if serving_grams:
        weight = float(serving_grams)
        if not math.isfinite(weight) or weight <= 0:
            raise ValueError("invalid measured gram weight for serving")
        result["serving_grams"] = weight
    for key in SERVING_COLUMNS:
        if key in result and not result[key]:
            del result[key]
    return result


def stage(db, path: Path, kind: str, supplier: str, license: str = "", rights_file: Path | None = None):
    supplier, license = supplier.strip(), license.strip()
    if not supplier or kind not in KINDS:
        raise ValueError("supplier and supported source kind are required")
    if bool(license) != bool(rights_file):
        raise ValueError("provide the license and its evidence file together")
    if rights_file and rights_file.stat().st_size == 0:
        raise ValueError("empty rights evidence")
    rights = sha256_file(rights_file) if rights_file else ""
    data = path.read_bytes()
    file_hash = hashlib.sha256(data).hexdigest()
    batch = digest([kind, supplier, file_hash, license, rights])
    reader = csv.DictReader(io.StringIO(data.decode("utf-8-sig"), newline=""), strict=True)
    headers = reader.fieldnames or []
    named_columns = set(headers)
    if len(named_columns) != len(headers) or not COLUMNS <= named_columns <= COLUMNS | OPTIONAL_COLUMNS:
        raise ValueError("unexpected CSV headers")
    with db:
        db.execute("BEGIN IMMEDIATE")
        if not db.execute("select 1 from partner_batch where batch_id=?", (batch,)).fetchone():
            db.execute("insert into partner_batch values(?,?,?,?,?,?)", (batch, kind, supplier, file_hash, license, rights))
            count = 0
            for raw in reader:
                try:
                    row = normalized_row(raw, kind)
                except ValueError as exc:
                    raise ValueError(f"CSV line {reader.line_num}: {exc}") from exc
                key = digest([kind, supplier, row["source_id"], row["market"]])
                food_id = stable_bil_food_id("partner:" + key)
                gtin14 = row["barcode"].zfill(14) if row["barcode"] else None
                db.execute(
                    "insert into partner_submission(batch_id,food_id,market,gtin14,evidence) values(?,?,?,?,?)",
                    (batch, food_id, row["market"], gtin14, json.dumps(row, ensure_ascii=False)),
                )
                count += 1
            if count == 0:
                raise ValueError("empty CSV")
    return {"batch_id": batch, "csv_sha256": file_hash, "rights_sha256": rights}


def decide(db, submission: int, action: str, reviewer: str, reason: str):
    if not reviewer.strip() or not reason.strip() or action not in ("approve", "reject", "withdraw"):
        raise ValueError("reviewer, reason and valid action required")
    with db:
        db.execute("BEGIN IMMEDIATE")
        row = db.execute(
            "select s.*,b.rights_sha256 from partner_submission s join partner_batch b using(batch_id) where s.id=?",
            (submission,),
        ).fetchone()
        expected = "approved" if action == "withdraw" else "pending"
        if row is None or row["status"] != expected:
            raise ValueError(f"decision requires a {expected} submission")
        now = utc_now()

        def record(item_id, state):
            db.execute("update partner_submission set status=? where id=?", (state, item_id))
            db.execute("insert into partner_decision values(?,?,?,?,?)", (item_id, state, reviewer, reason, now))

        if action == "approve":
            if not row["rights_sha256"]:
                raise ValueError("reuse permission evidence is required before approval")
            newer = db.execute(
                """select 1 from partner_submission where food_id=? and id>?
                   and status in ('approved','withdrawn','superseded')""",
                (row["food_id"], submission),
            ).fetchone()
            if newer:
                raise ValueError("a newer revision has already been reviewed for delivery")
            previous = db.execute(
                "select id from partner_submission where food_id=? and status='approved'", (row["food_id"],)
            ).fetchone()
            if previous:
                record(previous[0], "superseded")
        record(submission, {"approve":"approved", "reject":"rejected", "withdraw":"withdrawn"}[action])


def project_food(master, item):
    row = json.loads(item["evidence"])
    now = utc_now()
    food = item["food_id"]
    is_published_study = item["kind"] == "published_study"
    kind = "prepared" if item["kind"] in ("restaurant", "published_study") else "branded"
    master.execute(
        """insert into canonical_food(bil_food_id,food_kind,canonical_name_en,canonical_name_ar,created_at,updated_at)
           values(?,?,?,?,?,?)""", (food, kind, row["name"], row.get("name_ar") or None, now, now),
    )
    source_system = "PUBLISHED_STUDY" if is_published_study else "PARTNER_" + item["kind"].upper()
    source_id = master.execute(
        """insert into source_record(source_system,source_version,external_id,bil_food_id,source_payload_hash,imported_at)
           values(?,?,?,?,?,?)""", (source_system, item["csv_sha256"], row["source_id"], food, digest(row), now),
    ).lastrowid
    code = row["barcode"]
    grams = row["basis_grams"]
    serving_grams = row.get("serving_grams")
    portion_weights = (grams,) if serving_grams is None else (grams, serving_grams)
    values = {key: (row[column] / grams) * 100 for key, column in NUTRIENTS.items()}
    assessment = NutritionQualityEngine().assess(QualityInput(
        source_record_id=source_id, source_system=source_system, name=row["name"], barcode=code or None,
        food_kind=kind, nutrient_values=values, portion_gram_weights=portion_weights,
        identity_evidence_count=2 if code else 1,
    ))
    confidence = assessment.overall_score / 100
    master.execute("insert into partner_provenance values(?,?,?,?,?,?,?)",
                   (source_id, item["supplier"], item["market"], item["license"], item["rights_sha256"], item["batch_id"], item["id"]))
    for language, name in (("und", row["name"]), ("ar", row.get("name_ar"))):
        if name:
            master.execute(
                """insert into food_name(bil_food_id,language,name,normalized_name,name_type,source_record_id,confidence)
                   values(?,?,?,?,'source',?,?)""", (food, language, name, name.casefold(), source_id, confidence),
            )
    if code:
        master.execute(
            """insert into barcode_claim(normalized_gtin,bil_food_id,source_record_id,claim_status,confidence,market_code)
               values(?,?,?,'active',?,?)""", (code, food, source_id, confidence, item["market"]),
        )
    master.execute(
        """insert into portion(bil_food_id,amount,unit_code,gram_weight,source_record_id,confidence)
           values(?,?,'g',?,?,?)""", (food, grams, grams, source_id, confidence),
    )
    if serving_grams is not None:
        master.execute(
            """insert into portion(bil_food_id,amount,unit_code,gram_weight,description_en,
               description_ar,source_record_id,confidence) values(?,1,'serving',?,?,?,?,?)""",
            (food, serving_grams, row.get("serving_label_en"), row.get("serving_label_ar"),
             source_id, confidence),
        )
    derivation = (
        "published composition normalized by source reference mass"
        if is_published_study else "partner label normalized by measured mass"
    )
    for key, value in values.items():
        master.execute(
            """insert into nutrient_evidence(bil_food_id,bil_nutrient_id,amount,basis,source_record_id,derivation_method,
               confidence,is_explicit_zero,created_at) values(?,?,?,'per_100g',?,?,?,?,?)""",
            (food, key, value, source_id, derivation, confidence, int(row[NUTRIENTS[key]] == 0), now),
        )
    return assessment


def _index_mobile_barcode_representations(pack: sqlite3.Connection) -> None:
    claims = pack.execute(
        "select normalized_gtin,bil_food_id,market_code,confidence from barcode where length(normalized_gtin)<14"
    ).fetchall()
    representations = []
    for barcode, food_id, market, confidence in claims:
        # GS1 pads a known GTIN to 14 digits. Readers can also return UPC-A with an implied zero.
        equivalents = [barcode.zfill(14)]
        if len(barcode) == 12:
            equivalents.append("0" + barcode)
        for equivalent in equivalents:
            if normalize_barcode(equivalent)[1] == "valid":
                # Keep the reviewed spelling first when mobile reads a food's display barcode.
                representations.append((equivalent, food_id, market, confidence * 0.99))
    pack.executemany(
        "insert into barcode(normalized_gtin,bil_food_id,market_code,confidence) values(?,?,?,?)",
        representations,
    )


def export_master(db, output: Path, supplier: str, market: str, rights: str, *, mobile: bool = False):
    market = market_code(market)
    if not supplier.strip() or not re.fullmatch("[0-9a-f]{64}", rights):
        raise ValueError("export requires a supplier and an exact reviewed rights-file SHA-256")
    if output.exists():
        raise FileExistsError(output)
    with tempfile.TemporaryDirectory(dir=output.parent) as temporary:
        snapshot = Path(temporary) / "master.sqlite"
        create_canonical_database(snapshot)
        install_quality_schema(snapshot)
        with db, closing(sqlite3.connect(snapshot)) as master, master:
            master.execute("pragma foreign_keys=on")
            master.execute("""create table partner_provenance(source_record_id integer primary key references source_record,
                           supplier text,market text,license text,rights_sha256 text,batch_id text,reviewed_submission_id integer)""")
            for key in NUTRIENTS:
                master.execute("insert into nutrient_definition values(?,?,?,?,?)",
                               (key,key,"kcal" if key=="energy" else "g",None,utc_now()))
            metadata = {"partner_supplier": supplier, "partner_market": market,
                        "partner_rights_sha256": rights, "partner_scope": "isolated_qa"}
            for key, value in metadata.items():
                master.execute("insert into schema_metadata values(?,?)",(key,value))
            db.execute("begin")
            grants = db.execute("select distinct license from partner_batch where supplier=? and rights_sha256=? order by license",
                                (supplier, rights)).fetchall()
            if not grants:
                raise ValueError("unknown source or rights grant")
            metadata["partner_license"] = json.dumps([row[0] for row in grants], ensure_ascii=False)
            master.execute("insert into schema_metadata values('partner_license',?)", (metadata["partner_license"],))
            rows = db.execute(
                """select s.*,b.kind,b.supplier,b.csv_sha256,b.license,b.rights_sha256 from partner_submission s
                   join partner_batch b using(batch_id) where s.status='approved' and b.supplier=? and s.market=?
                   and b.rights_sha256=? order by s.id""", (supplier, market, rights),
            )
            assessments = []
            barcode_contributions = []
            for row in rows:
                assessments.append(project_food(master, row))
                if row["kind"] == "barcode_contribution":
                    barcode_contributions.append((row["food_id"],))
        for assessment in assessments:
            persist_assessment(snapshot, assessment)
        delivered = None
        if mobile:
            delivery = Path(temporary) / "delivery.sqlite"
            profile = CatalogProfile("partner-qa", market_code=market)
            delivered = build_mobile_catalog(snapshot, delivery, profile)["rows"]
            with closing(sqlite3.connect(delivery)) as pack, pack:
                # Country comes from the approved row even when a restaurant has no barcode.
                pack.execute("update food set market_code=? where market_code is null", (market,))
                _index_mobile_barcode_representations(pack)
                pack.executemany("insert into catalog_metadata values(?,?)", metadata.items())
                if barcode_contributions:
                    pack.execute("""create table barcode_contribution(
                        bil_food_id text primary key references food(bil_food_id))""")
                    pack.executemany("""insert into barcode_contribution
                        select bil_food_id from food where bil_food_id=?""", barcode_contributions)
            snapshot = delivery
        with closing(sqlite3.connect(snapshot)) as check:
            if check.execute("pragma integrity_check").fetchone()[0] != "ok" or check.execute("pragma foreign_key_check").fetchone():
                raise ValueError("canonical snapshot failed integrity verification")
        # Same-volume hard-link creation publishes atomically and refuses to replace an existing snapshot.
        os.link(snapshot, output)
    return {"approved_rows": len(assessments), "mobile_rows": delivered, "sha256": sha256_file(output)}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--queue", type=Path, required=True)
    commands = parser.add_subparsers(dest="command", required=True)
    ingest = commands.add_parser("stage")
    ingest.add_argument("csv", type=Path)
    ingest.add_argument("--kind", choices=KINDS, required=True)
    ingest.add_argument("--supplier", required=True)
    ingest.add_argument("--license", default="")
    ingest.add_argument("--rights-file", type=Path)
    commands.add_parser("pending")
    review = commands.add_parser("decide")
    review.add_argument("id", type=int)
    review.add_argument("action", choices=("approve", "reject", "withdraw"))
    review.add_argument("--reviewer", required=True)
    review.add_argument("--reason", required=True)
    export = commands.add_parser("export")
    export.add_argument("--output", type=Path, required=True)
    export.add_argument("--supplier", required=True)
    export.add_argument("--market", required=True)
    export.add_argument("--rights-sha256", required=True)
    export.add_argument("--mobile", action="store_true", help="emit a market-scoped mobile FTS5 pack")
    args = parser.parse_args()
    if args.command != "stage" and not args.queue.is_file():
        parser.error("supply an existing partner review queue")
    with closing(sqlite3.connect(args.queue)) as db:
        db.row_factory = sqlite3.Row
        db.execute("pragma foreign_keys=on")
        db.executescript(QUEUE_SCHEMA)
        if args.command == "stage":
            result = stage(db, args.csv, args.kind, args.supplier, args.license, args.rights_file)
        elif args.command == "decide":
            decide(db, args.id, args.action, args.reviewer, args.reason)
            result = {"reviewed": args.id, "action": args.action}
        elif args.command == "export":
            result = export_master(db, args.output, args.supplier, args.market, args.rights_sha256, mobile=args.mobile)
        else:
            rows = db.execute("""select s.id,b.supplier,b.kind,b.license,b.rights_sha256,s.market,s.evidence from
                              partner_submission s join partner_batch b using(batch_id) where s.status='pending' order by s.id""")
            result = [dict(row) for row in rows]
        print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
