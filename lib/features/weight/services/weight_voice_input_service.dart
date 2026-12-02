import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/runtime_copy_check_in.dart';
import '../../../app/localization/runtime_copy_meal_voice.dart';
import '../../../app/localization/runtime_copy_voice_status.dart';
import '../../../app/services/runtime_permission_policy.dart';
import '../../../core/units/measurement_units.dart';
import '../../../shared/widgets/bil_permission_content.dart';
import '../../../shared/widgets/bil_pearl_alert_dialog.dart';
import '../../../shared/widgets/bil_permission_recovery_dialog.dart';
import '../../nutrition/services/bil_speech_to_text.dart';
import '../../nutrition/services/meal_voice_session.dart';
import '../../nutrition/presentation/bil_meal_voice_session_panel.dart';
import '../../nutrition/presentation/bil_meal_voice_capture_dialog.dart';
import 'spoken_weight_parser.dart';

export 'spoken_weight_parser.dart';

enum _WeightInputAction { listen, type, settings }

typedef WeightVoicePermissionGate = Future<bool> Function(BuildContext context);

@visibleForTesting
({BilRuntimeCapability capability, BilRuntimePermissionState state})
weightVoiceEffectivePermission({
  required TargetPlatform platform,
  required BilRuntimePermissionState microphoneState,
  BilRuntimePermissionState? speechRecognitionState,
}) {
  final usesSpeechRecognition =
      platform == TargetPlatform.iOS &&
      microphoneState == BilRuntimePermissionState.granted;
  return (
    capability: usesSpeechRecognition
        ? BilRuntimeCapability.speechRecognition
        : BilRuntimeCapability.microphone,
    state: usesSpeechRecognition
        ? speechRecognitionState ?? BilRuntimePermissionState.denied
        : microphoneState,
  );
}

@visibleForTesting
String weightVoiceSettingsRecoverySource(BilRuntimeCapability capability) =>
    capability == BilRuntimeCapability.speechRecognition
    ? 'Speech recognition access is off. Enable it in system settings to add weight by voice; manual entry remains available.'
    : 'Microphone access is off. Enable it in system settings to add weight by voice; manual entry remains available.';

/// Captures a multilingual transcript and returns a reviewed value only.
/// Saving remains the responsibility of the surrounding weight dialog.
final class WeightVoiceInputService {
  WeightVoiceInputService(this._speech, {this.permissionGate});

  final SpeechToText _speech;
  @visibleForTesting
  final WeightVoicePermissionGate? permissionGate;

  Future<SpokenWeightCandidate?> capture({
    required BuildContext context,
    required MeasurementSystem fallbackSystem,
  }) async {
    if (!VoiceCaptureLease.acquire(this)) return null;
    MealVoiceSession? session;
    try {
      if (!await _speech.systemSpeechDisclosure.authorize(
        context,
        use: BilSpeechUse.weight,
      )) {
        return null;
      }
      if (!context.mounted) return null;
      final gate = permissionGate;
      if (gate == null) {
        final action = await _ensurePermission(context);
        if (!context.mounted || action == null) return null;
        if (action == _WeightInputAction.type) {
          return await _typeWeight(context, fallbackSystem);
        }
      } else if (!await gate(context) || !context.mounted) {
        return null;
      }
      var reviewUnit = fallbackSystem == MeasurementSystem.metric
          ? SpokenWeightUnit.kilograms
          : SpokenWeightUnit.pounds;
      final interfaceLocale = Localizations.localeOf(context).toLanguageTag();
      var recognizedLocale = interfaceLocale;
      final model = MealVoiceSession(
        speech: _speech,
        appLocale: interfaceLocale,
        deviceLocale: WidgetsBinding.instance.platformDispatcher.locale
            .toLanguageTag(),
        optionsForLocales: (locales) {
          final allowed = _releaseSpeechLocales(
            locales
                .map((locale) => locale.localeId)
                .where((locale) => locale.trim().isNotEmpty)
                .toList(growable: false),
          );
          return SpeechListenOptions(
            localeId: _preferredSpeechLocale(allowed, interfaceLocale),
            listenFor: const Duration(seconds: 20),
            pauseFor: const Duration(seconds: 3),
            listenMode: ListenMode.confirmation,
            partialResults: true,
            cancelOnError: true,
            autoDetectLanguage: true,
            allowedLocaleIds: allowed,
          );
        },
        reviewTextForResult: (result) {
          recognizedLocale = result.localeId?.trim().isNotEmpty == true
              ? result.localeId!.trim()
              : interfaceLocale;
          final parsed = SpokenWeightParser.parse(
            result.recognizedWords,
            fallbackSystem: fallbackSystem,
            localeTag: recognizedLocale,
          );
          if (parsed != null) reviewUnit = parsed.unit;
          // Only a real parsed number enters the editor; an unrecognized phrase
          // never invents a value. Manual edits use the displayed review unit.
          return parsed == null ? '' : _formatReviewedNumber(parsed.value);
        },
      );
      session = model;
      SpokenWeightCandidate? accepted;
      final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => BilMealVoiceSessionPanel(
          session: model,
          builder: (context) {
            final reviewSystem = reviewUnit == SpokenWeightUnit.kilograms
                ? MeasurementSystem.metric
                : MeasurementSystem.imperial;
            final candidate = SpokenWeightParser.parse(
              model.editor.text,
              fallbackSystem: reviewSystem,
              localeTag: recognizedLocale,
            );
            return BilMealVoiceCaptureDialog(
              title: context.strings.text('Add weight'),
              instructions: VoiceStatusRuntimeCopy.resolve(
                VoiceStatusCopyKey.weightReview,
                interfaceLocale,
              ),
              transcript: model.editor.text,
              editor: model.editor,
              editing: true,
              phase: model.phase,
              reviewLabel: context.strings.text('Weight'),
              textFieldKey: const Key('spoken-weight-review-field'),
              useKey: const Key('use-spoken-weight'),
              useIcon: Icons.done_rounded,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              unitLabel: reviewUnit == SpokenWeightUnit.kilograms ? 'kg' : 'lb',
              error: model.failure != null
                  ? '${MealVoiceRuntimeCopy.resolve(MealVoiceCopyKey.unavailable, Localizations.localeOf(context).toLanguageTag())}. ${_checkInLabel(context, 'Enter weight')}'
                  : model.phase == MealVoicePhase.review && candidate == null
                  ? _invalidWeightText(context)
                  : null,
              cancelLabel: context.strings.text('Cancel'),
              useLabel:
                  CheckInRuntimeCopy.resolve(
                    'Apply',
                    Localizations.localeOf(context).toLanguageTag(),
                  ) ??
                  context.strings.text('Apply'),
              onEdit: model.beginManualEdit,
              onTextChanged: (_) => model.textChanged(),
              onRetry: model.starting ? null : () => unawaited(model.start()),
              onStop: () => unawaited(model.stop()),
              onCancel: () {
                unawaited(model.close());
                Navigator.pop(dialogContext);
              },
              onUse: !model.canAccept || candidate == null
                  ? null
                  : () {
                      accepted = candidate;
                      unawaited(model.close());
                      Navigator.pop(dialogContext);
                    },
            );
          },
        ),
      );
      final popped = Navigator.of(context, rootNavigator: true).push(route);
      await Future.any<void>([popped, route.completed.then<void>((_) {})]);
      await model.close();
      await route.completed;
      return accepted;
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              MealVoiceRuntimeCopy.resolve(
                MealVoiceCopyKey.unavailable,
                Localizations.localeOf(context).toLanguageTag(),
              ),
            ),
          ),
        );
      }
      return null;
    } finally {
      try {
        await session?.close();
        await _speech.dispose();
      } finally {
        session?.dispose();
        VoiceCaptureLease.release(this);
      }
    }
  }

  static String _formatReviewedNumber(double value) {
    final fixed = value.toStringAsFixed(2);
    return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  static String _invalidWeightText(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    return CheckInRuntimeCopy.resolve('Enter a valid weight.', locale) ??
        'Enter a valid weight.';
  }

  static String? _preferredSpeechLocale(
    List<String> available,
    String interfaceLocale,
  ) {
    final normalizedInterface = interfaceLocale
        .replaceAll('_', '-')
        .toLowerCase();
    for (final locale in available) {
      if (locale.replaceAll('_', '-').toLowerCase() == normalizedInterface) {
        return locale;
      }
    }
    final language = normalizedInterface.split('-').first;
    for (final locale in available) {
      final candidate = locale.replaceAll('_', '-').toLowerCase();
      if (candidate.split('-').first == language) return locale;
    }
    // Some platform recognizers return an empty locale inventory even though
    // recognition is available. The app locale is still the safest seed.
    return available.isEmpty ? interfaceLocale : null;
  }

  static List<String> _releaseSpeechLocales(List<String> available) {
    final candidates =
        available
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList(growable: false)
          ..sort();
    final selected = <String>[];
    for (final locale in AppLocalizations.supportedLocales) {
      final requested = _normalizeLocaleTag(locale.toLanguageTag());
      final language = locale.languageCode.toLowerCase();
      String? match;
      for (final candidate in candidates) {
        if (_normalizeLocaleTag(candidate) == requested) {
          match = candidate;
          break;
        }
      }
      if (match == null) {
        final languageMatches = candidates.where((candidate) {
          return _normalizeLocaleTag(candidate).split('-').first == language;
        });
        final script = locale.scriptCode?.toLowerCase();
        final country =
            locale.countryCode?.toLowerCase() ??
            _preferredSpeechCountries[language];
        for (final candidate in languageMatches) {
          final normalized = _normalizeLocaleTag(candidate);
          final isRequestedVariant = switch (script) {
            'hans' =>
              normalized.contains('-hans') ||
                  normalized.endsWith('-cn') ||
                  normalized.endsWith('-sg'),
            'hant' =>
              normalized.contains('-hant') ||
                  normalized.endsWith('-tw') ||
                  normalized.endsWith('-hk') ||
                  normalized.endsWith('-mo'),
            _ => country != null && normalized.endsWith('-$country'),
          };
          if (isRequestedVariant) {
            match = candidate;
            break;
          }
          match ??= candidate;
        }
      }
      if (match != null && !selected.contains(match)) selected.add(match);
    }
    return selected;
  }

  static String _normalizeLocaleTag(String value) =>
      value.replaceAll('_', '-').toLowerCase();

  static const _preferredSpeechCountries = <String, String>{
    'ar': 'eg',
    'en': 'us',
    'fr': 'fr',
    'es': 'es',
    'tr': 'tr',
    'de': 'de',
    'it': 'it',
    'ur': 'pk',
    'fa': 'ir',
    'hi': 'in',
    'id': 'id',
    'ms': 'my',
    'ja': 'jp',
    'ko': 'kr',
    'ru': 'ru',
    'bn': 'bd',
    'vi': 'vn',
    'th': 'th',
    'pl': 'pl',
    'nl': 'nl',
    'uk': 'ua',
  };

  static String _checkInLabel(BuildContext context, String source) =>
      CheckInRuntimeCopy.resolve(
        source,
        Localizations.localeOf(context).toLanguageTag(),
      ) ??
      context.strings.text(source);

  Future<SpokenWeightCandidate?> _typeWeight(
    BuildContext context,
    MeasurementSystem system,
  ) {
    var draft = '';
    final locale = Localizations.localeOf(context).toLanguageTag();
    return showDialog<SpokenWeightCandidate>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          final candidate = SpokenWeightParser.parse(
            draft,
            fallbackSystem: system,
            localeTag: locale,
          );
          return BilPearlAlertDialog(
            title: Text(_checkInLabel(context, 'Enter weight')),
            content: TextField(
              key: const Key('typed-weight-review-field'),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: context.strings.text('Weight'),
                suffixText: system == MeasurementSystem.metric ? 'kg' : 'lb',
                errorText: draft.trim().isNotEmpty && candidate == null
                    ? _invalidWeightText(context)
                    : null,
              ),
              onChanged: (value) => setState(() => draft = value),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(context.strings.text('Cancel')),
              ),
              FilledButton(
                onPressed: candidate == null
                    ? null
                    : () => Navigator.pop(dialogContext, candidate),
                child: Text(_checkInLabel(context, 'Apply')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<_WeightInputAction?> _ensurePermission(BuildContext context) async {
    const policy = BilRuntimePermissionPolicy();
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    for (final capability in [
      BilRuntimeCapability.microphone,
      if (isIOS) BilRuntimeCapability.speechRecognition,
    ]) {
      var state = await policy.status(capability);
      if (!context.mounted) return null;
      if (state == BilRuntimePermissionState.granted) continue;
      final speech = capability == BilRuntimeCapability.speechRecognition;
      final icon = speech
          ? Icons.record_voice_over_outlined
          : Icons.mic_none_rounded;
      if (state == BilRuntimePermissionState.denied) {
        if (!isIOS) {
          final proceed = await showBilPearlPermissionDecision(
            context,
            illustrationIcon: icon,
            title: context.strings.text('Allow voice input for this action?'),
            description: context.strings.text(
              'BIL starts listening only after you choose voice weight entry. Review the recognized value before saving.',
            ),
            cancelLabel: context.strings.text('Not now'),
            confirmLabel: context.strings.text('Continue'),
          );
          if (!proceed || !context.mounted) return null;
        }
        state = await policy.request(capability);
        if (!context.mounted) return null;
        if (state == BilRuntimePermissionState.granted) continue;
      }
      final restricted = state == BilRuntimePermissionState.restricted;
      final arabic = Localizations.localeOf(context).languageCode == 'ar';
      final title = arabic
          ? (speech ? 'التعرّف على الكلام' : 'الميكروفون')
          : context.strings.text(speech ? 'Speech recognition' : 'Microphone');
      final description = restricted
          ? (arabic
                ? 'مقيّد من النظام'
                : context.strings.text('Restricted by the system'))
          : arabic
          ? (speech
                ? 'إذن التعرّف على الكلام متوقف. يمكنك فتح الإعدادات لتفعيله أو كتابة وزنك هنا.'
                : 'إذن الميكروفون متوقف. يمكنك فتح الإعدادات لتفعيله أو كتابة وزنك هنا.')
          : context.strings.text(weightVoiceSettingsRecoverySource(capability));
      final action = await showDialog<_WeightInputAction>(
        context: context,
        builder: (dialogContext) => BilPearlAlertDialog(
          title: Text(title),
          content: BilPermissionContent(icon: icon, child: Text(description)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.strings.text('Cancel')),
            ),
            if (!restricted)
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, _WeightInputAction.settings),
                child: Text(
                  MealVoiceRuntimeCopy.resolve(
                    MealVoiceCopyKey.openSettings,
                    Localizations.localeOf(context).toLanguageTag(),
                  ),
                ),
              ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, _WeightInputAction.type),
              child: Text(_checkInLabel(context, 'Enter weight')),
            ),
          ],
        ),
      );
      if (!context.mounted) return null;
      if (action == _WeightInputAction.settings) {
        await policy.openSettings();
        return null;
      }
      return action;
    }
    return _WeightInputAction.listen;
  }
}
