import csv
import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path

from .partner_importer import COLUMNS, QUEUE_SCHEMA, decide, export_master, stage


class PartnerImporterTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.queue = sqlite3.connect(self.root / "queue.sqlite")
        self.addCleanup(self.queue.close)
        self.queue.row_factory = sqlite3.Row
        self.queue.execute("pragma foreign_keys=on")
        self.queue.executescript(QUEUE_SCHEMA)
        self.permission = self.root / "grant.txt"
        self.permission.write_text("Synthetic QA-only permission", encoding="utf-8")
        self.base = dict(source_id="A", name="Fixture meal", market="JO", barcode="", basis_grams="150",
                         kcal="300", protein_g="15", carbs_g="30", fat_g="10", name_ar="وجبة تجريبية")

    def feed(self, *rows, kind="restaurant", supplier="fixture", licensed=True):
        path = self.root / "feed.csv"
        headers = COLUMNS | {key for row in rows for key in row}
        with path.open("w", encoding="utf-8-sig", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=sorted(headers))
            writer.writeheader()
            writer.writerows(rows)
        return stage(self.queue, path, kind, supplier, "fixture-qa" if licensed else "",
                     self.permission if licensed else None)

    def review(self, identifier, action="approve"):
        decide(self.queue, identifier, action, "QA operator", "Synthetic review of rights, identity and weight")

    def export(self, name, grant, market="JO"):
        path = self.root / (name + ".sqlite")
        result = export_master(self.queue, path, "fixture", market, grant["rights_sha256"])
        return path, result

    def test_explicit_approval_projects_scoped_provenance_and_existing_mobile_search(self):
        grant = self.feed(self.base, self.base | {"source_id":"B", "market":"EG"})
        self.assertEqual(self.feed(self.base, self.base | {"source_id":"B", "market":"EG"}), grant)
        self.assertEqual(self.queue.execute("select count(*) from partner_submission").fetchone()[0], 2)
        _, pending = self.export("pending", grant)
        self.assertEqual(pending["approved_rows"], 0)
        self.review(1)
        self.review(2)
        master, approved = self.export("approved", grant)
        self.assertEqual(approved["approved_rows"], 1)
        with closing(sqlite3.connect(master)) as db:
            row = db.execute("select supplier,market,license,rights_sha256 from partner_provenance").fetchone()
            self.assertEqual(row, ("fixture", "JO", "fixture-qa", grant["rights_sha256"]))
            self.assertEqual(db.execute("select external_id,source_version from source_record").fetchone(),
                             ("A", grant["csv_sha256"]))
            confidences = {row[0] for row in db.execute("select confidence from nutrient_evidence")}
            policy_score = db.execute("select overall_score from quality_assessment").fetchone()[0]
            self.assertEqual(confidences, {policy_score / 100})
        mobile = self.root / "mobile.sqlite"
        built = export_master(self.queue, mobile, "fixture", "JO", grant["rights_sha256"], mobile=True)
        self.assertEqual(built["mobile_rows"], 1)
        with closing(sqlite3.connect(mobile)) as db:
            self.assertEqual(db.execute("select market_code from food").fetchone()[0], "JO")
            self.assertEqual(db.execute("select value from catalog_metadata where key='partner_rights_sha256'").fetchone()[0], grant["rights_sha256"])
            self.assertEqual(db.execute("select count(*) from food_fts where food_fts match 'تجريبية'").fetchone()[0], 1)
            self.assertAlmostEqual(db.execute("select amount from nutrient where bil_nutrient_id='energy' and basis='per_100g'").fetchone()[0], 200)
            self.assertEqual(db.execute("select amount,gram_weight from portion").fetchone(), (150,150))
        self.review(1, "withdraw")
        _, later = self.export("after-withdrawal", grant)
        self.assertEqual(later["approved_rows"], 0)
        self.assertEqual(self.export("egypt", grant, "EG")[1]["approved_rows"], 1)
        with self.assertRaises(FileExistsError):
            self.export("approved", grant)

    def test_reviewed_serving_preserves_source_labels_and_independent_nutrient_basis(self):
        label = {"serving_grams": "72.5", "serving_label_en": "½ loaf", "serving_label_ar": "نصف رغيف"}
        grant = self.feed(
            self.base | label,
            self.base | {"source_id": "B", "serving_grams": "24", "serving_label_ar": "ملعقة"},
            self.base | {"source_id": "C"},
            kind="published_study",
        )
        _, pending = self.export("servings-pending", grant)
        self.assertEqual(pending["approved_rows"], 0)
        for identifier in (1, 2, 3):
            self.review(identifier)
        master, approved = self.export("servings-master", grant)
        self.assertEqual(approved["approved_rows"], 3)
        with closing(sqlite3.connect(master)) as db:
            self.assertEqual(db.execute("""
                select distinct f.food_kind,s.source_system,n.derivation_method
                from canonical_food f join source_record s using(bil_food_id)
                join nutrient_evidence n using(source_record_id)
            """).fetchall(), [
                ("prepared", "PUBLISHED_STUDY", "published composition normalized by source reference mass"),
            ])
            rows = db.execute("""
                select s.external_id,p.amount,p.unit_code,p.gram_weight,p.description_en,p.description_ar
                from portion p join source_record s on s.source_record_id=p.source_record_id
                order by s.external_id,p.portion_id
            """).fetchall()
            self.assertEqual(rows, [
                ("A", 150, "g", 150, None, None),
                ("A", 1, "serving", 72.5, "½ loaf", "نصف رغيف"),
                ("B", 150, "g", 150, None, None),
                ("B", 1, "serving", 24, None, "ملعقة"),
                ("C", 150, "g", 150, None, None),
            ])
        mobile = self.root / "servings-mobile.sqlite"
        built = export_master(self.queue, mobile, "fixture", "JO", grant["rights_sha256"], mobile=True)
        self.assertEqual(built["mobile_rows"], 3)
        with closing(sqlite3.connect(mobile)) as db:
            rows = db.execute("""
                select p.amount,p.gram_weight,p.description_en,p.description_ar,n.amount,n.basis
                from portion p join nutrient n using(bil_food_id)
                where p.unit_code='serving' and n.bil_nutrient_id='energy' order by p.gram_weight
            """).fetchall()
            self.assertEqual(rows, [
                (1, 24, None, "ملعقة", 200, "per_100g"),
                (1, 72.5, "½ loaf", "نصف رغيف", 200, "per_100g"),
            ])
            self.assertEqual(db.execute(
                "select value from catalog_metadata where key='partner_scope'"
            ).fetchone(), ("isolated_qa",))

    def test_mobile_keeps_contribution_provenance_per_delivered_food(self):
        grant = self.feed(
            self.base | {"barcode": "4006381333931"}, kind="manufacturer",
        )
        self.feed(
            self.base | {"source_id": "B", "barcode": "6253342503850"},
            kind="barcode_contribution",
        )
        self.review(1)
        self.review(2)
        delivered = self.root / "mixed-mobile.sqlite"
        result = export_master(self.queue, delivered, "fixture", "JO", grant["rights_sha256"], mobile=True)
        self.assertEqual(result["mobile_rows"], 2)
        with closing(sqlite3.connect(delivered)) as db:
            self.assertEqual(db.execute("""
                select b.normalized_gtin from barcode_contribution c
                join barcode b using (bil_food_id)
                order by length(b.normalized_gtin)
            """).fetchall(), [("6253342503850",), ("06253342503850",)])
            self.assertEqual(db.execute("pragma foreign_key_check").fetchall(), [])

    def test_serving_requires_both_label_and_positive_measured_weight(self):
        for raw in (
            {"serving_grams": "50"},
            {"serving_label_en": "Piece"},
            {"serving_grams": "0", "serving_label_en": "Piece"},
            {"serving_grams": "-3", "serving_label_en": "Piece"},
            {"serving_grams": "NaN", "serving_label_en": "Piece"},
            {"serving_grams": "Infinity", "serving_label_en": "Piece"},
        ):
            with self.subTest(raw=raw):
                with self.assertRaisesRegex(ValueError, "serving"):
                    self.feed(self.base, self.base | {"source_id": "B"} | raw)
                self.assertEqual(self.queue.execute("select count(*) from partner_batch").fetchone()[0], 0)
                self.assertEqual(self.queue.execute("select count(*) from partner_submission").fetchone()[0], 0)

    def test_unlicensed_and_invalid_rows_never_escape_staging(self):
        self.feed(self.base, licensed=False)
        with self.assertRaisesRegex(ValueError, "permission"):
            self.review(1)
        self.review(1, "reject")
        self.assertEqual(self.queue.execute("select status from partner_submission").fetchone()[0], "rejected")
        with self.assertRaisesRegex(ValueError, "gram-based"):
            self.feed(self.base | {"source_id":"yes"}, self.base | {"source_id":"bad","basis_grams":"0"})
        self.assertEqual(self.queue.execute("select count(*) from partner_batch").fetchone()[0], 1)
        self.assertEqual(self.queue.execute("select count(*) from partner_submission").fetchone()[0], 1)
        with self.assertRaisesRegex(ValueError, "GTIN"):
            self.feed(self.base, kind="barcode_contribution")
        with self.assertRaisesRegex(ValueError, "invalid GTIN"):
            self.feed(self.base | {"barcode":"4006381333932"}, kind="manufacturer")
        with self.assertRaisesRegex(ValueError, "studies cannot claim a GTIN"):
            self.feed(self.base | {"barcode":"4006381333931"}, kind="published_study")

    def test_gtin_collision_revision_rollback_and_market_readback(self):
        grant = self.feed(self.base | {"barcode":"4006381333931"}, kind="manufacturer")
        self.review(1)
        self.feed(self.base | {"barcode":"04006381333931","source_id":"B"}, kind="barcode_contribution", supplier="other")
        with self.assertRaises(sqlite3.IntegrityError):
            self.review(2)
        self.assertEqual([r[0] for r in self.queue.execute("select status from partner_submission order by id")],
                         ["approved","pending"])
        self.feed(self.base | {"barcode":"4006381333931","name":"Stale pending"}, kind="manufacturer")
        self.feed(self.base | {"barcode":"4006381333931","name":"Approved revision"}, kind="manufacturer")
        self.review(4)
        with self.assertRaisesRegex(ValueError, "newer revision"):
            self.review(3)
        master, result = self.export("revision", grant)
        self.assertEqual(result["approved_rows"], 1)
        original = "4006381333931"
        padded = "04006381333931"
        with closing(sqlite3.connect(master)) as db:
            self.assertEqual(db.execute("select normalized_gtin from barcode_claim").fetchall(), [(original,)])

        self.feed(self.base | {"barcode": padded, "market": "EG", "name": "Egypt revision"}, kind="manufacturer")
        self.review(5)
        market_ids = {}
        for market, preferred, name in (
            ("JO", original, "Approved revision"),
            ("EG", padded, "Egypt revision"),
        ):
            mobile = self.root / f"{market}.sqlite"
            built = export_master(self.queue, mobile, "fixture", market, grant["rights_sha256"], mobile=True)
            self.assertEqual(built["mobile_rows"], 1)
            with closing(sqlite3.connect(mobile)) as db:
                rows = db.execute(
                    "select normalized_gtin,bil_food_id,market_code from barcode order by confidence desc"
                ).fetchall()
                self.assertEqual(rows[0][0], preferred)
                self.assertEqual({value for value, _, _ in rows}, {original, padded} if market == "JO" else {padded})
                self.assertEqual({country for _, _, country in rows}, {market})
                market_ids[market] = rows[0][1]
                self.assertTrue(all(food_id == market_ids[market] for _, food_id, _ in rows))
                self.assertEqual(db.execute("select name_en from food").fetchall(), [(name,)])
        self.assertNotEqual(market_ids["JO"], market_ids["EG"])

        self.review(4, "withdraw")
        after_withdrawal = self.root / "withdrawn.sqlite"
        built = export_master(self.queue, after_withdrawal, "fixture", "JO", grant["rights_sha256"], mobile=True)
        self.assertEqual(built["mobile_rows"], 0)
        with closing(sqlite3.connect(after_withdrawal)) as db:
            self.assertEqual(db.execute("select count(*) from barcode").fetchone(), (0,))
        self.assertEqual(self.export("egypt-after-jordan-withdrawal", grant, "EG")[1]["approved_rows"], 1)
        with self.assertRaisesRegex(ValueError, "newer revision"):
            self.review(3)


    def test_mobile_pack_indexes_only_valid_known_barcode_representations(self):
        formats = {
            "96385074": ["96385074", "00000096385074"],
            "036000291452": ["036000291452", "0036000291452", "00036000291452"],
            "14006381333938": ["14006381333938"],
        }
        grant = self.feed(
            *(self.base | {"source_id": original, "barcode": original, "name": f"Food {original}"}
              for original in formats),
            kind="manufacturer",
        )
        for identifier in range(1, len(formats) + 1):
            self.review(identifier)
        mobile = self.root / "formats.sqlite"
        self.assertEqual(
            export_master(self.queue, mobile, "fixture", "JO", grant["rights_sha256"], mobile=True)["mobile_rows"],
            len(formats),
        )
        with closing(sqlite3.connect(mobile)) as db:
            for original, representations in formats.items():
                for representation in representations:
                    hits = db.execute(
                        """select f.name_en from barcode b join food f using (bil_food_id)
                           where b.normalized_gtin = ? order by b.confidence desc, b.bil_food_id""",
                        (representation,),
                    ).fetchall()
                    self.assertEqual(hits, [(f"Food {original}",)])
                rows = db.execute(
                    """select b.normalized_gtin from barcode b join food f using (bil_food_id)
                       where f.name_en = ? order by b.confidence desc, b.normalized_gtin""",
                    (f"Food {original}",),
                ).fetchall()
                self.assertEqual(rows[0], (original,))
                self.assertEqual({row[0] for row in rows}, set(representations))


if __name__ == "__main__":
    unittest.main()
