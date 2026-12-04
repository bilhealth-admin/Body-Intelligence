"""Explicit real SQLite/PG/AES cycle, never selected by root Flutter tests."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import time
import threading
import urllib.request
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('focused_runner', ROOT/'tools/qa/bil_stage1_closure_runner.py')
focused = importlib.util.module_from_spec(spec)
spec.loader.exec_module(focused)


def loopback_base(value):
    """A corrupted fixture must not turn cleanup into a hosted POST."""
    if not isinstance(value, str) or any(ord(char) <= 32 for char in value):
        raise ValueError('loopback_fixture_url_required')
    parsed = urlsplit(value)
    if (parsed.scheme != 'http' or parsed.hostname != '127.0.0.1'
            or parsed.username is not None or parsed.password is not None
            or parsed.path not in ('', '/') or parsed.query or parsed.fragment
            or parsed.port is None or not 1024 <= parsed.port <= 65535):
        raise ValueError('loopback_fixture_url_required')
    return f'http://127.0.0.1:{parsed.port}'

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--psql', required=True)
    parser.add_argument('--pwsh', required=True)
    parser.add_argument('--flutter', required=True)
    parser.add_argument('--label', required=True)
    parser.add_argument('--pg-port', type=int, default=55432)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--nutrition-sidecars', action='store_true')
    mode.add_argument('--diary-events', action='store_true')
    parser.add_argument('--fixture-data-dir')
    args = parser.parse_args()
    # Stream the same complete protocol into the calling chat/CLI and logfile.
    # The owner explicitly cancelled the separate native-console requirement.
    if not args.label.replace('-', '').isalnum(): parser.error('plain label required')
    if args.nutrition_sidecars and args.fixture_data_dir is None:
        parser.error('--nutrition-sidecars requires --fixture-data-dir')
    if args.diary_events and args.fixture_data_dir is None:
        parser.error('--diary-events requires --fixture-data-dir')
    out = ROOT/'build/cloud-restore-v2'/args.label
    out.mkdir(parents=True, exist_ok=False)
    config = out/'server.json'
    inputs = focused.source_inputs()
    record = {'head':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),
              'started':time.time(),'source_inputs':inputs,'source_fingerprint':focused.fingerprint(inputs)}
    bridge_command = ['python','-X','utf8','tools/qa/bil_cloud_restore_v2_server.py',
                      '--psql',args.psql,'--pg-port',str(args.pg_port),
                      '--http-port','0','--config',str(config)]
    case = 'cloud_restore_postgres_cycle_test.dart'
    if args.nutrition_sidecars:
        bridge_command += ['--nutrition-sidecars', '--fixture-data-dir', args.fixture_data_dir]
        case = 'closed_day_sidecar_postgres_cycle_test.dart'
    if args.diary_events:
        bridge_command += ['--diary-events', '--fixture-data-dir', args.fixture_data_dir]
        case = 'diary_event_postgres_cycle_test.dart'
    owned_url = None
    with (out/'server.log').open('wb') as log:
        bridge = subprocess.Popen(bridge_command,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT)
        try:
            for _ in range(100):
                if config.exists(): break
                if bridge.poll() is not None: raise RuntimeError('isolated bridge failed; inspect server.log')
                time.sleep(0.1)
            server = json.loads(config.read_text(encoding='utf-8'))
            if (server['pid'] != bridge.pid or server['nutrition_sidecars'] != args.nutrition_sidecars
                    or server['diary_events'] != args.diary_events):
                raise ValueError('loopback config must belong to the started fixture')
            owned_url = loopback_base(server['url'])
            environment = os.environ.copy()
            environment['BIL_LOCAL_RESTORE_CONFIG'] = str(config)
            environment['BIL_TEST_PWSH'] = args.pwsh
            environment['BIL_CLOSURE_CAPTURE_STAGE'] = args.label
            flutter_bin = Path(args.flutter).resolve().parent
            command = [str(flutter_bin/'cache/dart-sdk/bin/dart.exe'),
                       str(flutter_bin/'cache/flutter_tools.snapshot'),'test','--no-pub','--concurrency=1',
                       '--timeout=5m','--reporter=json','tools/qa/flutter/'+case]
            record['command'] = command
            with (out/'flutter.log').open('w',encoding='utf-8') as result:
                process = subprocess.Popen(command,cwd=ROOT,env=environment,
                    stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,
                    encoding='utf-8',errors='replace',bufsize=1)
                record['pid'] = process.pid
                (out/'result.json').write_text(json.dumps(record,indent=2),encoding='utf-8')
                def bound_owned_child():
                    if process.poll() is not None: return
                    record['wall_timeout'] = True
                    if os.name == 'nt':
                        subprocess.run(['taskkill','/PID',str(process.pid),'/T','/F'],capture_output=True)
                    else:
                        process.terminate()
                deadline = threading.Timer(600,bound_owned_child)
                deadline.daemon = True
                deadline.start()
                try:
                    # The visible parent renders each Flutter JSON test event.
                    # The original private log keeps the same complete stream.
                    for line in process.stdout:
                        result.write(line)
                        result.flush()
                        print(line,end='',flush=True)
                    record['exit_code'] = process.wait()
                    if record.get('wall_timeout'): record['exit_code'] = 124
                finally:
                    deadline.cancel()
            protocol_success = None
            outcomes, errors, started, done = [], [], {}, set()
            for line in (out/'flutter.log').read_text(encoding='utf-8',errors='replace').splitlines():
                try: event=json.loads(line)
                except ValueError: continue
                if event.get('type')=='testDone' and not event.get('hidden'):
                    outcomes.append('skip' if event.get('skipped') else event['result'])
                if event.get('type')=='testStart': started[event['test']['id']]=event['test']['name']
                if event.get('type')=='testDone': done.add(event['testID'])
                if event.get('type')=='error': errors.append(event)
                if event.get('type')=='done': protocol_success = event.get('success')
            record['protocol_success'] = protocol_success
            record['counts']={x:outcomes.count(x) for x in ['success','failure','error','skip']}
            record['errors']=errors
            record['incomplete_tests']=[name for key,name in started.items() if key not in done]
            if record['exit_code']==0 and (
                not outcomes or protocol_success is not True or errors or
                record['incomplete_tests'] or any(x != 'success' for x in outcomes)
            ): record['exit_code']=79
        finally:
            if owned_url is not None and bridge.poll() is None:
                try:
                    request=urllib.request.Request(owned_url+'/__test__/shutdown',data=b'',method='POST')
                    with urllib.request.urlopen(request,timeout=10): pass
                except OSError: pass
                except ValueError:
                    record['unsafe_cleanup_url'] = True
            try: bridge.wait(timeout=15)
            except subprocess.TimeoutExpired: bridge.terminate();bridge.wait(timeout=5)
    if args.diary_events:
        final_config = json.loads(config.read_text(encoding='utf-8'))
        record['postgres_database_removed'] = (
            bridge.returncode == 0 and final_config['pid'] == bridge.pid
            and final_config.get('database_removed') is True
            and bool(final_config.get('stopped_at'))
        )
        if not record['postgres_database_removed'] and record.get('exit_code') == 0:
            record['exit_code'] = 79
    record['finished']=time.time()
    record['end_fingerprint']=focused.fingerprint()
    record['stable_source']=record['end_fingerprint']==record['source_fingerprint']
    if record.get('unsafe_cleanup_url') and record.get('exit_code')==0:
        record['exit_code']=79
    if not record['stable_source'] and record['exit_code']==0: record['exit_code']=79
    (out/'result.json').write_text(json.dumps(record,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps({k:record[k] for k in ['exit_code','counts','stable_source']},ensure_ascii=False))
    return record['exit_code']

if __name__=='__main__': raise SystemExit(main())
