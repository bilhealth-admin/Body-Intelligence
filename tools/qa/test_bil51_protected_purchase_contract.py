"""Regression coverage for the version51 source and the frozen version50 boundary."""
from pathlib import Path
import subprocess
import tempfile
import unittest

import bil50_protected_purchase_contract as previous
import bil51_protected_purchase_contract as gate

ROOT = Path(__file__).resolve().parents[2]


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
            with self.subTest(path=path):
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
                target.write_bytes(subprocess.check_output(['git', '-C', str(ROOT), 'cat-file', 'blob', 'HEAD:' + path]))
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
