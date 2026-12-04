part of '../presentation/intelligence_center_page.dart';

extension _CoachMessageReadFlow on _IntelligenceCenterPageState {
  Future<bool> _tryCoachMealRead(String text, {required String locale}) async {
    final plan = const CoachMealReadParser().recognize(text);
    if (plan.state == CoachMealReadIntentState.ignored) return false;
    if (plan.state == CoachMealReadIntentState.clarification) {
      _appendMealReadClarification(locale);
      return true;
    }
    final askedAt = ref.read(intelligenceConversationClockProvider)();
    _RecoveredCoachNativeOwner? owner;
    CoachHealthReadGuard? guard;
    try {
      final visit = owner = _captureRecoveredCoachNativeOwner();
      guard = await CoachHealthReadGuard.capture(
        preferences: visit.repository.preferences,
        focus: CoachContextFocus.nutrition,
        checkOwner: () => visit.scope.check(visit.database.localOwnerId),
      );
      var diaryDay = askedAt;
      if (plan.needsDiaryDay) {
        if (!mounted || !visit.scope.isCurrent) return true;
        final assigned = await resolveDiaryCaptureDay(
          container: ProviderScope.containerOf(context, listen: false),
          database: visit.database,
          isCurrent: () => visit.scope.isCurrent,
          enteredAt: askedAt,
        );
        await guard.verify();
        if (assigned == null) throw const CoachHealthContextUnavailable();
        diaryDay = assigned.localDisplayDate;
      }
      final request = plan.resolve(diaryDay).request;
      if (request == null) {
        guard.check();
        if (mounted) _appendMealReadClarification(locale);
        return true;
      }
      final presentation = await CoachMessageNutritionReader(
        visit.database,
        clock: ref.read(intelligenceConversationClockProvider),
      ).readMeals(request, checkAccess: guard.check);
      await guard.verify();
      guard.check();
      if (presentation == null) return true;
      if (!mounted) return true;
      final plain =
          CoachMessagePlainCopy(
            context,
            system:
                ref.read(measurementSystemProvider).value ??
                MeasurementSystem.metric,
          ).plain(
            fallback: '',
            presentation: presentation,
            expectedOwnerKey: LocalDatabaseScope.keyForOwner(
              visit.database.localOwnerId,
            ),
            ownerVisitIsCurrent: () => visit.scope.isCurrent,
          );
      guard.check();
      if (plain == null) return true;
      final id = 'tool-meal-read-${DateTime.now().microsecondsSinceEpoch}';
      _updateState(() {
        animatedResponseIds.add(id);
        messages.add(
          IntelligenceMessage(
            id: id,
            role: IntelligenceMessageRole.bil,
            kind: IntelligenceMessageKind.evidence,
            text: plain,
            createdAt: ref.read(intelligenceConversationClockProvider)(),
            presentation: presentation,
            evidence: const ['verified_local_meal_read'],
            confidence: 1,
          ),
        );
      });
      _scrollToLatest();
      unawaited(_saveConversation());
      return true;
    } on CoachNativeConflict catch (error) {
      if (error.reason == CoachNativeConflictReason.ownerChanged) return true;
      rethrow;
    } on CoachHealthContextUnavailable catch (error) {
      if (mounted && owner?.scope.isCurrent == true) {
        if (error.disabledFocus case final focus?) {
          _offerCoachSettingsGuidance(focus: focus);
        } else {
          _appendToolReceipt(
            tr(
              'The saved nutrition details could not be read. Nothing was changed.',
              'تعذرت قراءة تفاصيل التغذية المحفوظة. لم يتغير شيء.',
            ),
            verifiedResult: false,
          );
        }
      }
      return true;
    } on FormatException {
      if (mounted && owner?.scope.isCurrent == true) {
        _appendToolReceipt(
          tr(
            'The saved nutrition details could not be read. Nothing was changed.',
            'تعذرت قراءة تفاصيل التغذية المحفوظة. لم يتغير شيء.',
          ),
          verifiedResult: false,
        );
      }
      return true;
    } finally {
      final closing = guard?.close();
      owner?.dispose();
      if (closing != null) unawaited(closing.catchError((Object _) {}));
    }
  }

  void _appendMealReadClarification(String locale) => _appendToolReceipt(
    intelligenceTextFor(
      locale,
      'Choose one meal and date, or two meals to compare. For example: “show lunch today” or “compare lunch today with dinner yesterday”. Nothing was changed.',
      'حدد وجبة وتاريخًا، أو وجبتين للمقارنة. مثال: «اعرض الغداء اليوم» أو «قارن الغداء اليوم مع العشاء أمس». لم يتغير شيء.',
    ),
    verifiedResult: false,
  );
}
