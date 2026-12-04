from __future__ import annotations

import csv
import io
import sqlite3
import tempfile
import unittest
import zipfile
from contextlib import closing
from pathlib import Path
from unittest.mock import patch

from tool.nutrition_platform.usda_canonical_importer import Importer, file_hash


def csv_bytes(fieldnames: list[str], values: list[dict[str, str]]) -> bytes:
    output = io.StringIO(newline="")
    writer = csv.DictWriter(output, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(values)
    return output.getvalue().encode("utf-8")


class UsdaCanonicalImporterTest(unittest.TestCase):
    def test_streams_minimal_foundation_archive_and_resumes(self) -> None:
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as temporary:
            root = Path(temporary)
            archive_path = root / "FoodData_Central_foundation_food_csv_test.zip"
            with zipfile.ZipFile(archive_path, "w") as archive:
                archive.writestr("food.csv", csv_bytes(
                    ["fdc_id", "data_type", "description", "food_category_id", "publication_date"],
                    [
                        {"fdc_id": "123", "data_type": "foundation_food", "description": "Test apple", "food_category_id": "1", "publication_date": "2026-04-30"},
                        {"fdc_id": "124", "data_type": "sub_sample_food", "description": "Analytical sample", "food_category_id": "1", "publication_date": "2026-04-30"},
                    ],
                ))
                archive.writestr("nutrient.csv", csv_bytes(
                    ["id", "name", "unit_name", "nutrient_nbr", "rank"],
                    [{"id": "1003", "name": "Protein", "unit_name": "g", "nutrient_nbr": "203", "rank": "600"}],
                ))
                archive.writestr("food_nutrient.csv", csv_bytes(
                    ["id", "fdc_id", "nutrient_id", "amount", "data_points", "derivation_id", "min", "max", "median", "footnote", "min_year_acquired"],
                    [{"id": "1", "fdc_id": "123", "nutrient_id": "1003", "amount": "0.3", "data_points": "1", "derivation_id": "1", "min": "", "max": "", "median": "", "footnote": "", "min_year_acquired": "2026"}],
                ))
                archive.writestr("food_portion.csv", csv_bytes(
                    ["id", "fdc_id", "seq_num", "amount", "measure_unit_id", "portion_description", "modifier", "gram_weight", "data_points", "footnote", "min_year_acquired"],
                    [{"id": "1", "fdc_id": "123", "seq_num": "1", "amount": "1", "measure_unit_id": "999", "portion_description": "one apple", "modifier": "", "gram_weight": "182", "data_points": "1", "footnote": "", "min_year_acquired": "2026"}],
                ))

            database = root / "master.sqlite"
            importer = Importer(database, batch_size=1)
            try:
                def interrupted_checkpoint(dataset, name, digest, position, completed=False):
                    raise RuntimeError("interrupted before first checkpoint")

                with patch.object(importer, "progress", interrupted_checkpoint):
                    with self.assertRaisesRegex(RuntimeError, "interrupted"):
                        importer.import_archive(archive_path, "foundation", "test-release")
                self.assertEqual(importer.conn.execute("SELECT COUNT(*) FROM canonical_food").fetchone()[0], 0)
                self.assertEqual(importer.conn.execute("SELECT COUNT(*) FROM usda_import_state").fetchone()[0], 0)
                with self.assertRaisesRegex(ValueError, "SHA-256"):
                    importer.import_archive(
                        archive_path, "foundation", "test-release", expected_sha256="0" * 64,
                    )
                with self.assertRaisesRegex(ValueError, "size"):
                    importer.import_archive(
                        archive_path, "foundation", "test-release", expected_size=0,
                    )
                importer.import_archive(
                    archive_path, "foundation", "test-release",
                    expected_sha256=file_hash(archive_path),
                    expected_size=archive_path.stat().st_size,
                )
                # Simulate rows left behind by an older importer that committed
                # writes separately from its checkpoint.
                with importer.conn:
                    importer.conn.execute("DELETE FROM usda_import_archive")
                    importer.conn.execute("UPDATE usda_import_state SET last_row=0,completed=0")
                importer.import_archive(archive_path, "foundation", "test-release")
                importer.import_archive(archive_path, "foundation", "test-release")
                with self.assertRaisesRegex(RuntimeError, "release changed"):
                    importer.import_archive(archive_path, "foundation", "different-release")
            finally:
                importer.close()

            with closing(sqlite3.connect(database)) as conn:
                self.assertEqual(conn.execute("SELECT COUNT(*) FROM canonical_food").fetchone()[0], 1)
                self.assertEqual(conn.execute("SELECT COUNT(*) FROM source_record").fetchone()[0], 1)
                self.assertEqual(conn.execute("SELECT amount FROM nutrient_evidence").fetchone()[0], 0.3)
                self.assertEqual(conn.execute("SELECT gram_weight FROM portion").fetchone()[0], 182)
                self.assertEqual(conn.execute("SELECT COUNT(*) FROM food_name").fetchone()[0], 1)
                self.assertEqual(conn.execute("SELECT COUNT(*) FROM portion").fetchone()[0], 1)
                with conn:
                    conn.execute("DELETE FROM usda_import_archive")
                    conn.execute("UPDATE source_record SET external_id='124'")

            older = Importer(database, batch_size=1)
            try:
                with self.assertRaisesRegex(RuntimeError, "analytical sample rows"):
                    older.import_archive(archive_path, "foundation", "test-release")
                self.assertEqual(older.conn.execute("SELECT external_id FROM source_record").fetchone()[0], "124")
                self.assertEqual(older.conn.execute("SELECT COUNT(*) FROM usda_import_archive").fetchone()[0], 0)
            finally:
                older.close()

    def test_incomplete_distribution_cannot_write_rows_or_checkpoints(self) -> None:
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as temporary:
            root = Path(temporary)
            samples = {
                "missing": None,
                "bad-header": "id,nutrient_id,amount\n1,1003,0.3\n",
                "empty": "fdc_id,nutrient_id,amount\n",
            }
            importer = Importer(root / "master.sqlite", batch_size=1)
            try:
                for label, member_contents in samples.items():
                    with self.subTest(archive=label):
                        source = root / f"{label}.zip"
                        with zipfile.ZipFile(source, "w") as archive:
                            archive.writestr("foundation/food.csv", "fdc_id,data_type,description\n123,foundation_food,Test apple\n")
                            archive.writestr("foundation/nutrient.csv", "id,name,unit_name\n1003,Protein,g\n")
                            if member_contents is not None:
                                archive.writestr("foundation/food_nutrient.csv", member_contents)
                        with self.assertRaisesRegex(ValueError, "food_nutrient.csv"):
                            importer.import_archive(source, "foundation", "test-release")
                        for table in ("canonical_food", "usda_import_state", "usda_import_archive"):
                            self.assertEqual(importer.conn.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0], 0)
            finally:
                importer.close()


if __name__ == "__main__":
    unittest.main()
