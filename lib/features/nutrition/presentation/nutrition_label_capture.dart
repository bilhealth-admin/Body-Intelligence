import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/services/recoverable_image_picker.dart';
import '../../../app/services/runtime_permission_policy.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/database_provider.dart';
import '../../../data/repositories/food_repository.dart';
import '../../../shared/widgets/bil_camera_capture_page.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../daily_log/presentation/food_camera_permission.dart';
import '../../foods/providers/food_provider.dart';
import '../providers/nutrition_label_provider.dart';
import '../services/meal_vision_estimate_visit.dart';
import '../services/nutrition_label_service.dart';
import 'custom_food_dialog.dart';
import 'meal_vision_premium_review.dart'
    show MealVisionReviewLifetime, guardMealVisionReview;
import 'nutrition_copy.dart';
import 'nutrition_label_consent_copy.dart';

Future<Food?> showNutritionLabelCapture(
  BuildContext context,
  WidgetRef ref, {
  String? initialBarcode,
}) async {
  final database = ref.read(databaseProvider);
  final repository = ref.read(foodRepositoryProvider);
  final service = ref.read(nutritionLabelServiceProvider);
  final owner = ref.read(verifiedEntitlementOwnerIdProvider);
  final ownerVisit = ref.read(verifiedEntitlementOwnerVisitProvider);
  final visit = MealVisionEstimateVisit.capture(
    database: database,
    isCurrentDatabase: () =>
        context.mounted && identical(database, ref.read(databaseProvider)),
  );
  if (service == null || visit == null) {
    visit?.dispose();
    return null;
  }
  bool current() =>
      context.mounted &&
      visit.current &&
      identical(repository, ref.read(foodRepositoryProvider)) &&
      visit.ownerId == owner &&
      ref.read(verifiedEntitlementOwnerIdProvider) == owner &&
      ref.read(verifiedEntitlementOwnerVisitProvider) == ownerVisit;
  try {
    if (!current() ||
        !await ref.read(nutritionLabelCapabilityProvider.future) ||
        !current()) {
      return null;
    }
    if (!context.mounted) return null;
    return await Navigator.of(context).push<Food>(
      MaterialPageRoute(
        builder: (_) => guardMealVisionReview(
          lifetime: visit.lifetime,
          child: NutritionLabelCapturePage(
            service: service,
            repository: repository,
            visit: visit,
            lifetime: visit.lifetime,
            isCurrent: current,
            initialBarcode: initialBarcode,
          ),
        ),
      ),
    );
  } finally {
    visit.dispose();
  }
}

/// Separate from meal estimates: local selection -> upload disclosure ->
/// printed fields -> existing editable form. Nothing logs a meal automatically.
class NutritionLabelCapturePage extends StatefulWidget {
  const NutritionLabelCapturePage({
    super.key,
    required this.service,
    required this.repository,
    required this.visit,
    required this.lifetime,
    required this.isCurrent,
    this.initialBarcode,
    this.pickImage,
  });
  final NutritionLabelService service;
  final FoodRepository repository;
  final Object visit;
  final MealVisionReviewLifetime lifetime;
  final bool Function() isCurrent;
  final String? initialBarcode;
  final Future<XFile?> Function(ImageSource source)? pickImage;
  @override
  State<NutritionLabelCapturePage> createState() =>
      _NutritionLabelCapturePageState();
}

class _NutritionLabelCapturePageState extends State<NutritionLabelCapturePage> {
  final _files = <XFile>[];
  PreparedNutritionLabelRequest? _request;
  NutritionLabelConsent? _consent;
  bool _busy = false;
  bool _working = false;
  bool _expired = false;
  String? _error;
  bool get _current =>
      mounted && widget.lifetime.isActive && widget.isCurrent();
  String text(String en, String ar) => nutritionText(context, en, ar);

  Future<XFile?> _gallery() =>
      widget.pickImage?.call(ImageSource.gallery) ??
      BilRecoverableImagePicker.instance.pickImage(
        purpose: BilImagePickerPurpose.nutritionLabel,
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );

  Future<void> _pick(ImageSource source) async {
    if (!_current || _busy || _files.length >= 2) return;
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      XFile? image;
      if (source == ImageSource.gallery) {
        image = await _gallery();
      } else if (widget.pickImage != null) {
        image = await widget.pickImage!(source);
      } else {
        final permission = await requestFoodCameraPermission(
          context,
          policy: const BilRuntimePermissionPolicy(),
          isCurrent: () => _current,
          galleryLabel: text('Choose label photo', 'اختر صورة الملصق'),
        );
        if (!mounted || !_current) return;
        if (permission == FoodCameraPermissionResult.gallery) {
          image = await _gallery();
        } else if (permission == FoodCameraPermissionResult.camera) {
          final title = text(
            'Photograph nutrition label',
            'صوّر الملصق الغذائي',
          );
          final capture = text('Take photo', 'التقط صورة');
          image = await Navigator.of(context).push<XFile>(
            MaterialPageRoute(
              builder: (_) => guardMealVisionReview(
                lifetime: widget.lifetime,
                child: BilCameraCapturePage(
                  title: title,
                  captureLabel: capture,
                ),
              ),
            ),
          );
        }
      }
      if (!_current || image == null) return;
      final files = [..._files, image];
      final request = await widget.service.prepare(
        files,
        locale: locale,
        isCurrent: () => _current,
      );
      if (!_current) return;
      setState(() {
        _files.add(image!);
        _request = request;
        _consent = null;
        _expired = false;
      });
    } on Object {
      if (_current) {
        setState(
          () => _error = text(
            'This photo could not be prepared. Choose a clear JPEG, PNG or WebP label photo, or enter values manually.',
            'تعذر تجهيز الصورة. اختر صورة واضحة للملصق بصيغة JPEG أو PNG أو WebP، أو أدخل القيم يدويًا.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(int index) async {
    if (!_current || _busy) return;
    final files = [..._files]..removeAt(index);
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final request = files.isEmpty
          ? null
          : await widget.service.prepare(
              files,
              locale: locale,
              isCurrent: () => _current,
            );
      if (!_current) return;
      setState(() {
        _files
          ..clear()
          ..addAll(files);
        _request = request;
        _consent = null;
        _expired = false;
      });
    } on Object {
      if (_current) {
        setState(
          () => _error = text(
            'Could not change these photos. Try again.',
            'تعذر تغيير الصور. حاول مجددًا.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _disclosure() => showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialog) => guardMealVisionReview(
      lifetime: widget.lifetime,
      child: BilPearlMaterialAlertDialog(
        scrollable: true,
        title: Text(
          text(
            'Send label photos to Google Gemini?',
            'إرسال صور الملصق إلى Google Gemini؟',
          ),
        ),
        content: Text(
          text(nutritionLabelConsentEnglish, nutritionLabelConsentArabic),
        ),
        actions: [
          TextButton(
            key: const Key('label-upload-decline'),
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(text("Don't allow", 'عدم السماح')),
          ),
          FilledButton(
            key: const Key('label-upload-allow'),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(text('Allow label upload', 'السماح بإرسال الملصق')),
          ),
        ],
      ),
    ),
  );

  Future<void> _read() async {
    final request = _request;
    if (!_current || _busy || _expired || request == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_consent == null) {
        if (await _disclosure() != true || !_current) return;
        setState(() => _working = true);
        _consent = await widget.service.consent(
          visit: widget.visit,
          isCurrent: () => _current,
        );
      }
      if (!_current) return;
      final consent = _consent;
      if (consent == null) {
        throw const NutritionLabelException(NutritionLabelFailure.consent);
      }
      setState(() => _working = true);
      final draft = await widget.service.read(
        request,
        consent: consent,
        visit: widget.visit,
        isCurrent: () => _current,
      );
      if (!mounted || !_current) return;
      setState(() => _working = false);
      final food = await showCreateCustomFoodDialog(
        context,
        repository: widget.repository,
        isCurrent: () => _current,
        initialBarcode: widget.initialBarcode,
        lockBarcode: widget.initialBarcode != null,
        initialLabelDraft: draft,
        labelPreview: NutritionLabelPreview(images: request.previews),
        labelLifetime: widget.lifetime,
      );
      if (mounted && _current && food != null) Navigator.pop(context, food);
    } on NutritionLabelException catch (error) {
      if (_current) {
        setState(() {
          _expired = error.failure == NutritionLabelFailure.requestExpired;
          _error = _expired
              ? text(
                  'This reading request has expired. Start a new reading of these photos, or enter the label manually.',
                  'انتهت صلاحية طلب القراءة. ابدأ قراءة جديدة لهذه الصور أو أدخل الملصق يدويًا.',
                )
              : text(
                  'The label could not be read. Your photos are kept here. Retry or enter the printed values manually.',
                  'تعذرت قراءة الملصق. صورك محفوظة هنا. أعد المحاولة أو أدخل القيم المطبوعة يدويًا.',
                );
        });
      }
    } on Object {
      if (_current) {
        setState(
          () => _error = text(
            'The label could not be read. Your photos are kept here. Retry or enter the printed values manually.',
            'تعذرت قراءة الملصق. صورك محفوظة هنا. أعد المحاولة أو أدخل القيم المطبوعة يدويًا.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _working = false;
        });
      }
    }
  }

  Future<void> _manual() async {
    if (!_current || _busy) return;
    final food = await showCreateCustomFoodDialog(
      context,
      repository: widget.repository,
      isCurrent: () => _current,
      initialBarcode: widget.initialBarcode,
      lockBarcode: widget.initialBarcode != null,
      reviewProductLabel: true,
      reviewPrintedLabelNutrition: true,
      labelPreview: _request == null
          ? null
          : NutritionLabelPreview(images: _request!.previews),
      labelLifetime: widget.lifetime,
    );
    if (mounted && _current && food != null) Navigator.pop(context, food);
  }

  Future<void> _restart() async {
    if (!_current || _busy || !_expired) return;
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    setState(() => _busy = true);
    try {
      final next = await widget.service.prepare(
        _files,
        locale: locale,
        isCurrent: () => _current,
      );
      if (!_current) return;
      setState(() {
        _request = next;
        _consent = null;
        _expired = false;
        _error = null;
      });
    } on Object {
      // The old request remains terminal until a fresh local draft is ready.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    // Drop only this visit's local references. Gallery originals are not ours.
    _files.clear();
    _request = null;
    _consent = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(text('Read nutrition label', 'قراءة الملصق الغذائي')),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          text(
            'Use clear photos of the printed label, including its column headings and units. Add a second overlapping photo if needed. Review before sending.',
            'استخدم صورًا واضحة للملصق المطبوع تشمل عناوين الأعمدة والوحدات. أضف صورة ثانية متداخلة عند الحاجة. راجع الصور قبل الإرسال.',
          ),
        ),
        const SizedBox(height: 16),
        if (_request != null)
          for (var index = 0; index < _request!.previews.length; index++) ...[
            Image.memory(
              _request!.previews[index],
              height: 200,
              fit: BoxFit.contain,
            ),
            TextButton.icon(
              onPressed: _busy ? null : () => _remove(index),
              icon: const Icon(Icons.delete_outline),
              label: Text(text('Remove photo', 'حذف الصورة')),
            ),
          ],
        if (_files.length < 2) ...[
          OutlinedButton.icon(
            key: const Key('label-take-photo'),
            onPressed: _busy ? null : () => _pick(ImageSource.camera),
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(text('Photograph label', 'تصوير الملصق')),
          ),
          OutlinedButton.icon(
            key: const Key('label-choose-photo'),
            onPressed: _busy ? null : () => _pick(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(text('Choose label photo', 'اختيار صورة الملصق')),
          ),
        ],
        if (_error != null) Text(_error!, key: const Key('label-read-error')),
        if (_working)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: CircularProgressIndicator(),
            ),
          ),
        FilledButton(
          key: const Key('label-read-photo'),
          onPressed: _busy || _expired || _request == null ? null : _read,
          child: Text(text('Read printed values', 'قراءة القيم المطبوعة')),
        ),
        if (_expired)
          OutlinedButton(
            key: const Key('label-restart-read'),
            onPressed: _busy ? null : _restart,
            child: Text(
              text('Start a new label reading', 'بدء قراءة جديدة للملصق'),
            ),
          ),
        TextButton(
          key: const Key('label-enter-manually'),
          onPressed: _busy ? null : _manual,
          child: Text(
            text('Enter label values manually', 'إدخال قيم الملصق يدويًا'),
          ),
        ),
      ],
    ),
  );
}

class NutritionLabelPreview extends StatelessWidget {
  const NutritionLabelPreview({super.key, required this.images});
  final List<Uint8List> images;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final image in images)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SizedBox(
            height: 180,
            child: InteractiveViewer(
              child: Image.memory(image, fit: BoxFit.contain),
            ),
          ),
        ),
    ],
  );
}
