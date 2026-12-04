"""Exercise the real source-lock guards without launching native tooling."""
import ast
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
from types import SimpleNamespace
import unittest


ROOT = Path(__file__).resolve().parents[2]
HELPER = ROOT / ".github/scripts/bil_android_direct_vm_attach.py"
# The checked-in lock is accepted only if it matches the reviewed 39cfc404 raw bytes.
APPROVED_LOCK = ROOT / "pubspec.lock"
APPROVED_LOCK_SHA256 = "d12853e463b77f6644568d0c6502131c36f50276b08fee5cf61d41856384ec88"
GUARD_CODES = {
    "EXACT_SOURCE_AND_PUB_LOCK_REQUIRED",
    "SOURCE_PUB_LOCK_CHANGED_DURING_COMMAND",
    "SOURCE_PUB_LOCK_CHANGED_DURING_BUILD",
    "SOURCE_PUB_LOCK_CHANGED_DURING_DRIVER",
}


class ExactAndroidSourceLockTests(unittest.TestCase):
    def setUp(self):
        tree = ast.parse(HELPER.read_text(encoding="utf-8"))
        pins = [node for node in tree.body if isinstance(node, ast.Assign)
                and any(isinstance(target, ast.Name) and target.id == "PUB_LOCK" for target in node.targets)]
        self.assertEqual(len(pins), 1)
        self.pin = ast.literal_eval(pins[0].value)
        self.assertEqual(self.pin, APPROVED_LOCK_SHA256)
        self.lock = APPROVED_LOCK.read_bytes()
        self.assertEqual(hashlib.sha256(self.lock).hexdigest(), APPROVED_LOCK_SHA256)
        self.guards = {}
        for node in ast.walk(tree):
            if (isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == "need"
                    and len(node.args) == 2 and isinstance(node.args[1], ast.Constant)
                    and node.args[1].value in GUARD_CODES):
                code = node.args[1].value
                self.assertNotIn(code, self.guards)
                self.guards[code] = compile(ast.Expression(body=node), str(HELPER), "eval")
        self.assertEqual(set(self.guards), GUARD_CODES)
        # Compile the helper's actual predicate/need body, not a rewritten gate.
        need = next(node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name == "need")
        namespace = {}
        exec(compile(ast.Module(body=[need], type_ignores=[]), str(HELPER), "exec"), namespace)
        self.need = namespace["need"]
        self.temporary = tempfile.TemporaryDirectory(prefix="bil-native-lock-pure-")
        self.addCleanup(self.temporary.cleanup)
        self.fixture_root = Path(self.temporary.name)
        self.fixture_lock = self.fixture_root / "pubspec.lock"
        self.fixture_lock.write_bytes(self.lock)

    def execute(self, code, *, head="a" * 40):
        return eval(self.guards[code], {
            "need": self.need, "root": self.fixture_root, "PUB_LOCK": self.pin,
            "hashlib": hashlib, "head": head,
            "source_head": "a" * 40,
        })

    def test_all_four_real_guards_accept_the_exact_approved_lock(self):
        for code in sorted(GUARD_CODES):
            with self.subTest(guard=code):
                self.execute(code)

    def test_all_four_real_guards_reject_changed_lock_bytes(self):
        self.fixture_lock.write_bytes(self.lock + b"\n# unreviewed raw-lock change\n")
        for code in sorted(GUARD_CODES):
            with self.subTest(guard=code), self.assertRaisesRegex(ValueError, "^" + code + "$"):
                self.execute(code)

    def test_correct_lock_does_not_waive_exact_source_head(self):
        with self.assertRaisesRegex(ValueError, "^EXACT_SOURCE_AND_PUB_LOCK_REQUIRED$"):
            self.execute("EXACT_SOURCE_AND_PUB_LOCK_REQUIRED", head="b" * 40)

    def test_missing_lock_is_not_accepted(self):
        self.fixture_lock.unlink()
        for code in sorted(GUARD_CODES):
            with self.subTest(guard=code), self.assertRaises(FileNotFoundError):
                self.execute(code)


class ExactAndroidControllerProvenanceTests(unittest.TestCase):
    source = "a" * 40
    controller = "b" * 40
    tree = "c" * 40
    repository = "bilhealth-admin/Body-Intelligence"
    workflow = ".github/workflows/bil_codeql_security_extended.yml"
    ref = "refs/heads/codex/bil-native-controller-fixture"

    def setUp(self):
        self.env = {
            "GITHUB_ACTIONS": "true",
            "GITHUB_REPOSITORY": self.repository,
            "GITHUB_JOB": "android-native-only",
            "GITHUB_WORKFLOW_REF": f"{self.repository}/{self.workflow}@{self.ref}",
            "GITHUB_EVENT_NAME": "workflow_dispatch",
            "GITHUB_REF": self.ref,
            "GITHUB_SHA": self.controller,
            "GITHUB_WORKFLOW_SHA": self.controller,
        }
        self.parents = [self.source]
        self.mode = "100644"
        self.paths = [self.workflow]
        self.commands = []
        tree = ast.parse(HELPER.read_text(encoding="utf-8"))
        names = {"need", "raw_commit_parents", "require_source_caller"}
        functions = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name in names]
        self.assertEqual({n.name for n in functions}, names)
        namespace = {
            "os": SimpleNamespace(environ=self.env),
            "re": re,
            "subprocess": SimpleNamespace(check_output=self.git),
            "REPOSITORY": self.repository,
            "WORKFLOW": self.workflow,
        }
        exec(compile(ast.Module(body=functions, type_ignores=[]), str(HELPER), "exec"), namespace)
        self.require_source_caller = namespace["require_source_caller"]

    def git(self, args, *, text, timeout):
        self.assertTrue(text)
        self.assertGreater(timeout, 0)
        self.commands.append(args)
        if args == ["git", "rev-parse", "HEAD"]:
            return self.source + "\n"
        if args == ["git", "rev-parse", self.controller + "^{tree}"]:
            return self.tree + "\n"
        if args == ["git", "cat-file", "-p", self.controller]:
            return f"tree {self.tree}\n" + "".join(f"parent {p}\n" for p in self.parents) + "\nmessage\n"
        self.assertEqual(args, ["git", "diff-tree", "--no-commit-id", "--no-renames",
                                "--no-abbrev", "--raw", "-r", self.source, self.controller])
        return "\n".join(f":100644 {self.mode} {'1' * 40} {'2' * 40} M\t{p}" for p in self.paths)

    def test_original_same_commit_path_needs_no_controller_fetch(self):
        self.env["GITHUB_SHA"] = self.source
        self.env["GITHUB_EVENT_NAME"] = "push"
        self.assertEqual(self.require_source_caller(), self.source)
        self.assertEqual(self.commands, [["git", "rev-parse", "HEAD"]])

    def test_manual_authenticated_one_file_controller_retains_source_identity(self):
        self.assertEqual(self.require_source_caller(), self.source)
        self.assertEqual(len(self.commands), 4)

    def test_untrusted_or_non_manual_split_event_is_rejected(self):
        for event, workflow_sha in (("push", self.controller), ("workflow_dispatch", self.source)):
            with self.subTest(event=event, workflow_sha=workflow_sha):
                self.env.update(GITHUB_EVENT_NAME=event, GITHUB_WORKFLOW_SHA=workflow_sha)
                with self.assertRaisesRegex(ValueError, "^EXACT_MANUAL_CONTROLLER_EVENT_REQUIRED$"):
                    self.require_source_caller()

    def test_wrong_or_additional_parent_is_rejected(self):
        for parents in (["d" * 40], [self.source, "d" * 40], []):
            with self.subTest(parents=parents):
                self.parents = parents
                with self.assertRaisesRegex(ValueError, "^EXACT_CONTROLLER_SOLE_SOURCE_PARENT_REQUIRED$"):
                    self.require_source_caller()

    def test_no_change_additional_path_or_changed_mode_is_rejected(self):
        for paths, mode in (([], "100644"), (["lib/main.dart"], "100644"),
                            ([self.workflow, "lib/main.dart"], "100644"),
                            ([self.workflow], "100755")):
            with self.subTest(paths=paths, mode=mode):
                self.paths, self.mode = paths, mode
                with self.assertRaisesRegex(ValueError, "^EXACT_CONTROLLER_ONLY_WORKFLOW_DELTA_REQUIRED$"):
                    self.require_source_caller()


if __name__ == "__main__":
    unittest.main()
