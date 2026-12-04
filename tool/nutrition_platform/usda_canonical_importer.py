from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import math
import sqlite3
import zipfile
from datetime import datetime, timezone
from pathlib import Path

from tool.nutrition_platform.canonical_model import (
    SCHEMA_SQL,
    stable_bil_food_id,
)
from tool.nutrition_platform.quality_engine import QUALITY_SCHEMA_SQL, QualityPolicy

VERSION = "bil-usda-canonical-v1"
DATASETS = {
    "foundation": ("USDA_FOUNDATION", "foundation_food"),
    "legacy": ("USDA_SR_LEGACY", "sr_legacy_food"),
    "branded": ("USDA_BRANDED", "branded_food"),
}
REQUIRED_COLUMNS = {
    "food.csv": {"fdc_id", "data_type", "description"},
    "nutrient.csv": {"id", "name", "unit_name"},
    "food_nutrient.csv": {"fdc_id", "nutrient_id", "amount"},
}
BRANDED_COLUMNS = {"fdc_id", "gtin_upc", "serving_size", "serving_size_unit"}
PORTION_COLUMNS = {"fdc_id", "amount", "gram_weight"}


def now() -> str:
    return datetime.now(timezone.utc).isoformat()


def member(archive: zipfile.ZipFile, basename: str) -> str | None:
    matches = [
        name for name in archive.namelist()
        if name.rsplit("/", 1)[-1].lower() == basename
    ]
    if len(matches) > 1:
        raise ValueError(f"USDA archive has multiple copies of {basename}")
    return matches[0] if matches else None


def validate_members(archive: zipfile.ZipFile, dataset: str) -> tuple[str, ...]:
    required = dict(REQUIRED_COLUMNS)
    if dataset == "branded":
        required["branded_food.csv"] = BRANDED_COLUMNS
    columns_by_file = dict(required)
    if member(archive, "food_portion.csv") is not None:
        columns_by_file["food_portion.csv"] = PORTION_COLUMNS

    for basename, columns in columns_by_file.items():
        name = member(archive, basename)
        if name is None:
            raise ValueError(f"USDA archive is missing required {basename}")
        with archive.open(name) as raw, io.TextIOWrapper(raw, encoding="utf-8-sig", newline="") as text:
            reader = csv.DictReader(text)
            header = reader.fieldnames or []
            if len(set(header)) != len(header) or not columns.issubset(header):
                raise ValueError(f"USDA archive has invalid columns for {basename}")
            if basename in required and next(reader, None) is None:
                raise ValueError(f"USDA archive has no data rows in {basename}")
    return tuple(columns_by_file)


def rows(archive: zipfile.ZipFile, basename: str):
    selected = member(archive, basename)
    if selected is None:
        return
    with archive.open(selected) as raw, io.TextIOWrapper(raw, encoding="utf-8-sig", newline="") as text:
        yield from csv.DictReader(text)


def clean(value: str | None) -> str | None:
    value = " ".join((value or "").replace("\x00", " ").split())
    return value or None


def is_catalog_food(row: dict[str, str], dataset: str) -> bool:
    data_type = "_".join((row.get("data_type") or "").lower().split())
    return data_type == DATASETS[dataset][1] or data_type == dataset


def number(value: str | None) -> float | None:
    try:
        parsed = float(value or "")
        return parsed if math.isfinite(parsed) and parsed >= 0 else None
    except ValueError:
        return None


def payload_hash(row: dict[str, str]) -> str:
    payload = json.dumps(row, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def file_hash(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        while chunk := source.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


class Importer:
    def __init__(self, database: Path, batch_size: int) -> None:
        database.parent.mkdir(parents=True, exist_ok=True)
        self.database = database
        self.batch_size = batch_size
        self.conn = sqlite3.connect(database)
        self.conn.execute("PRAGMA foreign_keys=ON")
        self.conn.execute("PRAGMA journal_mode=WAL")
        self.conn.execute("PRAGMA synchronous=NORMAL")
        self.conn.executescript(SCHEMA_SQL)
        self.conn.executescript(QUALITY_SCHEMA_SQL)
        policy = QualityPolicy()
        self.conn.execute(
            "INSERT OR REPLACE INTO quality_policy VALUES(?,?,?)",
            (policy.version, json.dumps(policy.__dict__, default=dict, sort_keys=True), now()),
        )
        self.conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS usda_import_state(
              dataset TEXT NOT NULL, member TEXT NOT NULL, source_sha256 TEXT NOT NULL,
              last_row INTEGER NOT NULL DEFAULT 0, completed INTEGER NOT NULL DEFAULT 0,
              updated_at TEXT NOT NULL, PRIMARY KEY(dataset,member)
            );
            CREATE TABLE IF NOT EXISTS usda_import_archive(
              dataset TEXT PRIMARY KEY, source_sha256 TEXT NOT NULL, release TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_source_external
              ON source_record(source_system,external_id);
            CREATE UNIQUE INDEX IF NOT EXISTS idx_nutrient_evidence_source
              ON nutrient_evidence(source_record_id,bil_nutrient_id,basis);
            CREATE INDEX IF NOT EXISTS idx_import_portion_source
              ON portion(source_record_id);
            CREATE INDEX IF NOT EXISTS idx_import_name_source
              ON food_name(source_record_id);
            """
        )
        self.conn.commit()

    def close(self) -> None:
        try:
            self.conn.execute("PRAGMA wal_checkpoint(TRUNCATE)").fetchall()
        finally:
            self.conn.close()

    def checkpoint(self, dataset: str, name: str, digest: str) -> tuple[int, bool]:
        found = self.conn.execute(
            "SELECT source_sha256,last_row,completed FROM usda_import_state WHERE dataset=? AND member=?",
            (dataset, name),
        ).fetchone()
        if found and found[0] != digest:
            raise RuntimeError(f"source changed for {dataset}/{name}; use a new database")
        return (int(found[1]), bool(found[2])) if found else (0, False)

    def progress(self, dataset: str, name: str, digest: str, row: int, completed: bool = False) -> None:
        self.conn.execute(
            """INSERT INTO usda_import_state VALUES(?,?,?,?,?,?)
               ON CONFLICT(dataset,member) DO UPDATE SET
               last_row=MAX(last_row,excluded.last_row),
               completed=MAX(completed,excluded.completed),updated_at=excluded.updated_at""",
            (dataset, name, digest, row, int(completed), now()),
        )
        self.conn.commit()

    def import_archive(
        self,
        path: Path,
        dataset: str,
        release: str,
        *,
        expected_sha256: str | None = None,
        expected_size: int | None = None,
    ) -> None:
        source_system, _ = DATASETS[dataset]
        if expected_size is not None and path.stat().st_size != expected_size:
            raise ValueError(f"USDA archive size differs from the manifest: {path.name}")
        digest = file_hash(path)
        if expected_sha256 is not None and digest != expected_sha256.lower():
            raise ValueError(f"USDA archive SHA-256 differs from the manifest: {path.name}")
        with zipfile.ZipFile(path) as archive:
            names = validate_members(archive, dataset)
            self.bind_archive(archive, dataset, release, digest, names)
            with self.conn:
                self.import_foods(archive, dataset, source_system, release, digest)
                if dataset == "branded":
                    self.import_branded(archive, dataset, source_system, digest)
                self.import_nutrient_definitions(archive, dataset, source_system, digest)
                self.import_nutrients(archive, dataset, source_system, digest)
                if "food_portion.csv" in names:
                    self.import_portions(archive, dataset, source_system, digest)
                self.assess(source_system)

    def bind_archive(self, archive, dataset, release, digest, names) -> None:
        with self.conn:
            created = self.conn.execute(
                "INSERT OR IGNORE INTO usda_import_archive VALUES(?,?,?)",
                (dataset, digest, release),
            ).rowcount > 0
            pinned = self.conn.execute(
                "SELECT source_sha256,release FROM usda_import_archive WHERE dataset=?",
                (dataset,),
            ).fetchone()
            if pinned != (digest, release):
                raise RuntimeError(f"source or release changed for {dataset}; use a new database")
            for name in names:
                self.checkpoint(dataset, name, digest)
            if created and dataset == "foundation" and self.checkpoint(dataset, "food.csv", digest)[0]:
                self.check_legacy_foundation_rows(archive)

    def check_legacy_foundation_rows(self, archive) -> None:
        eligible = {
            row["fdc_id"].strip()
            for row in rows(archive, "food.csv")
            if is_catalog_food(row, "foundation")
        }
        existing = self.conn.execute(
            "SELECT external_id FROM source_record WHERE source_system='USDA_FOUNDATION'",
        )
        if any(external not in eligible for (external,) in existing):
            raise RuntimeError("legacy master contains analytical sample rows; use a new database")

    def each(self, archive, basename, dataset, digest):
        start, complete = self.checkpoint(dataset, basename, digest)
        if complete:
            return
        seen = start
        for index, row in enumerate(rows(archive, basename) or (), start=1):
            if index <= start:
                continue
            yield index, row
            seen = index
            # Commit a batch's rows and its resume position in one transaction.
            if index % self.batch_size == 0:
                self.progress(dataset, basename, digest, index)
        self.progress(dataset, basename, digest, seen, True)

    def import_foods(self, archive, dataset, system, release, digest):
        timestamp = now()
        for _, row in self.each(archive, "food.csv", dataset, digest) or ():
            external = row.get("fdc_id", "").strip()
            name = clean(row.get("description"))
            if not external or not name or not is_catalog_food(row, dataset):
                continue
            kind = "branded" if dataset == "branded" else "generic"
            bil_id = stable_bil_food_id(f"{system}:{external}")
            self.conn.execute(
                "INSERT OR IGNORE INTO canonical_food VALUES(?,?,?,?,?,?,?,?)",
                (bil_id, kind, name, None, "active", None, timestamp, timestamp),
            )
            self.conn.execute(
                """INSERT OR IGNORE INTO source_record(
                   source_system,source_version,external_id,bil_food_id,source_payload_hash,
                   source_modified_at,imported_at,record_status) VALUES(?,?,?,?,?,?,?, 'active')""",
                (system, release, external, bil_id, payload_hash(row), row.get("publication_date"), timestamp),
            )
            source_id = self.conn.execute(
                "SELECT source_record_id FROM source_record WHERE source_system=? AND source_version=? AND external_id=?",
                (system, release, external),
            ).fetchone()[0]
            self.conn.execute(
                """INSERT INTO food_name(
                     bil_food_id,language,name,normalized_name,name_type,source_record_id,confidence
                   )
                   SELECT :food,'en',:name,:normalized,'source',:source,0.98
                   WHERE NOT EXISTS (
                     SELECT 1 FROM food_name
                     WHERE source_record_id=:source AND language='en'
                       AND name_type='source' AND name=:name
                   )""",
                {"food": bil_id, "name": name, "normalized": name.casefold(), "source": source_id},
            )

    def import_branded(self, archive, dataset, system, digest):
        for _, row in self.each(archive, "branded_food.csv", dataset, digest) or ():
            external = row.get("fdc_id", "").strip()
            found = self.conn.execute(
                "SELECT source_record_id,bil_food_id FROM source_record WHERE source_system=? AND external_id=?",
                (system, external),
            ).fetchone()
            if not found:
                continue
            source_id, bil_id = found
            gtin = "".join(c for c in (row.get("gtin_upc") or "") if c.isdigit())
            if gtin:
                self.conn.execute(
                    "INSERT OR IGNORE INTO barcode_claim(normalized_gtin,bil_food_id,source_record_id,claim_status,confidence,market_code) VALUES(?,?,?,'active',0.96,?)",
                    (gtin, bil_id, source_id, clean(row.get("market_country"))),
                )
            serving = number(row.get("serving_size"))
            unit = clean(row.get("serving_size_unit"))
            if serving and unit:
                grams = serving if unit.casefold() in {"g", "gram", "grams"} else None
                self.store_portion(bil_id, source_id, serving, unit, grams, clean(row.get("household_serving_fulltext")), 0.9)

    def import_nutrient_definitions(self, archive, dataset, system, digest):
        timestamp = now()
        for _, row in self.each(archive, "nutrient.csv", dataset, digest) or ():
            external = row.get("id", "").strip()
            name = clean(row.get("name"))
            unit = clean(row.get("unit_name"))
            if not external or not name or not unit:
                continue
            nutrient_id = f"usda:{external}"
            self.conn.execute("INSERT OR IGNORE INTO nutrient_definition VALUES(?,?,?,?,?)", (nutrient_id, name, unit, None, timestamp))
            self.conn.execute("INSERT OR IGNORE INTO nutrient_source_mapping VALUES(?,?,?)", (system, external, nutrient_id))

    def import_nutrients(self, archive, dataset, system, digest):
        timestamp = now()
        for _, row in self.each(archive, "food_nutrient.csv", dataset, digest) or ():
            external = row.get("fdc_id", "").strip()
            nutrient = row.get("nutrient_id", "").strip()
            amount = number(row.get("amount"))
            if not external or not nutrient or amount is None:
                continue
            found = self.conn.execute(
                "SELECT source_record_id,bil_food_id FROM source_record WHERE source_system=? AND external_id=?",
                (system, external),
            ).fetchone()
            if found:
                self.conn.execute(
                    "INSERT OR REPLACE INTO nutrient_evidence(bil_food_id,bil_nutrient_id,amount,basis,source_record_id,derivation_method,confidence,is_explicit_zero,created_at) VALUES(?,?,?,'per_100g',?,'USDA FoodData Central',?, ?,?)",
                    (found[1], f"usda:{nutrient}", amount, found[0], 0.98 if dataset != "branded" else 0.86, int(amount == 0), timestamp),
                )

    def import_portions(self, archive, dataset, system, digest):
        for _, row in self.each(archive, "food_portion.csv", dataset, digest) or ():
            external = row.get("fdc_id", "").strip()
            amount = number(row.get("amount"))
            grams = number(row.get("gram_weight"))
            found = self.conn.execute(
                "SELECT source_record_id,bil_food_id FROM source_record WHERE source_system=? AND external_id=?",
                (system, external),
            ).fetchone()
            if found and amount and grams:
                self.store_portion(
                    found[1], found[0], amount, row.get("measure_unit_id") or "portion",
                    grams, clean(row.get("portion_description") or row.get("modifier")), 0.96,
                )

    def store_portion(self, food, source, amount, unit, grams, label, confidence) -> None:
        self.conn.execute(
            """INSERT INTO portion(
                 bil_food_id,amount,unit_code,gram_weight,description_en,source_record_id,confidence
               )
               SELECT :food,:amount,:unit,:grams,:label,:source,:confidence
               WHERE NOT EXISTS (
                 SELECT 1 FROM portion WHERE source_record_id=:source AND amount=:amount
                   AND unit_code=:unit AND gram_weight IS :grams AND description_en IS :label
               )""",
            {
                "food": food, "source": source, "amount": amount, "unit": unit,
                "grams": grams, "label": label, "confidence": confidence,
            },
        )

    def assess(self, system: str):
        policy = QualityPolicy()
        timestamp = now()
        authority = {"USDA_FOUNDATION": 100, "USDA_SR_LEGACY": 92, "USDA_BRANDED": 78}[system]
        self.conn.execute(
            """INSERT OR REPLACE INTO source_normalization(
               source_record_id,normalized_name,normalized_name_key,normalized_brand,
               normalized_brand_key,normalized_barcode,barcode_status,warnings_json,
               policy_version,normalized_at)
               SELECT sr.source_record_id,cf.canonical_name_en,lower(cf.canonical_name_en),NULL,NULL,
                      MIN(bc.normalized_gtin),
                      CASE WHEN COUNT(bc.barcode_claim_id)>0 THEN 'valid' ELSE 'missing' END,
                      '[]',?,?
               FROM source_record sr
               JOIN canonical_food cf ON cf.bil_food_id=sr.bil_food_id
               LEFT JOIN barcode_claim bc ON bc.bil_food_id=sr.bil_food_id AND bc.claim_status='active'
               WHERE sr.source_system=?
               GROUP BY sr.source_record_id""",
            (policy.version, timestamp, system),
        )
        self.conn.execute(
            """WITH facts AS (
                 SELECT sr.source_record_id,
                        COUNT(DISTINCT ne.bil_nutrient_id) AS nutrient_count,
                        CASE WHEN COUNT(DISTINCT bc.barcode_claim_id)>0 THEN 100.0 ELSE 55.0 END AS barcode_score
                 FROM source_record sr
                 LEFT JOIN nutrient_evidence ne ON ne.bil_food_id=sr.bil_food_id
                 LEFT JOIN barcode_claim bc ON bc.bil_food_id=sr.bil_food_id AND bc.claim_status='active'
                 WHERE sr.source_system=?
                 GROUP BY sr.source_record_id
               ), scored AS (
                 SELECT source_record_id,nutrient_count,
                        MIN(100.0, ? * 0.18 + 45.9 + barcode_score * 0.08 +
                            MIN(100.0, nutrient_count * 12.5) * 0.22) AS score
                 FROM facts
               )
               INSERT OR REPLACE INTO quality_assessment(
                 source_record_id,overall_score,components_json,validation_status,
                 delivery_eligibility,rejection_reasons_json,policy_version,assessed_at)
               SELECT source_record_id,ROUND(score,2),'{}',
                      CASE WHEN nutrient_count>0 AND score>=? THEN 'accepted' ELSE 'quarantined' END,
                      CASE WHEN nutrient_count>0 AND score>=? THEN 'mobile_candidate' ELSE 'master_only' END,
                      CASE WHEN nutrient_count=0 THEN '[\"all_key_macronutrients_missing\"]' ELSE '[]' END,
                      ?,?
               FROM scored""",
            (system, authority, policy.accepted_threshold, policy.accepted_threshold, policy.version, timestamp),
        )
        self.conn.commit()


def main() -> int:
    parser = argparse.ArgumentParser(description="Stream USDA CSV archives into the BIL canonical database")
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--database", required=True, type=Path)
    parser.add_argument("--batch-size", type=int, default=5000)
    parser.add_argument(
        "--datasets",
        default="foundation,legacy,branded",
        help="Comma-separated datasets to import",
    )
    args = parser.parse_args()
    manifest = json.loads(args.manifest.read_text(encoding="utf-8-sig"))
    selected = {value.strip() for value in args.datasets.split(",") if value.strip()}
    unknown = selected.difference(DATASETS)
    if unknown:
        parser.error(f"unsupported datasets: {', '.join(sorted(unknown))}")
    importer = Importer(args.database, args.batch_size)
    try:
        for source in manifest["sources"]:
            dataset = source["dataset"]
            if dataset not in selected:
                continue
            archive = args.manifest.parent / source["file"]
            importer.import_archive(
                archive, dataset, source["release"],
                expected_sha256=source.get("sha256"),
                expected_size=source.get("size_bytes"),
            )
        importer.conn.execute("INSERT OR REPLACE INTO schema_metadata VALUES('usda_importer_version',?)", (VERSION,))
        importer.conn.commit()
    finally:
        importer.close()
    print(f"Canonical USDA database ready: {args.database}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
