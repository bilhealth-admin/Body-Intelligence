import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/localization/runtime_copy_meal_voice.dart';
import '../../../app/services/runtime_permission_policy.dart';
import '../../../shared/widgets/bil_permission_content.dart';
import '../../../shared/widgets/bil_permission_recovery_dialog.dart';
import '../../../shared/widgets/bil_pearl_alert_dialog.dart';
import 'bil_speech_to_text.dart';
import 'meal_voice_candidate.dart';
import 'meal_voice_session.dart';
import '../presentation/bil_meal_voice_capture_dialog.dart';
import '../presentation/bil_meal_voice_session_panel.dart';
import '../presentation/nutrition_entry_fields.dart';

typedef MealVoicePermissionGate = Future<bool> Function(BuildContext context);

enum _MealVoicePermissionAction { settings, type }

@visibleForTesting
({BilRuntimeCapability capability, BilRuntimePermissionState state})
mealVoiceEffectivePermission({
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
String mealVoiceSettingsRecoveryCopy({
  required String languageCode,
  required BilRuntimeCapability capability,
}) => _VoiceCopy.forLocaleTag(languageCode).settingsRecovery(capability);

@visibleForTesting
String mealVoicePermissionRationaleCopy({
  required String languageCode,
  required BilRuntimeCapability capability,
}) => _VoiceCopy.forLocaleTag(languageCode).permissionRationale(capability);

/// Captures a bounded food phrase with the device recognizer and returns only
/// an explicitly reviewed, editable candidate. It never writes a meal.
class MealVoiceInputService {
  MealVoiceInputService(this._speech, {this.permissionGate});

  final SpeechToText _speech;
  @visibleForTesting
  final MealVoicePermissionGate? permissionGate;

  Future<MealVoiceCandidate?> capture({
    required BuildContext context,
    required String localeId,
    required bool arabic,
    ValueChanged<String?>? onUnavailable,
  }) async {
    if (!VoiceCaptureLease.acquire(this)) return null;
    try {
      if (!await _speech.systemSpeechDisclosure.authorize(
        context,
        use: BilSpeechUse.food,
      )) {
        return null;
      }
      if (!context.mounted) return null;
      final gate = permissionGate;
      final bool permissionGranted;
      try {
        permissionGranted = gate == null
            ? await _ensureMicrophonePermission(context, onUnavailable)
            : await gate(context);
      } on Exception catch (error) {
        if (error is! PlatformException && error is! MissingPluginException) {
          rethrow;
        }
        if (!context.mounted) return null;
        await _showFailureAndOfferTyping(
          context,
          MealVoiceFailure.audioUnavailable,
          onUnavailable,
        );
        return null;
      }
      if (!permissionGranted || !context.mounted) return null;
      try {
        return await _capture(
          context: context,
          localeId: localeId,
          onUnavailable: onUnavailable,
        );
      } on Object catch (error) {
        try {
          await _speech.cancel();
        } on Object {
          // The platform recognizer may already be unavailable or disposed.
        }
        if (!context.mounted) return null;
        await _showFailureAndOfferTyping(
          context,
          classifyMealVoiceFailure(error.toString()),
          onUnavailable,
        );
        return null;
      }
    } finally {
      // Each Quick Add voice invocation owns its recognizer subscription.
      // Releasing it here prevents stale EventChannel listeners from receiving
      // results during a later attempt or after the route has closed.
      try {
        await _speech.dispose();
      } finally {
        VoiceCaptureLease.release(this);
      }
    }
  }

  Future<bool> _ensureMicrophonePermission(
    BuildContext context,
    ValueChanged<String?>? onUnavailable,
  ) async {
    const policy = BilRuntimePermissionPolicy();
    final microphoneState = await policy.status(
      BilRuntimeCapability.microphone,
    );
    BilRuntimePermissionState? speechRecognitionState;
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        microphoneState == BilRuntimePermissionState.granted) {
      speechRecognitionState = await policy.status(
        BilRuntimeCapability.speechRecognition,
      );
    }
    final decision = mealVoiceEffectivePermission(
      platform: defaultTargetPlatform,
      microphoneState: microphoneState,
      speechRecognitionState: speechRecognitionState,
    );
    final capability = decision.capability;
    final current = decision.state;
    if (current == BilRuntimePermissionState.granted) return true;
    if (!context.mounted) return false;
    final copy = _VoiceCopy.forLocaleTag(
      BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
    );
    if (current != BilRuntimePermissionState.denied) {
      await _showPermissionFeedback(
        context,
        policy: policy,
        copy: copy,
        capability: capability,
        state: current,
        onUnavailable: onUnavailable,
      );
      return false;
    }

    // On iOS the voice action launches the native permission prompt directly.
    // Android retains the existing optional rationale before its native prompt.
    final BilRuntimePermissionState requested;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      requested = await policy.request(capability);
    } else {
      final continueRequest = await showBilPearlPermissionDecision(
        context,
        title: copy.permissionTitle(capability),
        description: copy.permissionRationale(capability),
        illustrationIcon: capability == BilRuntimeCapability.speechRecognition
            ? Icons.record_voice_over_outlined
            : Icons.mic_none_rounded,
        cancelLabel: copy.cancel,
        confirmLabel: copy.continueLabel,
      );
      if (!continueRequest || !context.mounted) return false;
      requested = await policy.request(capability);
    }

    if (!context.mounted) return false;
    if (requested != BilRuntimePermissionState.granted) {
      await _showPermissionFeedback(
        context,
        policy: policy,
        copy: copy,
        capability: capability,
        state: requested,
        onUnavailable: onUnavailable,
      );
      return false;
    }
    if (defaultTargetPlatform != TargetPlatform.iOS ||
        capability != BilRuntimeCapability.microphone) {
      return true;
    }
    return _ensureMicrophonePermission(context, onUnavailable);
  }

  Future<void> _showPermissionFeedback(
    BuildContext context, {
    required BilRuntimePermissionPolicy policy,
    required _VoiceCopy copy,
    required BilRuntimeCapability capability,
    required BilRuntimePermissionState state,
    required ValueChanged<String?>? onUnavailable,
  }) async {
    final capabilityName = capability == BilRuntimeCapability.speechRecognition
        ? nutritionEntryText(
            context,
            'Speech recognition',
            'التعرّف على الكلام',
          )
        : nutritionEntryText(context, 'Microphone', 'الميكروفون');
    final offerSettings =
        state == BilRuntimePermissionState.denied ||
        state == BilRuntimePermissionState.permanentlyDenied;
    final description = offerSettings
        ? copy.settingsRecovery(capability)
        : nutritionEntryText(
            context,
            'Restricted by the system',
            'مقيّد من النظام',
          );

    final action = await showDialog<_MealVoicePermissionAction>(
      context: context,
      builder: (dialogContext) => BilPearlAlertDialog(
        title: Text(capabilityName),
        content: BilPermissionContent(
          icon: capability == BilRuntimeCapability.speechRecognition
              ? Icons.record_voice_over_outlined
              : Icons.mic_none_rounded,
          child: Text(description),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(copy.cancel),
          ),
          if (offerSettings)
            TextButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                _MealVoicePermissionAction.settings,
              ),
              child: Text(copy.openSettings),
            ),
          if (onUnavailable != null)
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, _MealVoicePermissionAction.type),
              child: Text(typedMealLabel(dialogContext)),
            ),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case _MealVoicePermissionAction.settings:
        await policy.openSettings();
      case _MealVoicePermissionAction.type:
        onUnavailable?.call(null);
      case null:
        break;
    }
  }

  Future<MealVoiceCandidate?> _capture({
    required BuildContext context,
    required String localeId,
    required ValueChanged<String?>? onUnavailable,
  }) async {
    final session = MealVoiceSession(
      speech: _speech,
      appLocale: localeId,
      deviceLocale: WidgetsBinding.instance.platformDispatcher.locale
          .toLanguageTag(),
    );
    String? reviewedText;
    String? typedFallbackDraft;
    var offerTyping = false;
    try {
      final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => BilMealVoiceSessionPanel(
          session: session,
          builder: (context) {
            if (session.failure != null) offerTyping = true;
            final copy = _VoiceCopy.forLocaleTag(
              BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
            );
            return BilMealVoiceCaptureDialog(
              showMealVoiceGuidance: true,
              title: copy.title,
              instructions: copy.instructions,
              transcript: session.editor.text,
              editor: session.editor,
              editing: true,
              phase: session.phase,
              cancelLabel: copy.cancel,
              useLabel: copy.useForSearch,
              error: session.failure == null
                  ? null
                  : copy.failure(session.failure!),
              onEdit: session.beginManualEdit,
              onTextChanged: (_) => session.textChanged(),
              onRetry: session.starting
                  ? null
                  : () => unawaited(session.start()),
              onContinue: session.canContinue
                  ? () => unawaited(session.start(continueDraft: true))
                  : null,
              onStop: () => unawaited(session.stop()),
              onType: !offerTyping || onUnavailable == null
                  ? null
                  : () {
                      typedFallbackDraft = session.editor.text;
                      unawaited(session.close());
                      Navigator.pop(dialogContext);
                    },
              onCancel: () {
                unawaited(session.close());
                Navigator.pop(dialogContext);
              },
              onUse: !session.canAccept
                  ? null
                  : () {
                      reviewedText = session.editor.text.trim();
                      unawaited(session.close());
                      Navigator.pop(dialogContext);
                    },
            );
          },
        ),
      );
      final popped = Navigator.of(context, rootNavigator: true).push(route);
      // Navigator disposal also ends this lease, even if no pop result arrives.
      await Future.any<void>([popped, route.completed.then<void>((_) {})]);
      await session.close();
      await route.completed;
      if (typedFallbackDraft case final draft?) {
        onUnavailable?.call(draft);
        return null;
      }
      if (reviewedText == null) return null;
      return MealVoiceCandidateParser.parse(
        transcript: reviewedText!,
        localeId: session.selectedLocale ?? localeId,
        recognizerTranscript: session.recognizerTranscript,
      );
    } finally {
      await session.close();
      session.dispose();
    }
  }

  Future<void> _showFailureAndOfferTyping(
    BuildContext context,
    MealVoiceFailure failure,
    ValueChanged<String?>? onUnavailable,
  ) async {
    if (!context.mounted) return;
    final copy = _VoiceCopy.forLocaleTag(
      BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
    );
    final type = await showDialog<bool>(
      context: context,
      builder: (context) => BilPearlAlertDialog(
        title: Text(copy.unavailable),
        content: BilPermissionContent(
          icon: Icons.mic_off_outlined,
          child: Text(copy.failure(failure)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(copy.ok),
          ),
          if (onUnavailable != null)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(typedMealLabel(context)),
            ),
        ],
      ),
    );
    if (type == true && context.mounted) onUnavailable?.call(null);
  }
}

final class _VoiceCopy {
  const _VoiceCopy(this.localeTag);

  final String localeTag;

  static _VoiceCopy forLocaleTag(String localeTag) =>
      _VoiceCopy(MealVoiceRuntimeCopy.resolvedLocaleTag(localeTag));

  String _value(MealVoiceCopyKey key) =>
      MealVoiceRuntimeCopy.resolve(key, localeTag);

  String get title => _value(MealVoiceCopyKey.title);
  String get instructions => _value(MealVoiceCopyKey.instructions);
  String get reviewLabel => _value(MealVoiceCopyKey.reviewLabel);
  String get cancel => _value(MealVoiceCopyKey.cancel);
  String get useForSearch => _value(MealVoiceCopyKey.useForSearch);
  String get unavailable => _value(MealVoiceCopyKey.unavailable);
  String get ok => _value(MealVoiceCopyKey.ok);

  String permissionTitle(BilRuntimeCapability capability) {
    return _value(
      capability == BilRuntimeCapability.speechRecognition
          ? MealVoiceCopyKey.speechPermissionTitle
          : MealVoiceCopyKey.microphonePermissionTitle,
    );
  }

  String permissionRationale(BilRuntimeCapability capability) {
    return _value(
      capability == BilRuntimeCapability.speechRecognition
          ? MealVoiceCopyKey.speechPermissionRationale
          : MealVoiceCopyKey.microphonePermissionRationale,
    );
  }

  String settingsRecovery(BilRuntimeCapability capability) {
    return _value(
      capability == BilRuntimeCapability.speechRecognition
          ? MealVoiceCopyKey.speechSettingsRecovery
          : MealVoiceCopyKey.microphoneSettingsRecovery,
    );
  }

  String get openSettings => _value(MealVoiceCopyKey.openSettings);
  String get continueLabel => _value(MealVoiceCopyKey.continueLabel);

  String failure(MealVoiceFailure failure) => _value(switch (failure) {
    MealVoiceFailure.permissionDenied => MealVoiceCopyKey.permissionDenied,
    MealVoiceFailure.timeout => MealVoiceCopyKey.timeout,
    MealVoiceFailure.noMatch => MealVoiceCopyKey.noMatch,
    MealVoiceFailure.localeUnavailable =>
      defaultTargetPlatform == TargetPlatform.iOS
          ? MealVoiceCopyKey.onDeviceUnavailable
          : MealVoiceCopyKey.localeUnavailable,
    MealVoiceFailure.recognizerUnavailable =>
      MealVoiceCopyKey.recognizerUnavailable,
    MealVoiceFailure.onDeviceUnavailable =>
      MealVoiceCopyKey.onDeviceUnavailable,
    MealVoiceFailure.audioUnavailable => MealVoiceCopyKey.audioUnavailable,
    MealVoiceFailure.unknown => MealVoiceCopyKey.unknown,
  });
}
