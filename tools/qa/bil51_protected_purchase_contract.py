"""Verify the reviewed 1.1.0 purchase CTA and press feedback in a clean application checkout."""
import json
import os
from pathlib import Path
import re
from types import MappingProxyType

from bil49_protected_purchase_contract import PRESS, REPOSITORY, STORE, git, require

SOURCE_BRANCH = 'codex/bil-1.1.0-source-20261202'
PROTECTED51 = MappingProxyType({
    STORE: '1614a847a22b5557aaf26c230159917f3f797e4e',
    PRESS: '653d424ddb6cca8adeb0d394f5c8f8866da3792d',
})


def source_context(env):
    head = env.get('BIL_PURCHASE_SOURCE_SHA', '')
    event = env.get('BIL_PURCHASE_EVENT_NAME')
    require(env.get('GITHUB_REPOSITORY') == REPOSITORY and
            env.get('BIL_PURCHASE_SOURCE_BRANCH') == SOURCE_BRANCH and
            re.fullmatch(r'[a-f0-9]{40}', head), 'Invalid version51 source identity')
    ref = env.get('BIL_PURCHASE_REF', '')
    if event in ('push', 'workflow_dispatch'):
        require(ref == 'refs/heads/' + SOURCE_BRANCH and
                env.get('BIL_PURCHASE_REF_NAME') == SOURCE_BRANCH and
                env.get('BIL_PURCHASE_EVENT_SHA') == head and
                not any(env.get(key) for key in ('BIL_PURCHASE_HEAD_REF', 'BIL_PURCHASE_HEAD_SHA',
                                                 'BIL_PURCHASE_HEAD_REPOSITORY')),
                'Version51 branch or commit mismatch')
    elif event == 'pull_request':
        require(re.fullmatch(r'refs/pull/[1-9][0-9]*/merge', ref) and
                env.get('BIL_PURCHASE_REF_NAME') == ref.removeprefix('refs/pull/') and
                env.get('BIL_PURCHASE_HEAD_REF') == SOURCE_BRANCH and
                env.get('BIL_PURCHASE_HEAD_SHA') == head and
                env.get('BIL_PURCHASE_HEAD_REPOSITORY') == REPOSITORY,
                'Invalid version51 pull request head')
    else:
        raise ValueError('Unsupported version51 event')
    return head


def verify51(root, env):
    head = source_context(env)
    root = root.resolve(strict=True)
    require(Path(git(root, 'rev-parse', '--show-toplevel')).resolve() == root and
            git(root, 'rev-parse', 'HEAD') == head, 'Version51 source checkout mismatch')
    require(not git(root, 'status', '--porcelain=v1', '--untracked-files=all'),
            'Version51 working checkout changed')
    for relative, expected in PROTECTED51.items():
        file = root / relative
        require(file.is_file() and not file.is_symlink() and file.resolve().is_relative_to(root),
                'Missing or nonregular version51 protected path: ' + relative)
        require(git(root, 'ls-tree', head, '--', relative) == f'100644 blob {expected}\t{relative}' and
                git(root, 'hash-object', relative) == expected,
                'Version51 protected source changed: ' + relative)
    return {'status': 'VERSION51_PROTECTED_SOURCE_ONLY_PASS', 'contract': 'bil51.purchase-source.v1',
            'source_branch': SOURCE_BRANCH, 'source_sha': head, 'protected_blobs': dict(PROTECTED51),
            'signing_approved': False, 'store_submission_approved': False}


if __name__ == '__main__':
    print(json.dumps(verify51(Path.cwd(), os.environ), sort_keys=True))
