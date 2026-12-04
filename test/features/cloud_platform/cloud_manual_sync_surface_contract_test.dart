import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('manual live sync is explicit, gated, selective and not startup-driven', () {
    final settings = [
      'lib/features/settings/sharing_privacy_settings_page.dart',
      'lib/features/settings/sharing_privacy_cloud_sync_tile.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    final more = [
      'lib/features/settings/settings_page.dart',
      'lib/features/settings/settings_page_polish.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    final providers = File(
      'lib/features/cloud_platform/providers/cloud_sync_providers.dart',
    ).readAsStringSync();
    final statusProvider = File(
      'lib/features/cloud_platform/providers/cloud_manual_sync_status_provider.dart',
    ).readAsStringSync();
    final startup = File(
      'lib/features/startup/startup_page.dart',
    ).readAsStringSync();
    final startupReader = File(
      'lib/features/cloud_platform/services/supabase_startup_cloud_profile_reader.dart',
    ).readAsStringSync();
    final keyRepository = File(
      'lib/features/cloud_platform/services/cloud_account_key_repository.dart',
    ).readAsStringSync();
    final service = File(
      'lib/features/cloud_platform/services/cloud_manual_sync_service.dart',
    ).readAsStringSync();

    expect(settings, contains('encrypted-cloud-sync-now'));
    expect(settings, contains('cloudManualSyncStatusProvider'));
    expect(settings, contains('.runOnce()'));
    final moreSync = more.substring(more.indexOf('class _CloudSyncRow'));
    expect(moreSync, contains('.runOnce()'));
    expect(moreSync, contains('onTap: status.isSyncing ? null : _runSync'));
    expect(
      moreSync,
      isNot(contains("context.push('/settings/sharing-privacy')")),
    );
    expect(more, contains("copy('Sharing & Privacy')"));
    expect(
      more,
      contains("_CloudSyncRow(label: copy('Sync'), status: cloudSyncStatus)"),
    );
    expect(more, isNot(contains("copy('Delete account')")));

    expect(providers, contains('cloudManualSyncServiceProvider'));
    expect(
      providers,
      contains('connectivity: const CloudTransportActivationLock()'),
    );
    expect(startup, isNot(contains('cloudManualSyncServiceProvider')));
    expect(startup, isNot(contains('runOnce()')));
    expect(startup, contains('startupCloudProfileRestoreServiceProvider'));
    expect(startupReader, contains(".from('bil_cloud_records')"));
    expect(startupReader, contains(".eq('owner_id', owner)"));
    expect(startupReader, contains(".inFilter("));
    expect(startupReader, contains("'entity_kind',"));
    expect(startupReader, contains('startupCloudRestoreEntityKinds'));
    expect(startupReader, contains('.map((kind) => kind.name)'));
    for (final selectivelyRestoredKind in const <String>[
      'CloudEntityKind.profile',
      'CloudEntityKind.weight',
      'CloudEntityKind.hydration',
    ]) {
      expect(startupReader, contains(selectivelyRestoredKind));
    }
    expect(startupReader, contains('resolveExisting(owner)'));
    expect(
      keyRepository,
      contains("final response = await _rpc('bil_get_existing_cloud_key')"),
    );
    expect(startupReader, isNot(contains('bil_get_existing_cloud_key')));
    for (final remoteMutation in const <String>[
      '.insert(',
      '.upsert(',
      '.update(',
      '.delete(',
      'bil_sync_records',
      'readCached(owner)',
      'bil_get_or_create_cloud_key',
    ]) {
      expect(startupReader, isNot(contains(remoteMutation)));
    }
    expect(statusProvider, contains('result.completedAt?.toUtc()'));
    expect(statusProvider, contains('cloudLastSuccessfulSyncPreferenceKey'));
    expect(statusProvider, isNot(contains('DateTime.now()')));

    final gate = service.indexOf('CloudRuntimeAccessGate(');
    final connectivity = service.indexOf(
      'SystemCloudConnectivitySnapshot.current()',
    );
    final producer = service.indexOf('AppDatabaseCloudOutboxProducer(');
    final synchronize = service.indexOf('drainCloudSyncPages(');
    final synchronizePage = service.indexOf('coordinator.synchronize,');
    final applier = service.indexOf('AppDatabaseCloudInboxApplier(');

    expect(gate, greaterThanOrEqualTo(0));
    expect(connectivity, greaterThan(gate));
    expect(producer, greaterThan(connectivity));
    expect(synchronize, greaterThan(producer));
    expect(synchronizePage, greaterThan(synchronize));
    expect(applier, greaterThan(synchronize));

    expect(service, contains('CloudEntityKind.profile'));
    expect(service, contains('CloudEntityKind.weight'));
    expect(service, contains('CloudEntityKind.hydration'));
    expect(service, isNot(contains('CloudEntityKind.nutrition')));
    expect(service, contains('runtime?.store.close()'));
  });
}
