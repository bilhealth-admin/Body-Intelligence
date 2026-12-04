import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/environment/app_environment.dart';
import '../../../app/services/recoverable_image_picker.dart';
import '../../../core/units/measurement_units.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/database_provider.dart';
import '../../../data/database/date_keys.dart';
import '../../../shared/media/private_image_pixels.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../../shared/widgets/calendar/bil_crystal_date_picker.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../providers/weight_provider.dart';
import '../services/progress_photo_store.dart';
import 'progress_photos_copy.dart';

part 'progress_photos_album_views.dart';

final progressPhotoStoreProvider = Provider<ProgressPhotoStore>((ref) {
  final database = ref.watch(databaseProvider);
  return ProgressPhotoStore(
    ownerScope: BilRecoverableImagePicker.ownerScopeForUserId(
      database.localOwnerId,
    ),
  );
});

final progressPhotoPickerProvider = Provider<Future<XFile?> Function()>((ref) {
  return () {
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android) {
      return BilRecoverableImagePicker.instance.pickImage(
        purpose: BilImagePickerPurpose.progressPhoto,
        source: ImageSource.gallery,
        requestFullMetadata: false,
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 95,
      );
    }
    return openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Images', extensions: ['jpg', 'jpeg', 'png', 'webp']),
      ],
    );
  };
});

typedef ProgressPhotoShareFile = ({XFile copy, String filename});

final progressPhotoShareProvider =
    Provider<Future<void> Function(List<ProgressPhotoShareFile>, Rect?)>((ref) {
      return (files, origin) async {
        await SharePlus.instance.share(
          ShareParams(
            files: files.map((file) => file.copy).toList(),
            fileNameOverrides: files.map((file) => file.filename).toList(),
            sharePositionOrigin: origin,
          ),
        );
      };
    });

class ProgressPhotosPage extends ConsumerWidget {
  const ProgressPhotosPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kIsWeb) {
      return Scaffold(
        appBar: AppBar(title: Text(progressPhotosTitle(context))),
        body: Center(child: Text(progressPhotoAction(context, 'Unavailable'))),
      );
    }
    final store = ref.watch(progressPhotoStoreProvider);
    return _ProgressPhotoAlbum(key: ObjectKey(store), store: store);
  }
}

class _ProgressPhotoAlbum extends ConsumerStatefulWidget {
  const _ProgressPhotoAlbum({super.key, required this.store});
  final ProgressPhotoStore store;

  @override
  ConsumerState<_ProgressPhotoAlbum> createState() =>
      _ProgressPhotoAlbumState();
}

class _ProgressPhotoAlbumState extends ConsumerState<_ProgressPhotoAlbum> {
  late Future<List<ProgressPhoto>> _entries;
  ProgressPhotoDraftPixels? _draft;
  DateTime? _draftDate;
  bool _linkWeight = false;
  bool _busy = false;
  final _selected = <String>{};
  List<ProgressPhoto>? _comparing;
  ProgressPhotoCopy? _message;

  bool _isCurrent() =>
      mounted &&
      identical(widget.store, ref.read(progressPhotoStoreProvider)) &&
      (!AppEnvironment.supabaseRuntimeReady ||
          widget.store.ownerScope ==
              BilRecoverableImagePicker.currentOwnerScope());

  Future<List<ProgressPhoto>> _readEntries() =>
      widget.store.list(isCurrent: _isCurrent);

  @override
  void initState() {
    super.initState();
    _entries = _readEntries();
  }

  void _update(VoidCallback work) => setState(work);

  String _text(ProgressPhotoCopy label) => progressPhotoText(context, label);
  String _action(String label) => progressPhotoAction(context, label);

  Future<void> _perform(Future<void> Function() operation) async {
    if (_busy || !_isCurrent()) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await operation();
    } catch (_) {
      if (_isCurrent()) {
        setState(() => _message = ProgressPhotoCopy.photoFailure);
      }
    } finally {
      if (_isCurrent()) setState(() => _busy = false);
    }
  }

  Future<void> _choosePhoto() => _perform(() async {
    final picked = await ref.read(progressPhotoPickerProvider)();
    if (picked == null || !_isCurrent()) return;
    final draft = await widget.store.prepare(picked, isCurrent: _isCurrent);
    if (!_isCurrent()) return;
    setState(() {
      _draft = draft;
      _draftDate = DateUtils.dateOnly(DateTime.now());
      _linkWeight = false;
    });
  });

  Future<void> _chooseDate() async {
    final current = _draftDate;
    if (current == null || _busy || !_isCurrent()) return;
    final date = await showBilCrystalDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (date != null && _isCurrent()) {
      setState(() {
        _draftDate = date;
        _linkWeight = false;
      });
    }
  }

  Future<void> _savePhoto() => _perform(() async {
    final draft = _draft;
    final date = _draftDate;
    if (draft == null || date == null) return;
    final weight = _linkWeight
        ? await ref.read(weightRepositoryProvider).getForDay(date)
        : null;
    if (!_isCurrent()) return;
    if (_linkWeight && weight == null) {
      setState(() => _message = ProgressPhotoCopy.noSavedWeight);
      return;
    }
    await widget.store.add(
      draft,
      date: date,
      weightEntryUuid: weight?.uuid,
      isCurrent: _isCurrent,
    );
    if (!_isCurrent()) return;
    setState(() {
      _draft = null;
      _draftDate = null;
      _linkWeight = false;
      _entries = _readEntries();
    });
  });

  Future<bool> _confirm(
    ProgressPhotoCopy title,
    ProgressPhotoCopy explanation,
    String action,
  ) async {
    if (_busy || !_isCurrent()) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => Consumer(
        builder: (_, dialogRef, child) {
          final current =
              identical(
                widget.store,
                dialogRef.watch(progressPhotoStoreProvider),
              ) &&
              _isCurrent();
          return BilPearlMaterialAlertDialog(
            title: Text(progressPhotoText(dialog, title)),
            content: current
                ? Text(progressPhotoText(dialog, explanation))
                : null,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialog).pop(false),
                child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
              ),
              if (current)
                FilledButton(
                  key: ValueKey('progress-photo-confirm-$action'),
                  onPressed: () => Navigator.of(dialog).pop(true),
                  child: Text(progressPhotoAction(dialog, action)),
                ),
            ],
          );
        },
      ),
    );
    return confirmed == true && _isCurrent();
  }

  Future<void> _deletePhoto(ProgressPhoto photo) async {
    if (!await _confirm(
      ProgressPhotoCopy.removeTitle,
      ProgressPhotoCopy.removeBody,
      'Delete',
    )) {
      return;
    }
    await _perform(() async {
      await widget.store.delete(photo.id, isCurrent: _isCurrent);
      if (_isCurrent()) {
        setState(() {
          _selected.remove(photo.id);
          _entries = _readEntries();
        });
      }
    });
  }

  Future<void> _sharePhotos(
    List<ProgressPhoto> photos,
    BuildContext anchor,
  ) async {
    if (photos.isEmpty ||
        !await _confirm(
          ProgressPhotoCopy.shareTitle,
          ProgressPhotoCopy.shareBody,
          'Share',
        )) {
      return;
    }
    await _perform(() async {
      final files = <ProgressPhotoShareFile>[];
      for (final (index, photo) in photos.indexed) {
        final pixels = await widget.store.read(photo.id, isCurrent: _isCurrent);
        if (pixels == null) throw StateError('progress_photo_copy_unavailable');
        files.add((
          copy: XFile.fromData(pixels, mimeType: 'image/jpeg'),
          filename: 'BIL-progress-${index + 1}.jpg',
        ));
      }
      if (!_isCurrent() || !anchor.mounted) return;
      final box = anchor.findRenderObject();
      final origin = box is RenderBox && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      await ref.read(progressPhotoShareProvider)(files, origin);
    });
  }

  Future<void> _shareComparison(
    List<ProgressPhoto> photos,
    List<WeightEntry> weights,
    MeasurementSystem system,
    BuildContext anchor,
  ) async {
    if (photos.length != 2 || _busy || !_isCurrent()) return;
    var includeDate = false;
    var includeWeight = false;
    final canIncludeWeight = photos.any(
      (photo) => _linkedWeight(photo, weights, system) != null,
    );
    final direction = Directionality.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => Consumer(
        builder: (dialog, dialogRef, _) {
          final currentStore = dialogRef.watch(progressPhotoStoreProvider);
          return StatefulBuilder(
            builder: (dialog, update) {
              final current =
                  identical(widget.store, currentStore) && _isCurrent();
              return BilPearlMaterialAlertDialog(
                title: Text(
                  progressPhotoText(dialog, ProgressPhotoCopy.compare),
                ),
                content: current
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CheckboxListTile(
                            key: const Key('progress-photo-export-date'),
                            value: includeDate,
                            title: Text(
                              progressPhotoText(dialog, ProgressPhotoCopy.date),
                            ),
                            onChanged: (value) =>
                                update(() => includeDate = value == true),
                          ),
                          if (canIncludeWeight)
                            CheckboxListTile(
                              key: const Key('progress-photo-export-weight'),
                              value: includeWeight,
                              title: Text(
                                progressPhotoAction(dialog, 'Weight'),
                              ),
                              onChanged: (value) =>
                                  update(() => includeWeight = value == true),
                            ),
                        ],
                      )
                    : null,
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialog).pop(false),
                    child: Text(
                      MaterialLocalizations.of(dialog).cancelButtonLabel,
                    ),
                  ),
                  if (current)
                    FilledButton(
                      key: const ValueKey('progress-photo-confirm-Share'),
                      onPressed: () => Navigator.of(dialog).pop(true),
                      child: Text(progressPhotoAction(dialog, 'Share')),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
    if (!mounted || confirmed != true || !_isCurrent()) return;
    final dates = MaterialLocalizations.of(context);
    final panelCaptions = [
      for (final photo in photos)
        [
          if (includeDate) dates.formatMediumDate(photo.date),
          if (includeWeight)
            if (_linkedWeight(photo, weights, system) case final value?) value,
        ].join('  ·  '),
    ];

    await _perform(() async {
      final panels = <({Uint8List pixels, String caption})>[];
      for (final (index, photo) in photos.indexed) {
        final bytes = await widget.store.read(photo.id, isCurrent: _isCurrent);
        if (!_isCurrent()) return;
        if (bytes == null) throw StateError('progress_photo_copy_unavailable');
        panels.add((pixels: bytes, caption: panelCaptions[index]));
      }
      final card = await _renderProgressComparison(panels, direction);
      if (!_isCurrent() || !anchor.mounted) return;
      final box = anchor.findRenderObject();
      final origin = box is RenderBox && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      await ref.read(progressPhotoShareProvider)([
        (
          copy: XFile.fromData(card, mimeType: 'image/png'),
          filename: 'BIL-progress-comparison.png',
        ),
      ], origin);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_isCurrent()) {
      return Scaffold(
        appBar: AppBar(title: Text(progressPhotosTitle(context))),
      );
    }
    final draft = _draft;
    final comparison = _comparing;
    final weights =
        ref.watch(weightHistoryProvider).asData?.value ?? const <WeightEntry>[];
    final system =
        ref.watch(measurementSystemProvider).asData?.value ??
        MeasurementSystem.metric;
    return Scaffold(
      appBar: AppBar(
        title: Text(progressPhotosTitle(context)),
        actions: [
          if (draft == null && comparison == null)
            IconButton(
              key: const Key('progress-photo-add'),
              onPressed: _busy ? null : _choosePhoto,
              tooltip: _action('Add photo'),
              icon: const Icon(Icons.add_photo_alternate_outlined),
            ),
          if (comparison != null)
            IconButton(
              key: const Key('progress-photo-close-comparison'),
              onPressed: _busy ? null : () => setState(() => _comparing = null),
              tooltip: MaterialLocalizations.of(context).closeButtonLabel,
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_message case final message?)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Semantics(liveRegion: true, child: Text(_text(message))),
            ),
          Expanded(
            child: draft != null
                ? _draftBody(draft, weights)
                : comparison != null
                ? _comparison(comparison, weights, system)
                : _album(weights, system),
          ),
        ],
      ),
    );
  }
}
