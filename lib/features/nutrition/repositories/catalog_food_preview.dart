import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../domain/unified_food.dart';
import 'unified_food_repository.dart';

/// Identifies an installed file snapshot or one injected database handle.
final class CatalogFoodOrigin {
  CatalogFoodOrigin._(this._identity);

  CatalogFoodOrigin.inMemory() : _identity = Object();

  final Object _identity;

  static CatalogFoodOrigin _file(String path) {
    final file = File(path);
    final stat = file.statSync();
    if (stat.type != FileSystemEntityType.file) {
      throw FileSystemException('Catalog is not a file', path);
    }
    return CatalogFoodOrigin._((
      path: file.absolute.path,
      size: stat.size,
      modified: stat.modified,
      changed: stat.changed,
    ));
  }

  @override
  bool operator ==(Object other) =>
      other is CatalogFoodOrigin && _identity == other._identity;

  @override
  int get hashCode => _identity.hashCode;
}

/// Open a snapshot whose path identity does not change while SQLite opens it.
({Database database, CatalogFoodOrigin origin}) openPreviewCatalog(
  String path,
) {
  final origin = CatalogFoodOrigin._file(path);
  final database = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    if (origin != CatalogFoodOrigin._file(path)) {
      throw StateError('Catalog changed while opening');
    }
    return (database: database, origin: origin);
  } on Object {
    database.close();
    rethrow;
  }
}

/// Read-only search data. Hydrate it through its exact [origin] before use.
final class CatalogFoodPreview {
  const CatalogFoodPreview({
    required this.id,
    required this.origin,
    required this.name,
    required this.arabicName,
    required this.category,
    required this.keywords,
    required this.barcode,
    required this.serving,
    required this.calories,
    required this.protein,
    required this.carbohydrates,
    required this.fat,
    required this.source,
    required this.sourceLabel,
    required this.verified,
    required this.score,
    required this.reasons,
  });

  final String id;
  final CatalogFoodOrigin origin;
  final String name;
  final String? arabicName;
  final String category;
  final List<String> keywords;
  final String? barcode;
  final FoodServing serving;
  final double? calories;
  final double? protein;
  final double? carbohydrates;
  final double? fat;
  final FoodDataSource source;
  final String sourceLabel;
  final bool verified;
  final double score;
  final List<String> reasons;
}

/// Optional search projection for catalogs that can keep result identity and
/// ordering equivalent to [searchUnified] without reading the full record.
abstract interface class CatalogFoodPreviewRepository
    implements UnifiedFoodRepository {
  bool get supportsPreviews;

  Future<List<CatalogFoodPreview>> searchPreviews(
    String query, {
    int limit = 50,
  });

  /// Resolves the selected snapshot only, even if other packs share its ID.
  Future<UnifiedFood?> hydratePreview(CatalogFoodPreview preview);
}
