import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import '../../../app/services/health_storage_directory_native.dart';
import '../../../data/database/date_keys.dart';
import '../../../shared/media/private_image_pixels.dart';

final class ProgressPhoto {
  const ProgressPhoto._({
    required this.id,
    required this.date,
    required this.weightEntryUuid,
    required this.available,
  });

  final String id;
  final DateTime date;
  final String? weightEntryUuid;
  final bool available;
}

final class ProgressPhotoDraftPixels {
  const ProgressPhotoDraftPixels._(this.bytes);
  final Uint8List bytes;
}

/// Each album entry is published as one app-managed directory. No source URL
/// or library path is retained in the album or accepted by its delete method.
final class ProgressPhotoStore {
  ProgressPhotoStore({
    required this.ownerScope,
    Future<Directory> Function()? protectedDirectory,
  }) : _protectedDirectory =
           protectedDirectory ?? getProtectedApplicationSupportDirectory;

  final String ownerScope;
  final Future<Directory> Function() _protectedDirectory;
  Future<void> _fileOperations = Future<void>.value();

  // A thumbnail read and a delete of the same owner cannot hold the same
  // file open concurrently. A failed operation does not discard the queue.
  Future<T> _serializeFiles<T>(Future<T> Function() action) {
    final result = _fileOperations.then((_) => action());
    _fileOperations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  static final _entryId = RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
  );
  static final _measurementId = RegExp(
    r'^[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$',
  );
  static const _maxSourceBytes = 20 * 1024 * 1024;
  static const _imageName = 'photo.jpg';
  static const _metadataName = 'entry.json';

  Future<ProgressPhotoDraftPixels> prepare(
    XFile source, {
    required bool Function() isCurrent,
  }) async {
    _checkOwner(isCurrent);
    final size = await source.length();
    _checkOwner(isCurrent);
    if (size <= 0 || size > _maxSourceBytes) {
      throw const FormatException('progress_photo_invalid_size');
    }
    final original = await source.readAsBytes();
    _checkOwner(isCurrent);
    if (original.isEmpty || original.length > _maxSourceBytes) {
      throw const FormatException('progress_photo_invalid_size');
    }
    final sanitized = await compute(_prepareProgressPixels, original);
    _checkOwner(isCurrent);
    return ProgressPhotoDraftPixels._(sanitized);
  }

  Future<ProgressPhoto> add(
    ProgressPhotoDraftPixels draft, {
    required DateTime date,
    String? weightEntryUuid,
    required bool Function() isCurrent,
  }) => _serializeFiles(() async {
    if (weightEntryUuid != null && !_measurementId.hasMatch(weightEntryUuid)) {
      throw const FormatException('progress_photo_invalid_measurement');
    }
    _checkOwner(isCurrent);
    final album = (await _ownerDirectory(create: true))!;
    _checkOwner(isCurrent);
    final id = const Uuid().v4();
    final entry = Directory(path.join(album.path, id));
    final stage = Directory(path.join(album.path, '.adding-$id'));
    await stage.create();
    try {
      await File(
        path.join(stage.path, _imageName),
      ).writeAsBytes(draft.bytes, flush: true);
      await File(path.join(stage.path, _metadataName)).writeAsString(
        jsonEncode({
          'date': dayKeyFor(date),
          'weightEntryUuid': ?weightEntryUuid,
        }),
        flush: true,
      );
      _checkOwner(isCurrent);
      await stage.rename(entry.path);
    } catch (_) {
      await _deleteManagedDirectory(stage);
      rethrow;
    }
    return ProgressPhoto._(
      id: id,
      date: DateTime(date.year, date.month, date.day),
      weightEntryUuid: weightEntryUuid,
      available: true,
    );
  });

  Future<List<ProgressPhoto>> list({required bool Function() isCurrent}) =>
      _serializeFiles(() async {
        _checkOwner(isCurrent);
        final directory = await _ownerDirectory(create: false);
        _checkOwner(isCurrent);
        if (directory == null) return const [];
        final photos = <ProgressPhoto>[];
        await for (final entity in directory.list(followLinks: false)) {
          _checkOwner(isCurrent);
          if (entity is! Directory) continue;
          final id = path.basename(entity.path);
          if (!_entryId.hasMatch(id)) continue;
          final photo = await _readEntry(entity, id);
          if (photo != null) photos.add(photo);
        }
        _checkOwner(isCurrent);
        photos.sort((a, b) {
          final day = b.date.compareTo(a.date);
          return day == 0 ? a.id.compareTo(b.id) : day;
        });
        return List.unmodifiable(photos);
      });

  Future<Uint8List?> read(String id, {required bool Function() isCurrent}) =>
      _serializeFiles(() async {
        _validateEntryId(id);
        _checkOwner(isCurrent);
        final directory = await _ownerDirectory(create: false);
        _checkOwner(isCurrent);
        if (directory == null) return null;
        final entry = Directory(path.join(directory.path, id));
        if ((await _readEntry(entry, id))?.available != true) return null;
        final image = File(path.join(entry.path, _imageName));
        Uint8List result;
        try {
          final length = await image.length();
          if (length <= 0 || length > _maxSourceBytes) return null;
          result = await image.readAsBytes();
        } on FileSystemException {
          return null;
        }
        _checkOwner(isCurrent);
        return imageBytesAreMetadataFree(result) ? result : null;
      });

  Future<void> delete(String id, {required bool Function() isCurrent}) =>
      _serializeFiles(() async {
        _validateEntryId(id);
        _checkOwner(isCurrent);
        final album = await _ownerDirectory(create: false);
        _checkOwner(isCurrent);
        if (album == null) return;
        final entry = Directory(path.join(album.path, id));
        if (await _readEntry(entry, id) == null) return;
        _checkOwner(isCurrent);
        // Remove the managed copy first. If an I/O failure interrupts the
        // operation, the remaining metadata still permits a safe retry.
        await _deleteManagedDirectory(entry);
      });

  Future<Directory?> _ownerDirectory({required bool create}) async {
    final support = await _protectedDirectory();
    final private = Directory(path.join(support.path, 'progress-photos-v1'));
    if (!await _directoryExists(private)) {
      if (!create) return null;
      await private.create();
    }
    final owner = sha256.convert(utf8.encode(ownerScope)).toString();
    final folder = Directory(path.join(private.path, owner));
    if (!await _directoryExists(folder)) {
      if (!create) return null;
      await folder.create();
    }
    return folder;
  }

  Future<ProgressPhoto?> _readEntry(Directory directory, String id) async {
    try {
      if (!await _directoryExists(directory)) return null;
      final metadata = File(path.join(directory.path, _metadataName));
      if (!await _managedFileExists(metadata) ||
          await metadata.length() > 1024) {
        return null;
      }
      final Object? decoded = jsonDecode(await metadata.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      final dayKey = decoded['date'];
      final date = dayKey is String ? DateTime.tryParse(dayKey) : null;
      final weightUuid = decoded['weightEntryUuid'];
      if (date == null ||
          dayKeyFor(date) != dayKey ||
          (weightUuid != null &&
              (weightUuid is! String ||
                  !_measurementId.hasMatch(weightUuid)))) {
        return null;
      }
      return ProgressPhoto._(
        id: id,
        date: date,
        weightEntryUuid: weightUuid as String?,
        available: await _managedFileExists(
          File(path.join(directory.path, _imageName)),
        ),
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _deleteManagedDirectory(Directory directory) async {
    if (!await _directoryExists(directory)) return;
    final files = [
      File(path.join(directory.path, _imageName)),
      File(path.join(directory.path, _metadataName)),
    ];
    for (final file in files) {
      if (await _managedFileExists(file)) await file.delete();
    }
    try {
      await directory.delete();
    } on FileSystemException {
      // The image and its reference have already been deleted. A system
      // directory handle can briefly prevent removal of the empty folder.
      for (final file in files) {
        if (await _managedFileExists(file)) rethrow;
      }
    }
  }

  Future<bool> _directoryExists(Directory directory) async {
    final type = await FileSystemEntity.type(
      directory.path,
      followLinks: false,
    );
    if (type == FileSystemEntityType.notFound) return false;
    if (type != FileSystemEntityType.directory) {
      throw const FileSystemException('progress_photo_unsafe_directory');
    }
    return true;
  }

  Future<bool> _managedFileExists(File file) async =>
      await FileSystemEntity.type(file.path, followLinks: false) ==
      FileSystemEntityType.file;

  void _validateEntryId(String id) {
    if (!_entryId.hasMatch(id)) {
      throw const FormatException('progress_photo_invalid_identity');
    }
  }

  void _checkOwner(bool Function() isCurrent) {
    if (!isCurrent()) throw StateError('progress_photo_owner_changed');
  }
}

Uint8List _prepareProgressPixels(Uint8List raw) {
  final img.Decoder? decoder = switch (raw) {
    [0xff, 0xd8, 0xff, ...] => img.JpegDecoder(),
    [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, ...] => img.PngDecoder(),
    [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] =>
      img.WebPDecoder(),
    _ => null,
  };
  img.DecodeInfo? info;
  try {
    info = decoder?.startDecode(raw);
  } on Object {
    throw const FormatException('progress_photo_unreadable');
  }
  if (info == null ||
      info.width <= 0 ||
      info.height <= 0 ||
      info.width * info.height > 24000000) {
    throw const FormatException('progress_photo_unreadable');
  }
  img.Image? decoded;
  try {
    decoded = decoder!.decodeFrame(0);
  } on Object {
    throw const FormatException('progress_photo_unreadable');
  }
  if (decoded == null) {
    throw const FormatException('progress_photo_unreadable');
  }
  final oriented = img.bakeOrientation(decoded);
  const maxDimension = 2000;
  final longest = math.max(oriented.width, oriented.height);
  final scale = maxDimension / longest;
  final display = longest > maxDimension
      ? img.copyResize(
          oriented,
          width: math.max(1, (oriented.width * scale).round()),
          height: math.max(1, (oriented.height * scale).round()),
          interpolation: img.Interpolation.linear,
        )
      : oriented;
  return img.encodeJpg(
    privateImagePixels(display, flattenAlpha: true),
    quality: 90,
  );
}
