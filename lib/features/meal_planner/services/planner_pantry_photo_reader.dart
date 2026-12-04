import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../app/services/recoverable_image_picker.dart';
import '../../foods/providers/food_provider.dart';
import '../../nutrition/domain/barcode_identity.dart';
import '../../nutrition/domain/unified_food.dart';
import '../../nutrition/services/food_search_normalizer.dart';
import '../../nutrition/services/offline_barcode_resolver.dart';

export 'planner_pantry_photo_recognition.dart';

final plannerPantryPhotoReaderProvider = Provider<PlannerPantryPhotoReader?>((
  ref,
) {
  if (kIsWeb ||
      !const {
        TargetPlatform.iOS,
        TargetPlatform.android,
      }.contains(defaultTargetPlatform)) {
    return null;
  }
  final foods = ref.watch(foodRepositoryProvider);
  return PlannerPantryPhotoReader(
    pick: (source) => BilRecoverableImagePicker.instance.pickImage(
      purpose: BilImagePickerPurpose.pantryPhoto,
      source: source,
      requestFullMetadata: false,
      maxWidth: 2400,
      maxHeight: 2400,
      imageQuality: 90,
    ),
    readBarcodes: _readPackageBarcodes,
    loadLocalFoods: foods.getAll,
  );
});

Future<List<String>> _readPackageBarcodes(XFile photo) async {
  final capture = await MobileScannerPlatform.instance.analyzeImage(
    photo.path,
    formats: const [
      BarcodeFormat.ean8,
      BarcodeFormat.ean13,
      BarcodeFormat.upcA,
      BarcodeFormat.itf14,
    ],
  );
  return [
    for (final barcode in capture?.barcodes ?? const <Barcode>[])
      ?barcode.rawValue,
  ];
}

enum PantryPhotoStatus { ready, duplicate, unreadable, scannerUnavailable }

final class PantryPhotoReview {
  const PantryPhotoReview({
    required this.status,
    this.digest,
    this.previewBytes,
    this.candidateNames = const [],
  });

  final PantryPhotoStatus status;
  final String? digest;
  final Uint8List? previewBytes;
  final List<String> candidateNames;
}

/// Uses the chosen image for native barcode decoding and the owner's existing
/// local catalog. A SKU identifies a possible name, never quantity or safety.
final class PlannerPantryPhotoReader {
  const PlannerPantryPhotoReader({
    required this.pick,
    required this.readBarcodes,
    required this.loadLocalFoods,
  });

  static const maxPhotos = 3;
  static const _maxBytes = 8 * 1024 * 1024;
  static const _maxCodes = 12;
  static const _resolver = OfflineBarcodeResolver();

  final Future<XFile?> Function(ImageSource source) pick;
  final Future<List<String>> Function(XFile file) readBarcodes;
  final Future<List<UnifiedFood>> Function() loadLocalFoods;

  Future<PantryPhotoReview?> select(
    ImageSource source, {
    required Set<String> seenDigests,
    required bool arabic,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || seenDigests.length >= maxPhotos) return null;
    late final XFile? file;
    late final Uint8List bytes;
    try {
      file = await pick(source);
      if (!isCurrent() || file == null) return null;
      final length = await file.length();
      if (!isCurrent() || length < 1 || length > _maxBytes) {
        return isCurrent()
            ? const PantryPhotoReview(status: PantryPhotoStatus.unreadable)
            : null;
      }
      final data = await file
          .openRead(0, length)
          .fold(
            BytesBuilder(copy: false),
            (builder, chunk) => builder..add(chunk),
          );
      if (!isCurrent()) return null;
      bytes = data.takeBytes();
      if (bytes.isEmpty || bytes.length > _maxBytes) {
        return const PantryPhotoReview(status: PantryPhotoStatus.unreadable);
      }
    } on Object {
      return isCurrent()
          ? const PantryPhotoReview(status: PantryPhotoStatus.unreadable)
          : null;
    }
    final digest = sha256.convert(bytes).toString();
    if (seenDigests.contains(digest)) {
      return const PantryPhotoReview(status: PantryPhotoStatus.duplicate);
    }

    try {
      final rawBarcodes = await readBarcodes(file);
      if (!isCurrent()) return null;
      final codes = rawBarcodes
          .map(BarcodeIdentity.parse)
          .where((identity) => identity.isValid)
          .map((identity) => identity.digits)
          .toSet()
          .take(_maxCodes)
          .toList(growable: false);
      final localFoods = codes.isEmpty
          ? const <UnifiedFood>[]
          : await loadLocalFoods();
      if (!isCurrent()) return null;
      final names = <String, String>{};
      for (final code in codes) {
        if (_resolver.resolve(barcode: code, foods: localFoods).food
            case final food?) {
          final name = (arabic ? food.preferredDisplayName : food.name).trim();
          final key = FoodSearchNormalizer.normalize(name);
          if (key.isNotEmpty && name.length <= 150) {
            names.putIfAbsent(key, () => name);
          }
        }
      }
      return PantryPhotoReview(
        status: PantryPhotoStatus.ready,
        digest: digest,
        previewBytes: bytes,
        candidateNames: List.unmodifiable(names.values),
      );
    } on Object {
      return isCurrent()
          ? PantryPhotoReview(
              status: PantryPhotoStatus.scannerUnavailable,
              digest: digest,
              previewBytes: bytes,
            )
          : null;
    }
  }
}
