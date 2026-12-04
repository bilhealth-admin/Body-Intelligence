import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr/qr.dart';
import 'package:share_plus/share_plus.dart';

import '../../../shared/widgets/bil_pearl_material.dart';
import '../../nutrition/presentation/nutrition_entry_fields.dart';
import '../domain/trusted_recipe.dart';
import '../providers/recipe_share_providers.dart';
import '../services/recipe_share_client.dart';
import '../services/recipe_share_owner_store.dart';

class RecipeShareOwnerPage extends ConsumerStatefulWidget {
  const RecipeShareOwnerPage({required this.store, this.selected, super.key});

  final RecipeShareOwnerStore store;
  final SavedTrustedRecipe? selected;

  @override
  ConsumerState<RecipeShareOwnerPage> createState() =>
      _RecipeShareOwnerPageState();
}

class _RecipeShareOwnerPageState extends ConsumerState<RecipeShareOwnerPage> {
  List<RecipeShareReceipt> _local = const [];
  List<RecipeShareRemote> _remote = const [];
  String? _next;
  String? _message;
  bool _busy = false;
  bool _retired = false;

  bool get _current =>
      mounted &&
      !_retired &&
      identical(widget.store, ref.read(recipeShareOwnerProvider)) &&
      widget.store.isCurrent;

  String _copy(String en, String ar) => nutritionEntryText(context, en, ar);

  @override
  void initState() {
    super.initState();
    _perform(_refresh);
  }

  Future<void> _refresh({String? after}) async {
    final local = await widget.store.load();
    if (!_current) return;
    setState(() => _local = local);
    final remote = await widget.store.listRemote(after: after);
    if (!_current) return;
    final checkedLocal = await widget.store.load();
    if (!_current) return;
    setState(() {
      _local = checkedLocal;
      _remote = {
        if (after != null)
          for (final row in _remote) row.id: row,
        for (final row in remote.shares) row.id: row,
      }.values.toList(growable: false);
      _next = remote.next;
    });
  }

  Future<void> _perform(Future<void> Function() operation) async {
    if (!_current || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await operation();
    } on RecipeShareException catch (failure) {
      if (!_current) return;
      // A lost response may already have created the link. Recover its
      // original operation from the device rather than minting another link.
      try {
        final local = await widget.store.load();
        if (_current) setState(() => _local = local);
      } on Object {
        // Keep the last verified view and expose a generic retry below.
      }
      if (!_current) return;
      setState(
        () => _message = switch (failure.reason) {
          RecipeShareFailure.capacity => _copy(
            'Revoke an old link or retry a pending link before creating another.',
            'ألغِ رابطًا قديمًا أو أعد محاولة رابط معلّق قبل إنشاء آخر.',
          ),
          RecipeShareFailure.invalid => _copy(
            'Could not share this recipe. Reopen it from My recipes.',
            'تعذّرت مشاركة هذه الوصفة. أعد فتحها من وصفاتي.',
          ),
          RecipeShareFailure.requestRetired => _copy(
            'This link has expired or was revoked. You can create a new link from My recipes.',
            'انتهت صلاحية هذا الرابط أو أُلغي. يمكنك إنشاء رابط جديد من «وصفاتي».',
          ),
          _ => _copy(
            'Could not update recipe links. Try again.',
            'تعذّر تحديث روابط الوصفات. حاول مرة أخرى.',
          ),
        },
      );
    } on Object {
      if (_current) {
        setState(
          () => _message = _copy(
            'Could not update recipe links. Try again.',
            'تعذّر تحديث روابط الوصفات. حاول مرة أخرى.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create(SavedTrustedRecipe selected) => _perform(() async {
    final receipt = await widget.store.create(selected);
    if (!_current) return;
    await _showLink(receipt);
    if (_current) await _refresh();
  });

  Future<void> _retry(RecipeShareReceipt pending) => _perform(() async {
    final receipt = await widget.store.retry(pending.requestId);
    if (!_current) return;
    await _showLink(receipt);
    if (_current) await _refresh();
  });

  Future<void> _revoke(String id) async {
    if (!_current || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => BilPearlMaterialAlertDialog(
        title: Text(_copy('Revoke recipe link?', 'هل تلغي رابط الوصفة؟')),
        content: Text(
          _copy(
            'The link and QR code will stop opening the recipe. Copies people already saved will remain with them.',
            'سيتوقّف الرابط ورمز QR عن فتح الوصفة. النسخ التي حفظها الآخرون ستبقى لديهم.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_copy('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_copy('Revoke link', 'إلغاء الرابط')),
          ),
        ],
      ),
    );
    if (confirmed != true || !_current) return;
    await _perform(() async {
      await widget.store.revoke(id);
      if (!_current) return;
      setState(() => _remote = _remote.where((item) => item.id != id).toList());
      await _refresh();
    });
  }

  Future<void> _showLink(
    RecipeShareReceipt receipt, {
    DateTime? expiresAt,
  }) async {
    if (!_current || receipt.remoteId == null) return;
    if (expiresAt != null && !expiresAt.isAfter(DateTime.now())) return;
    final uri = receipt.link.url(widget.store.client.configuration);
    await showDialog<void>(
      context: context,
      builder: (context) => Consumer(
        builder: (dialogContext, ref, _) {
          final current =
              identical(widget.store, ref.watch(recipeShareOwnerProvider)) &&
              widget.store.isCurrent;
          return BilPearlMaterialAlertDialog(
            title: Text(_copy('Recipe link', 'رابط الوصفة')),
            content: current
                ? SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 180),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: Semantics(
                              label: _copy('Recipe QR code', 'رمز QR للوصفة'),
                              image: true,
                              child: CustomPaint(
                                painter: _RecipeShareQr(uri.toString()),
                              ),
                            ),
                          ),
                        ),
                        Text(
                          _copy(
                            'Anyone with this link can view the recipe for up to 30 days. You can revoke it earlier.',
                            'يمكن لمن معه الرابط عرض الوصفة لمدة تصل إلى ٣٠ يومًا، ويمكنك إلغاؤه قبل ذلك.',
                          ),
                        ),
                      ],
                    ),
                  )
                : Text(_copy('Account changed.', 'تغيّر الحساب.')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(_copy('Close', 'إغلاق')),
              ),
              if (current)
                TextButton(
                  onPressed: () async {
                    if (!_current ||
                        (expiresAt != null &&
                            !expiresAt.isAfter(DateTime.now()))) {
                      return;
                    }
                    try {
                      await Clipboard.setData(
                        ClipboardData(text: uri.toString()),
                      );
                      if (dialogContext.mounted && _current) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              _copy('Link copied.', 'نُسخ الرابط.'),
                            ),
                          ),
                        );
                      }
                    } on Object {
                      if (dialogContext.mounted && _current) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              _copy(
                                'Could not copy the link.',
                                'تعذّر نسخ الرابط.',
                              ),
                            ),
                          ),
                        );
                      }
                    }
                  },
                  child: Text(_copy('Copy link', 'نسخ الرابط')),
                ),
              if (current)
                Builder(
                  builder: (buttonContext) => FilledButton(
                    onPressed: () async {
                      if (!_current ||
                          (expiresAt != null &&
                              !expiresAt.isAfter(DateTime.now()))) {
                        return;
                      }
                      try {
                        final box =
                            buttonContext.findRenderObject() as RenderBox;
                        await SharePlus.instance.share(
                          ShareParams(
                            text: uri.toString(),
                            sharePositionOrigin:
                                box.localToGlobal(Offset.zero) & box.size,
                          ),
                        );
                      } on Object {
                        if (dialogContext.mounted && _current) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                _copy(
                                  'Could not open sharing.',
                                  'تعذّر فتح المشاركة.',
                                ),
                              ),
                            ),
                          );
                        }
                      }
                    },
                    child: Text(_copy('Share', 'مشاركة')),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(recipeShareOwnerProvider, (_, next) {
      if (!identical(next, widget.store)) setState(() => _retired = true);
    });
    final ownedLocally = {
      for (final item in _local)
        if (item.remoteId != null) item.remoteId!: item,
    };
    final visibleRemote = {
      for (final item in ownedLocally.values) item.remoteId!: item.name,
      for (final item in _remote) item.id: item.name,
    };
    final serverExpiresAt = {
      for (final item in _remote) item.id: item.expiresAt,
    };
    final selected = widget.selected;
    return Scaffold(
      appBar: AppBar(title: Text(_copy('Recipe links', 'روابط الوصفات'))),
      body: SafeArea(
        child: !_current
            ? Center(
                child: Text(
                  _copy(
                    'Account changed. Reopen your recipe links.',
                    'تغيّر الحساب. أعد فتح روابط وصفاتك.',
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (selected != null) ...[
                    Text(
                      selected.recipe.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      _copy(
                        'Anyone with the link can view this recipe, including ingredients, directions and available nutrition. The link expires after 30 days unless you revoke it sooner. Copies already saved by recipients will remain with them.',
                        'يمكن لمن معه الرابط عرض المكوّنات وطريقة التحضير والقيم الغذائية المتاحة. ينتهي الرابط بعد ٣٠ يومًا أو عند إلغائه قبل ذلك. تبقى النسخ التي حفظها المستلمون.',
                      ),
                    ),
                    FilledButton(
                      onPressed: _busy ? null : () => _create(selected),
                      child: Text(
                        _copy(
                          'Create 30-day recipe link',
                          'إنشاء رابط وصفة لمدة ٣٠ يومًا',
                        ),
                      ),
                    ),
                  ],
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: LinearProgressIndicator(),
                    ),
                  if (_message != null)
                    Text(
                      _message!,
                      key: const Key('recipe-share-owner-result'),
                    ),
                  for (final item in _local.where((row) => row.pending != null))
                    ListTile(
                      title: Text(item.name),
                      subtitle: Text(
                        _copy(
                          'Link confirmation pending',
                          'تأكيد الرابط معلّق',
                        ),
                      ),
                      trailing: TextButton(
                        onPressed: _busy ? null : () => _retry(item),
                        child: Text(_copy('Retry', 'إعادة المحاولة')),
                      ),
                    ),
                  for (final MapEntry(key: id, value: name)
                      in visibleRemote.entries)
                    ListTile(
                      title: Text(name),
                      subtitle: switch (serverExpiresAt[id]) {
                        final DateTime expiry => Text(_expiresLabel(expiry)),
                        null => Text(
                          _copy(
                            'Refresh links to confirm availability',
                            'حدّث الروابط لتأكيد الإتاحة',
                          ),
                        ),
                      },
                      onTap:
                          _busy ||
                              !ownedLocally.containsKey(id) ||
                              serverExpiresAt[id]?.isAfter(DateTime.now()) !=
                                  true
                          ? null
                          : () => _showLink(
                              ownedLocally[id]!,
                              expiresAt: serverExpiresAt[id],
                            ),
                      trailing: TextButton(
                        onPressed: _busy ? null : () => _revoke(id),
                        child: Text(_copy('Revoke link', 'إلغاء الرابط')),
                      ),
                    ),
                  if (!_busy &&
                      _message == null &&
                      _local.isEmpty &&
                      _remote.isEmpty)
                    Text(
                      _copy(
                        'No active recipe links.',
                        'لا توجد روابط وصفات نشطة.',
                      ),
                    ),
                  if (_next case final String cursor)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _perform(() => _refresh(after: cursor)),
                      child: Text(_copy('Load more', 'عرض المزيد')),
                    ),
                  TextButton(
                    onPressed: _busy ? null : () => _perform(_refresh),
                    child: Text(_copy('Refresh links', 'تحديث الروابط')),
                  ),
                ],
              ),
      ),
    );
  }

  String _expiresLabel(DateTime expiresAt) {
    final local = MaterialLocalizations.of(context);
    final date = local.formatMediumDate(expiresAt.toLocal());
    final time = local.formatTimeOfDay(
      TimeOfDay.fromDateTime(expiresAt.toLocal()),
    );
    return _copy('Expires $date at $time', 'ينتهي $date الساعة $time');
  }
}

class _RecipeShareQr extends CustomPainter {
  _RecipeShareQr(this._value)
    : _image = QrImage(
        QrCode.fromData(data: _value, errorCorrectLevel: QrErrorCorrectLevel.M),
      );

  final String _value;
  final QrImage _image;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final cell = size.shortestSide / (_image.moduleCount + 8);
    final ink = Paint()..color = const Color(0xFF101828);
    for (var row = 0; row < _image.moduleCount; row++) {
      for (var col = 0; col < _image.moduleCount; col++) {
        if (!_image.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (col + 4) * cell,
            (row + 4) * cell,
            cell + .1,
            cell + .1,
          ),
          ink,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RecipeShareQr oldDelegate) =>
      oldDelegate._value != _value;
}
