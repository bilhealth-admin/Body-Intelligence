import 'package:body_intelligence_log/app/environment/platform_readiness.dart';
import 'package:body_intelligence_log/app/environment/release_configuration_validator.dart';
import 'package:flutter_test/flutter_test.dart';

ReleaseConfiguration _frozenIos({
  String manifestVersion = '1.0.0',
  int manifestBuild = 37,
  String? expectedVersion,
  int? expectedBuild,
  String? auditedManifestDigest,
}) => ReleaseConfiguration(
  production: true,
  applicationId: 'com.bilhealth.bodyintelligencelog',
  cloudEnabled: true,
  supabaseUrl: 'https://project.supabase.co',
  supabaseAnonKey: 'public-anonymous-key',
  serverUrl: 'https://project.supabase.co/functions/v1/verify',
  paymentsEnabled: true,
  storeConfigured: true,
  platform: 'ios',
  facebookRequired: true,
  facebookLoginEnabled: true,
  facebookLoginReady: true,
  mobileIntegrityRequired: true,
  mobileIntegrityBackendReleaseId: 'reviewed-backend-release',
  sourceCommit: List.filled(40, 'a').join(),
  auditedSourceCommit: List.filled(40, 'a').join(),
  counterpartAuditedSourceCommit: List.filled(40, 'a').join(),
  freezeManifestSha256: List.filled(64, 'b').join(),
  auditedFreezeManifestSha256:
      auditedManifestDigest ?? List.filled(64, 'b').join(),
  stagingManifestComplete: true,
  candidateFrozenOrAccepted: true,
  unresolvedReviewCount: 0,
  manifestReleaseVersion: manifestVersion,
  manifestReleaseBuildNumber: manifestBuild,
  expectedReleaseVersion: expectedVersion,
  expectedReleaseBuildNumber: expectedBuild,
);

void main() {
  test('local core is available while external services remain explicit', () {
    final local = PlatformReadinessMatrix.status(
      platform: BilRuntimePlatform.android,
      capability: PlatformCapability.localCore,
    );
    final cloud = PlatformReadinessMatrix.status(
      platform: BilRuntimePlatform.android,
      capability: PlatformCapability.cloudSync,
    );
    final commerce = PlatformReadinessMatrix.status(
      platform: BilRuntimePlatform.android,
      capability: PlatformCapability.commerce,
    );

    expect(local.readiness, CapabilityReadiness.available);
    expect(cloud.readiness, CapabilityReadiness.configurationRequired);
    expect(commerce.readiness, CapabilityReadiness.configurationRequired);
    expect(cloud.reason, isNotEmpty);
    expect(commerce.reason, isNotEmpty);
  });

  test('web does not claim native health or BLE', () {
    for (final capability in [
      PlatformCapability.nativeHealth,
      PlatformCapability.fitnessBluetooth,
    ]) {
      final status = PlatformReadinessMatrix.status(
        platform: BilRuntimePlatform.web,
        capability: capability,
      );
      expect(status.readiness, CapabilityReadiness.unavailable);
      expect(status.isAvailable, isFalse);
    }
  });

  test('release validator rejects template identity and false activation', () {
    final issues = ReleaseConfigurationValidator.validate(
      const ReleaseConfiguration(
        production: true,
        applicationId: 'com.example.app',
        cloudEnabled: true,
        supabaseUrl: 'http://localhost',
        supabaseAnonKey: '',
        serverUrl: '',
        paymentsEnabled: true,
        storeConfigured: false,
      ),
    );

    expect(
      issues.map((issue) => issue.code),
      containsAll(<String>[
        'invalid_application_id',
        'invalid_supabase_url',
        'missing_supabase_anon_key',
        'payments_without_server',
        'payments_without_store',
      ]),
    );
  });

  test('local-only development configuration is valid', () {
    final issues = ReleaseConfigurationValidator.validate(
      const ReleaseConfiguration(
        production: false,
        applicationId: 'com.bilhealth.bodyintelligencelog.dev',
        cloudEnabled: false,
        supabaseUrl: '',
        supabaseAnonKey: '',
        serverUrl: '',
        paymentsEnabled: false,
        storeConfigured: false,
      ),
    );

    expect(issues, isEmpty);
  });

  test('frozen Android production configuration passes every release gate', () {
    final issues = ReleaseConfigurationValidator.validate(
      ReleaseConfiguration(
        production: true,
        applicationId: 'com.bilhealth.bodyintelligencelog',
        cloudEnabled: true,
        supabaseUrl: 'https://project.supabase.co',
        supabaseAnonKey: 'public-anonymous-key',
        serverUrl: 'https://project.supabase.co/functions/v1/verify',
        paymentsEnabled: true,
        storeConfigured: true,
        platform: 'android',
        facebookRequired: true,
        facebookLoginEnabled: true,
        facebookLoginReady: true,
        pushEnabled: false,
        pushProviderReady: false,
        mobileIntegrityRequired: true,
        mobileIntegrityBackendReleaseId: 'reviewed-backend-release',
        playIntegrityProjectNumber: '1041595138122',
        sourceCommit: List.filled(40, 'a').join(),
        auditedSourceCommit: List.filled(40, 'a').join(),
        counterpartAuditedSourceCommit: List.filled(40, 'a').join(),
        freezeManifestSha256: List.filled(64, 'b').join(),
        auditedFreezeManifestSha256: List.filled(64, 'b').join(),
        stagingManifestComplete: true,
        candidateFrozenOrAccepted: true,
        unresolvedReviewCount: 0,
        manifestReleaseVersion: '1.0.0',
        manifestReleaseBuildNumber: 33,
      ),
    );

    expect(issues, isEmpty);
  });

  test('frozen iOS release configuration requires build 37', () {
    final issues = ReleaseConfigurationValidator.validate(_frozenIos());
    expect(issues, isEmpty);
  });

  test('iOS rejects the previous build 28 frozen manifest', () {
    final issues = ReleaseConfigurationValidator.validate(
      _frozenIos(manifestBuild: 28),
    );

    final releaseIssue = issues.singleWhere(
      (issue) => issue.code == 'wrong_frozen_release_version',
    );
    expect(releaseIssue.message, contains('build 37 for ios'));
  });

  test(
    'iOS successor configuration binds explicit version 1.1.0 and build 51',
    () {
      final issues = ReleaseConfigurationValidator.validate(
        _frozenIos(
          manifestVersion: '1.1.0',
          manifestBuild: 51,
          expectedVersion: '1.1.0',
          expectedBuild: 51,
        ),
      );
      expect(issues, isEmpty);
    },
  );

  test('iOS rejects a mismatched successor version or build', () {
    final cases = [
      _frozenIos(
        manifestVersion: '1.1.0',
        manifestBuild: 51,
        expectedBuild: 51,
      ),
      _frozenIos(
        manifestBuild: 51,
        expectedVersion: '1.1.0',
        expectedBuild: 51,
      ),
      _frozenIos(
        manifestVersion: '1.1.0',
        manifestBuild: 50,
        expectedVersion: '1.1.0',
        expectedBuild: 51,
      ),
    ];
    for (final configuration in cases) {
      expect(
        ReleaseConfigurationValidator.validate(
          configuration,
        ).map((issue) => issue.code),
        ['wrong_frozen_release_version'],
      );
    }
  });

  test('iOS rejects invalid explicit versions even if the manifest agrees', () {
    for (final version in [
      '',
      ' 1.1.0',
      '1.1.0\n',
      '1.1',
      '1.01.0',
      '1.1.0+51',
    ]) {
      expect(
        ReleaseConfigurationValidator.validate(
          _frozenIos(
            manifestVersion: version,
            manifestBuild: 51,
            expectedVersion: version,
            expectedBuild: 51,
          ),
        ).map((issue) => issue.code),
        ['invalid_expected_release_version'],
      );
    }
  });

  test(
    'matching successor version and build still require the audited digest',
    () {
      expect(
        ReleaseConfigurationValidator.validate(
          _frozenIos(
            manifestVersion: '1.1.0',
            manifestBuild: 51,
            expectedVersion: '1.1.0',
            expectedBuild: 51,
            auditedManifestDigest: List.filled(64, 'c').join(),
          ),
        ).map((issue) => issue.code),
        ['unapproved_freeze_manifest'],
      );
    },
  );

  test('production rejects mismatched feature integrity and freeze gates', () {
    final codes = ReleaseConfigurationValidator.validate(
      ReleaseConfiguration(
        production: true,
        applicationId: 'com.bilhealth.bodyintelligencelog',
        cloudEnabled: true,
        supabaseUrl: 'https://project.supabase.co',
        supabaseAnonKey: 'public-anonymous-key',
        serverUrl: 'https://project.supabase.co/functions/v1/verify',
        paymentsEnabled: true,
        storeConfigured: true,
        platform: 'android',
        facebookRequired: true,
        facebookLoginEnabled: true,
        facebookLoginReady: false,
        pushEnabled: true,
        pushProviderReady: false,
        mobileIntegrityRequired: false,
        mobileIntegrityBackendReleaseId: '',
        playIntegrityProjectNumber: 'invalid',
        sourceCommit: List.filled(40, 'a').join(),
        auditedSourceCommit: List.filled(40, 'c').join(),
        counterpartAuditedSourceCommit: List.filled(40, 'd').join(),
        freezeManifestSha256: List.filled(64, 'b').join(),
        auditedFreezeManifestSha256: List.filled(64, 'd').join(),
        stagingManifestComplete: false,
        candidateFrozenOrAccepted: false,
        unresolvedReviewCount: 172,
        manifestReleaseVersion: '1.0.0',
        manifestReleaseBuildNumber: 7,
      ),
    ).map((issue) => issue.code);

    expect(
      codes,
      containsAll(<String>[
        'required_facebook_not_ready',
        'push_gate_mismatch',
        'mobile_integrity_not_required',
        'missing_mobile_integrity_backend_release',
        'invalid_play_integrity_project',
        'unaudited_source_commit',
        'cross_platform_source_mismatch',
        'unapproved_freeze_manifest',
        'incomplete_release_manifest',
        'release_candidate_not_accepted',
        'unresolved_release_review_items',
        'wrong_frozen_release_version',
      ]),
    );
  });
}
