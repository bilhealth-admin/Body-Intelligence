import 'dart:io';

import '../../../app/services/health_storage_directory_native.dart';
import 'package:sqlite3/sqlite3.dart';

import '../repositories/active_catalog_registry.dart';
import '../repositories/composite_food_catalog_repository.dart';
import '../repositories/mobile_catalog_food_repository.dart';
import '../repositories/unified_food_repository.dart';
import '../repositories/usda_core_catalog_repository.dart';
import 'bundled_core_catalog_installer.dart';
import 'catalog_pack_manager.dart';

typedef CatalogRootResolver = Future<Directory> Function();

class ActiveMobileCatalogResolver {
  final CatalogRootResolver _rootResolver;
  final BundledCoreCatalogInstaller _installer;

  ActiveMobileCatalogResolver({
    CatalogRootResolver? rootResolver,
    this._installer = const BundledCoreCatalogInstaller(),
  }) : _rootResolver = rootResolver ?? getProtectedApplicationSupportDirectory;

  /// Prepare the shipped index while the search landing screen is visible.
  Future<void> prepareBundledCore() async {
    try {
      await _installer.ensureInstalled(await _rootResolver());
    } on Object {
      // Lookup independently reports the existing local fallback if needed.
    }
  }

  /// Open the shipped, verified index without consulting optional pack receipts.
  /// The caller owns this short-lived read-only handle.
  Future<UnifiedFoodRepository?> openBundledCore() async {
    try {
      final catalog = await _installer.ensureInstalled(await _rootResolver());
      return _openCompatibleCatalog(catalog.path);
    } on FileSystemException {
      return null;
    } on StateError {
      return null;
    }
  }

  Future<UnifiedFoodRepository?> openIfAvailable() async {
    try {
      final root = await _rootResolver();
      await _installer.ensureInstalled(root);
      final catalog = await ActiveCatalogRegistry(root).resolveActiveCatalog();
      final packs = await CatalogPackManager(
        rootResolver: () async => root,
      ).installed();
      // Optional verification can retire with the typed query. Open SQLite
      // only after that await so cancellation cannot strand the core handle.
      final repositories = <UnifiedFoodRepository>[
        _openCompatibleCatalog(catalog.path),
      ];
      for (final pack in packs) {
        if (pack.path == catalog.path) continue;
        try {
          repositories.add(_openCompatibleCatalog(pack.path));
        } on SqliteException {
          // A corrupt or incompatible optional pack must never disable core.
        } on StateError {
          // Schema validation is intentionally fail-closed per optional pack.
        }
      }
      return repositories.length == 1
          ? repositories.single
          : CompositeFoodCatalogRepository(repositories);
    } on FileSystemException {
      return null;
    } on StateError {
      return null;
    }
  }

  UnifiedFoodRepository _openCompatibleCatalog(String path) {
    final probe = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      final rows = probe.select(
        "SELECT name FROM sqlite_master WHERE type='table'",
      );
      final tables = rows.map((row) => row['name'] as String).toSet();
      if (tables.containsAll(const <String>{
        'foods',
        'food_fts',
        'portions',
        'search_alias',
      })) {
        return UsdaCoreCatalogRepository.open(path);
      }
      return MobileCatalogFoodRepository.open(path);
    } finally {
      probe.close();
    }
  }
}
