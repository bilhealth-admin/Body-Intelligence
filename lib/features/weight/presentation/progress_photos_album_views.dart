part of 'progress_photos_page.dart';

extension _ProgressPhotoAlbumViews on _ProgressPhotoAlbumState {
  Widget _draftBody(ProgressPhotoDraftPixels draft, List<WeightEntry> weights) {
    final date = _draftDate!;
    final weight = weights
        .where((row) => row.dayKey == dayKeyFor(date))
        .firstOrNull;
    return ListView(
      key: const Key('progress-photo-draft'),
      padding: const EdgeInsets.all(16),
      children: [
        SizedBox(
          height: 240,
          child: _PrivateProgressPixels(bytes: draft.bytes),
        ),
        ListTile(
          key: const Key('progress-photo-date'),
          leading: const Icon(Icons.calendar_today_outlined),
          title: Text(_text(ProgressPhotoCopy.date)),
          subtitle: Text(
            MaterialLocalizations.of(context).formatFullDate(date),
          ),
          onTap: _busy ? null : _chooseDate,
        ),
        if (weight != null)
          CheckboxListTile(
            key: const Key('progress-photo-link-weight'),
            value: _linkWeight,
            onChanged: _busy
                ? null
                : (value) => _update(() => _linkWeight = value == true),
            title: Text(_text(ProgressPhotoCopy.linkSavedWeight)),
          ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              key: const Key('progress-photo-discard-draft'),
              onPressed: _busy
                  ? null
                  : () => _update(() {
                      _draft = null;
                      _draftDate = null;
                      _message = null;
                    }),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              key: const Key('progress-photo-save-draft'),
              onPressed: _busy ? null : _savePhoto,
              child: Text(_action('Save')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _album(List<WeightEntry> weights, MeasurementSystem system) =>
      FutureBuilder<List<ProgressPhoto>>(
        future: _entries,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => _update(() => _entries = _readEntries()),
                child: Text(_action('Try again')),
              ),
            );
          }
          final entries = snapshot.data;
          if (entries == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (entries.isEmpty) {
            return Center(child: Text(_text(ProgressPhotoCopy.empty)));
          }
          final selected =
              entries
                  .where(
                    (photo) => photo.available && _selected.contains(photo.id),
                  )
                  .toList()
                ..sort((a, b) => a.date.compareTo(b.date));
          return Column(
            children: [
              if (selected.length == 2 &&
                  !DateUtils.isSameDay(selected.first.date, selected.last.date))
                TextButton(
                  key: const Key('progress-photo-compare'),
                  onPressed: _busy
                      ? null
                      : () => _update(() => _comparing = selected),
                  child: Text(_text(ProgressPhotoCopy.compare)),
                ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: entries.length,
                  itemBuilder: (context, index) =>
                      _tile(entries[index], weights, system),
                ),
              ),
            ],
          );
        },
      );

  Widget _tile(
    ProgressPhoto photo,
    List<WeightEntry> weights,
    MeasurementSystem system,
  ) {
    final date = MaterialLocalizations.of(context).formatMediumDate(photo.date);
    final weight = _linkedWeight(photo, weights, system);
    final selected = _selected.contains(photo.id);
    return BilPearlMaterialCard(
      key: ValueKey(photo.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            key: ValueKey('progress-photo-select-${photo.id}'),
            controlAffinity: ListTileControlAffinity.leading,
            secondary: photo.available
                ? SizedBox(width: 44, height: 48, child: _preview(photo))
                : null,
            value: selected,
            title: Text(date),
            subtitle: photo.available
                ? (weight == null ? null : Text(weight))
                : Text(_text(ProgressPhotoCopy.missing)),
            onChanged:
                photo.available && !_busy && (_selected.length < 2 || selected)
                ? (value) => _update(
                    () => value == true
                        ? _selected.add(photo.id)
                        : _selected.remove(photo.id),
                  )
                : null,
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              children: [
                if (photo.available)
                  Builder(
                    builder: (anchor) => IconButton(
                      key: ValueKey('progress-photo-share-${photo.id}'),
                      tooltip: _action('Share'),
                      onPressed: _busy
                          ? null
                          : () => _sharePhotos([photo], anchor),
                      icon: const Icon(Icons.ios_share_outlined),
                    ),
                  ),
                IconButton(
                  key: ValueKey('progress-photo-delete-${photo.id}'),
                  tooltip: _action('Delete'),
                  onPressed: _busy ? null : () => _deletePhoto(photo),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _comparison(
    List<ProgressPhoto> photos,
    List<WeightEntry> weights,
    MeasurementSystem system,
  ) => Column(
    key: const Key('progress-photo-comparison'),
    children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (index, photo) in photos.indexed) ...[
                      if (index > 0) const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _text(
                                index == 0
                                    ? ProgressPhotoCopy.earlier
                                    : ProgressPhotoCopy.later,
                              ),
                            ),
                            Text(
                              MaterialLocalizations.of(
                                context,
                              ).formatMediumDate(photo.date),
                            ),
                            if (_linkedWeight(photo, weights, system)
                                case final weight?)
                              Text(weight),
                            AspectRatio(
                              aspectRatio: .75,
                              child: _preview(photo),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      SafeArea(
        top: false,
        child: Builder(
          builder: (anchor) => TextButton.icon(
            key: const Key('progress-photo-share-comparison'),
            onPressed: _busy
                ? null
                : () => _shareComparison(photos, weights, system, anchor),
            label: Text(_action('Share')),
            icon: const Icon(Icons.ios_share_outlined),
          ),
        ),
      ),
    ],
  );

  Widget _preview(ProgressPhoto photo) => _ProgressPhotoPreview(
    key: ValueKey(photo.id),
    store: widget.store,
    photo: photo,
    isCurrent: _isCurrent,
  );

  String? _linkedWeight(
    ProgressPhoto photo,
    List<WeightEntry> weights,
    MeasurementSystem system,
  ) {
    final linked = photo.weightEntryUuid;
    if (linked == null) return null;
    final actual = weights
        .where(
          (row) => row.uuid == linked && row.dayKey == dayKeyFor(photo.date),
        )
        .firstOrNull;
    if (actual == null) return null;
    final value = NumberFormat.decimalPatternDigits(
      locale: Localizations.localeOf(context).toString(),
      decimalDigits: 1,
    ).format(UnitConverter.weightFromKg(actual.weight, system));
    return '$value ${UnitConverter.weightUnit(system)}';
  }
}

Future<Uint8List> _renderProgressComparison(
  List<({Uint8List pixels, String caption})> panels,
  ui.TextDirection direction,
) async {
  const panelWidth = 468;
  const panelHeight = 568;
  const margin = 24;
  const width = panelWidth * 2 + margin * 3;
  final captionHeight = panels.any((panel) => panel.caption.isNotEmpty)
      ? 56
      : 0;
  final height = panelHeight + margin * 2 + captionHeight;
  final images = <ui.Image>[];
  try {
    for (final panel in panels) {
      final codec = await ui.instantiateImageCodec(
        panel.pixels,
        targetWidth: panelWidth,
        allowUpscaling: false,
      );
      try {
        images.add((await codec.getNextFrame()).image);
      } finally {
        codec.dispose();
      }
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(const Color(0xFFF5F5F8), BlendMode.src);
    for (final (index, image) in images.indexed) {
      final column = direction == ui.TextDirection.rtl ? 1 - index : index;
      final x = (margin + column * (panelWidth + margin)).toDouble();
      final frame = Rect.fromLTWH(
        x,
        margin.toDouble(),
        panelWidth.toDouble(),
        panelHeight.toDouble(),
      );
      canvas.drawRect(frame, Paint()..color = const Color(0xFFE4EAF0));
      final sourceSize = Size(image.width.toDouble(), image.height.toDouble());
      final fitting = applyBoxFit(BoxFit.contain, sourceSize, frame.size);
      canvas.drawImageRect(
        image,
        Offset.zero & sourceSize,
        Alignment.center.inscribe(fitting.destination, frame),
        Paint()..filterQuality = FilterQuality.medium,
      );

      if (panels[index].caption.isEmpty) continue;
      final caption = TextPainter(
        text: TextSpan(
          text: panels[index].caption,
          style: const TextStyle(color: Color(0xFF182A3B), fontSize: 24),
        ),
        textDirection: direction,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: frame.width);
      caption.paint(
        canvas,
        Offset(
          frame.left + (frame.width - caption.width) / 2,
          frame.bottom + 10,
        ),
      );
      caption.dispose();
    }

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null)
          throw StateError('progress_photo_comparison_encoding');
        final encoded = bytes.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
        if (imageBytesAreMetadataFree(encoded)) return encoded;
        final decoded = img.decodePng(encoded);
        if (decoded == null)
          throw StateError('progress_photo_comparison_decoding');
        return img.encodePng(privateImagePixels(decoded, flattenAlpha: true));
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  } finally {
    for (final image in images) {
      image.dispose();
    }
  }
}

class _ProgressPhotoPreview extends StatefulWidget {
  const _ProgressPhotoPreview({
    super.key,
    required this.store,
    required this.photo,
    required this.isCurrent,
  });
  final ProgressPhotoStore store;
  final ProgressPhoto photo;
  final bool Function() isCurrent;

  @override
  State<_ProgressPhotoPreview> createState() => _ProgressPhotoPreviewState();
}

class _ProgressPhotoPreviewState extends State<_ProgressPhotoPreview> {
  late final Future<Uint8List?> _bytes = widget.store.read(
    widget.photo.id,
    isCurrent: widget.isCurrent,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      final bytes = snapshot.data;
      if (bytes == null || !widget.isCurrent()) {
        return const Center(child: Icon(Icons.broken_image_outlined));
      }
      return _PrivateProgressPixels(bytes: bytes);
    },
  );
}

class _PrivateProgressPixels extends StatefulWidget {
  const _PrivateProgressPixels({required this.bytes});
  final Uint8List bytes;

  @override
  State<_PrivateProgressPixels> createState() => _PrivateProgressPixelsState();
}

class _PrivateProgressPixelsState extends State<_PrivateProgressPixels> {
  late ImageProvider _image = MemoryImage(widget.bytes);

  @override
  void didUpdateWidget(_PrivateProgressPixels oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.bytes, oldWidget.bytes)) {
      _image.evict();
      _image = MemoryImage(widget.bytes);
    }
  }

  @override
  void dispose() {
    _image.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Image(
    image: _image,
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) =>
        const Center(child: Icon(Icons.broken_image_outlined)),
  );
}
