"""Regression coverage for frozen version51 source and the reviewed successor."""
import hashlib
from pathlib import Path
import subprocess
import tempfile
import unittest

import bil50_protected_purchase_contract as previous
import bil51_protected_purchase_contract as gate
from bil_purchase_historical_fixture import FIXTURES, historical_bytes

ROOT = Path(__file__).resolve().parents[2]

def version51_bytes(path):
    if path == gate.PRESS:
        return historical_bytes(49, path)
    if path != gate.STORE:
        raise ValueError('Unknown version51 protected path')
    fixture = FIXTURES / 'bil51_dynamic_store_components.dart.blob'
    data = fixture.read_bytes()
    if (fixture.is_symlink() or
            hashlib.sha256(data).hexdigest() != 'bd3f792f6ee8e8edada27d52f2c6653d478fbc11319c8733a007ffb0ffd0aed3'):
        raise ValueError('Frozen version51 purchase fixture changed')
    return data


def source_event(head):
    return dict(GITHUB_REPOSITORY=gate.REPOSITORY, BIL_PURCHASE_EVENT_NAME='push',
                BIL_PURCHASE_SOURCE_BRANCH=gate.SOURCE_BRANCH, BIL_PURCHASE_SOURCE_SHA=head,
                BIL_PURCHASE_EVENT_SHA=head, BIL_PURCHASE_REF_NAME=gate.SOURCE_BRANCH,
                BIL_PURCHASE_REF='refs/heads/' + gate.SOURCE_BRANCH)


class Version51PurchaseTests(unittest.TestCase):
    def test_current_working_and_tracked_source_match_independently_reviewed_pins(self):
        pins = {
            gate.STORE: '1614a847a22b5557aaf26c230159917f3f797e4e',
            gate.PRESS: '653d424ddb6cca8adeb0d394f5c8f8866da3792d',
        }
        self.assertEqual(dict(gate.PROTECTED51), pins)
        with self.assertRaises(ValueError):
            previous.validate_observed(pins)
        for path, blob in pins.items():
            with self.subTest(historical_path=path):
                observed = subprocess.check_output(
                    ['git', 'hash-object', '--stdin'], input=version51_bytes(path)
                ).decode().strip()
                self.assertEqual(observed, blob)

        successor_pins = {
            gate.STORE: '8d2153cee509388e067561138c50a197448de355',
            gate.PRESS: '653d424ddb6cca8adeb0d394f5c8f8866da3792d',
        }
        for path, blob in successor_pins.items():
            with self.subTest(successor_path=path):
                self.assertEqual(gate.git(ROOT, 'ls-tree', 'HEAD', '--', path), f'100644 blob {blob}\t{path}')
                self.assertEqual(gate.git(ROOT, 'hash-object', path), blob)

    def test_only_exact_repository_refs_and_pull_request_heads_are_accepted(self):
        head = 'a' * 40
        event = source_event(head)
        self.assertEqual(gate.source_context(event), head)
        self.assertEqual(gate.source_context({**event, 'BIL_PURCHASE_EVENT_NAME': 'workflow_dispatch'}), head)
        pr = {**event, 'BIL_PURCHASE_EVENT_NAME': 'pull_request', 'BIL_PURCHASE_EVENT_SHA': 'b' * 40,
              'BIL_PURCHASE_REF': 'refs/pull/25/merge', 'BIL_PURCHASE_REF_NAME': '25/merge',
              'BIL_PURCHASE_HEAD_REF': gate.SOURCE_BRANCH, 'BIL_PURCHASE_HEAD_SHA': head,
              'BIL_PURCHASE_HEAD_REPOSITORY': gate.REPOSITORY}
        self.assertEqual(gate.source_context(pr), head)
        for bad in ({**event, 'BIL_PURCHASE_EVENT_SHA': 'b' * 40},
                    {**event, 'BIL_PURCHASE_EVENT_NAME': 'pull_request_target'},
                    {**event, 'BIL_PURCHASE_SOURCE_BRANCH': previous.SOURCE_BRANCH},
                    {**event, 'BIL_PURCHASE_REF': 'refs/heads/main'},
                    {**event, 'GITHUB_REPOSITORY': 'fork/Body-Intelligence'},
                    {**pr, 'BIL_PURCHASE_HEAD_REPOSITORY': 'fork/Body-Intelligence'},
                    {**pr, 'BIL_PURCHASE_HEAD_SHA': 'b' * 40}):
            with self.subTest(context=bad), self.assertRaises(ValueError):
                gate.source_context(bad)

    def test_real_git_checkout_rejects_untracked_changes_and_committed_tampering(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            def git(*args):
                return subprocess.check_output(['git', '-C', tmp, '-c', 'core.hooksPath=disabled-test-hooks',
                                                '-c', 'user.name=Purchase QA', '-c', 'user.email=qa@localhost',
                                                '-c', 'commit.gpgSign=false', *args], text=True).strip()
            git('init', '-q')
            git('config', 'core.autocrlf', 'false')
            for path in gate.PROTECTED51:
                target = root / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(version51_bytes(path))
            git('add', '.')
            git('commit', '-qm', 'reviewed source')
            head = git('rev-parse', 'HEAD')
            receipt = gate.verify51(root, source_event(head))
            self.assertEqual(receipt['protected_blobs'], dict(gate.PROTECTED51))
            self.assertEqual(receipt['source_sha'], head)
            self.assertFalse(receipt['signing_approved'])
            self.assertFalse(receipt['store_submission_approved'])
            with self.assertRaisesRegex(ValueError, 'checkout mismatch'):
                gate.verify51(root, source_event('0' * 40))
            marker = root / 'untracked'
            marker.touch()
            with self.assertRaisesRegex(ValueError, 'working checkout changed'):
                gate.verify51(root, source_event(head))
            marker.unlink()
            for path in gate.PROTECTED51:
                with self.subTest(path=path):
                    git('checkout', '-q', '--detach', head)
                    target = root / path
                    target.write_bytes(target.read_bytes() + b'changed')
                    with self.assertRaisesRegex(ValueError, 'working checkout changed'):
                        gate.verify51(root, source_event(head))
                    git('commit', '-qam', 'changed protected bytes')
                    with self.assertRaisesRegex(ValueError, 'protected source changed'):
                        gate.verify51(root, source_event(git('rev-parse', 'HEAD')))
                    git('rm', '-q', '--', path)
                    git('commit', '-qm', 'missing protected file')
                    with self.assertRaisesRegex(ValueError, 'nonregular version51 protected path'):
                        gate.verify51(root, source_event(git('rev-parse', 'HEAD')))


if __name__ == '__main__':
    unittest.main()
