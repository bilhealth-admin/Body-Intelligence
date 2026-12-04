part of 'intelligence_center_page.dart';

extension _IntelligenceActionFlow on _IntelligenceCenterPageState {
  Future<bool> _executeAction(
    IntelligenceAction action, {
    bool confirmationAlreadyProvided = false,
  }) async {
    final binding = const CoachActionAdmission().bind(
      action,
      requireOperationId: true,
    );
    if (binding == null) {
      _appendToolReceipt(
        tr(
          'The action could not be validated. Ask Coach to prepare it again.',
          'تعذر التحقق من الإجراء. اطلب من المدرب إعداده مرة أخرى.',
        ),
        verifiedResult: false,
      );
      return false;
    }
    action = binding.action;
    final permissionMode = ref.read(coachActionPermissionModeProvider);
    if (!_allowsCoachAction(binding, permissionMode)) {
      return false;
    }
    if (action.operationId != null &&
        completedActionOperationIds.contains(action.operationId)) {
      return false;
    }
    final executionKey = _coachActionExecutionKey(action);
    if (!executingActionKeys.add(executionKey)) return false;
    final tracksInlineNavigation = const CoachActionPresentationPolicy()
        .isNavigation(action);
    var writePermissionRevoked = false;
    void checkWritePermission() {
      if (writePermissionRevoked ||
          mounted &&
              !binding.allows(ref.read(coachActionPermissionModeProvider))) {
        throw const _CoachHealthWritePermissionDenied();
      }
    }

    final permissionSubscription = binding.writesData
        ? ref.listenManual(coachActionPermissionModeProvider, (previous, next) {
            if (!binding.allows(next)) writePermissionRevoked = true;
          })
        : null;
    var succeeded = false;
    try {
      final preparedMeal = await _prepareCoachMealAction(action);
      var preparedNative = await _prepareCoachNativeAction(action);
      if (!mounted) return false;
      final diaryDayKey = action.payload['date'] == null
          ? switch (action.type) {
              IntelligenceActionType.addWater =>
                preparedNative?.command?.resolved['diaryDate'] as String?,
              IntelligenceActionType.quickAddMacros =>
                preparedMeal?.command?.arguments['day'] as String?,
              _ => null,
            }
          : null;
      final acceptsTypedConfirmation =
          confirmationAlreadyProvided && !action.destructive;
      final requiresConfirmation = binding.requiresConfirmation(
        ref.read(coachActionPermissionModeProvider),
      );
      if (action.type == IntelligenceActionType.healthCommand) {
        final confirmed = await _confirmCoachHealthAction(
          action,
          preparedNative!,
        );
        if (confirmed == null) return false;
        checkWritePermission();
        if (!mapEquals(confirmed.payload, action.payload)) {
          final reviewedCommand = preparedNative.command!;
          preparedNativeActions.remove(action.operationId)?.dispose();
          action = confirmed;
          preparedNative = await _prepareCoachNativeAction(action);
          // Only the app-owned checkbox assertion may change after review.
          // Re-preparing must not silently adopt a concurrently edited draft.
          if (!healthJsonEquals(
                reviewedCommand.before.health?['preferences'],
                preparedNative!.command!.before.health?['preferences'],
              ) ||
              reviewedCommand.resolved['draftJson'] !=
                  preparedNative.command!.resolved['draftJson']) {
            throw const CoachNativeConflict(
              CoachNativeConflictReason.staleRecord,
            );
          }
        }
      } else if (action.type != IntelligenceActionType.smartPlan &&
          requiresConfirmation &&
          !acceptsTypedConfirmation &&
          !await _confirmAction(action, diaryDayKey: diaryDayKey)) {
        return false;
      }
      if (!mounted) return false;
      if (binding.writesData) checkWritePermission();
      if (!_allowsCoachAction(
        binding,
        ref.read(coachActionPermissionModeProvider),
      )) {
        return false;
      }
      if (tracksInlineNavigation) {
        _updateState(
          () => actionExecutionPhases[executionKey] =
              _CoachActionExecutionPhase.running,
        );
      }
      switch (action.type) {
        case IntelligenceActionType.navigate:
          final target = action.payload['target']?.toString();
          final path = target == null
              ? null
              : const BilNavigationRegistry().resolve(target);
          if (path == null) throw StateError('invalid_navigation_target');
          await _openCoachRoute(path);
        case IntelligenceActionType.readNutritionRemaining:
          final snapshot = await readCoachContextSnapshot(
            ProviderScope.containerOf(context, listen: false),
          );
          final remaining = snapshot.nutritionRemainingForDiaryDay(
            ref.read(intelligenceConversationClockProvider)(),
          );
          if (remaining == null) {
            throw StateError('nutrition_remaining_unavailable');
          }
          if (mounted) {
            _appendToolReceipt(
              tr(
                'Remaining today: ${remaining['caloriesKcal']!.round()} kcal, ${remaining['proteinG']!.round()} g protein, ${remaining['carbsG']!.round()} g carbs, ${remaining['fatG']!.round()} g fat.',
                'المتبقي اليوم: ${remaining['caloriesKcal']!.round()} سعرة، ${remaining['proteinG']!.round()} غ بروتين، ${remaining['carbsG']!.round()} غ كربوهيدرات، ${remaining['fatG']!.round()} غ دهون.',
              ),
            );
          }
        case IntelligenceActionType.readProfileIdentity:
          final snapshot = await readCoachContextSnapshot(
            ProviderScope.containerOf(context, listen: false),
          );
          final name = snapshot.minimalIdentity['displayName']?.toString();
          if (mounted) {
            _appendToolReceipt(
              name == null
                  ? tr(
                      'No profile name is saved.',
                      'لا يوجد اسم محفوظ في الملف الشخصي.',
                    )
                  : tr('Profile name: $name', 'اسم الملف الشخصي: $name'),
            );
          }
        case IntelligenceActionType.openDailyLog:
          final requested = action.payload['action']?.toString();
          const supportedActions = {
            'barcode',
            'voice',
            'photo',
            'water',
            'notes',
            'exercise',
          };
          final safeAction = supportedActions.contains(requested)
              ? requested
              : null;
          await _openCoachDiaryRoute(
            Uri(
              path: '/daily-log',
              queryParameters: safeAction == null
                  ? null
                  : {'action': safeAction},
            ).toString(),
          );
        case IntelligenceActionType.addWater:
        case IntelligenceActionType.addWeight:
          if (!await _commitPreparedCoachNativeAction(
            action,
            preparedNative,
            checkWritePermission: checkWritePermission,
          )) {
            return false;
          }
        case IntelligenceActionType.reviewMeal:
          await _openCoachDiaryRoute(
            '/daily-log?focus=meal',
            dayOffset: action.payload['dayOffset'] as int?,
          );
        case IntelligenceActionType.reviewWorkout:
          await _openCoachRoute('/wellness/workouts/log', push: true);
        case IntelligenceActionType.openPlan:
          await _openCoachRoute('/plan?origin=dashboard');
        case IntelligenceActionType.openReport:
          await _openCoachRoute('/analytics');
        case IntelligenceActionType.openAiCoachSubscription:
          await _openCoachRoute('/plans?focus=ai-coach', push: true);
        case IntelligenceActionType.buyAiBoost:
          await _openCoachRoute('/plans?focus=boost', push: true);
        case IntelligenceActionType.manageSubscription:
          await _openCoachRoute('/plans', push: true);
        case IntelligenceActionType.setThemeMode:
          final mode = action.payload['mode']?.toString();
          if (!const {'dark', 'light', 'system'}.contains(mode) ||
              action.operationId == null) {
            throw StateError('invalid_theme_mode');
          }
          final operation = await _runCoachPermissionBoundWrite(
            (canWrite) => ref
                .read(appSettingsProvider.notifier)
                .commitCoachSetting(
                  operationId: action.operationId!,
                  field: 'themeMode',
                  value: mode!,
                  checkWritePermission: canWrite,
                ),
          );
          if (mounted) {
            _appendToolReceipt(
              tr('App appearance updated.', 'تم تحديث مظهر التطبيق.'),
              receipt: _coachSettingReceipt(action, operation),
              undoReadback: (checkWritePermission) async {
                final undone = await ref
                    .read(appSettingsProvider.notifier)
                    .undoCoachSetting(
                      operationId: operation.operationId,
                      checkWritePermission: () {
                        checkWritePermission();
                        return true;
                      },
                    );
                return _coachSettingReceipt(action, undone, undone: true);
              },
            );
            _showActionCompleted(tr('Appearance updated.', 'تم تحديث المظهر.'));
          }
        case IntelligenceActionType.setLanguage:
          final locale = BilLocalePolicy.canonicalSupportedTag(
            action.payload['locale']?.toString(),
          );
          if (locale == null || action.operationId == null) {
            throw StateError('invalid_locale');
          }
          final operation = await _runCoachPermissionBoundWrite(
            (canWrite) => ref
                .read(appSettingsProvider.notifier)
                .commitCoachSetting(
                  operationId: action.operationId!,
                  field: 'localeCode',
                  value: locale,
                  checkWritePermission: canWrite,
                ),
          );
          if (mounted) {
            _appendToolReceipt(
              tr('App language updated.', 'تم تحديث لغة التطبيق.'),
              receipt: _coachSettingReceipt(action, operation),
              undoReadback: (checkWritePermission) async {
                final undone = await ref
                    .read(appSettingsProvider.notifier)
                    .undoCoachSetting(
                      operationId: operation.operationId,
                      checkWritePermission: () {
                        checkWritePermission();
                        return true;
                      },
                    );
                return _coachSettingReceipt(action, undone, undone: true);
              },
            );
            _showActionCompleted(tr('Language updated.', 'تم تحديث اللغة.'));
          }
        case IntelligenceActionType.setUnitPreference:
          final dimensionName = action.payload['dimension']?.toString();
          final value = action.payload['value']?.toString();
          final dimension = CoachUnitDimension.values
              .where((item) => item.name == dimensionName)
              .firstOrNull;
          if (dimension == null ||
              value == null ||
              action.operationId == null) {
            throw StateError('invalid_unit_preference');
          }
          final ownerIsCurrent = _captureCoachSettingsOwnerGuard();
          final service = CoachUnitSettingsCommandService(
            ref.read(preferencesRepositoryProvider),
          );
          final unitOperation = await _runCoachPermissionBoundWrite(
            (canWrite) => service.commit(
              operationId: action.operationId!,
              dimension: dimension,
              value: value,
              isCurrentOwner: ownerIsCurrent,
              checkWritePermission: canWrite,
            ),
          );
          if (mounted) {
            BilActionReceipt receipt({DateTime? undoneAt}) => BilActionReceipt(
              actionId: action.id,
              committed: true,
              completedAt: unitOperation.committedAt,
              entityType: 'unit_preference',
              entityId: dimension.name,
              before: {'value': unitOperation.beforeValue},
              after: {'value': unitOperation.afterValue},
              toolId: action.toolId,
              operationId: unitOperation.operationId,
              undoable: true,
              undoneAt: undoneAt,
            );
            _appendToolReceipt(
              tr('Display units updated.', 'تم تحديث وحدات العرض.'),
              receipt: receipt(),
              undoReadback: (checkWritePermission) async {
                checkWritePermission();
                final undone = await service.undo(
                  operationId: unitOperation.operationId,
                  isCurrentOwner: ownerIsCurrent,
                  checkWritePermission: () {
                    checkWritePermission();
                    return true;
                  },
                );
                return receipt(undoneAt: undone.undoneAt);
              },
            );
          }
        case IntelligenceActionType.setReminder:
          final kindName = action.payload['kind']?.toString();
          final kind = DailyReminderKind.values
              .where((item) => item.name == kindName)
              .firstOrNull;
          final enabled = action.payload['enabled'];
          if (kind == null || enabled is! bool) {
            throw StateError('invalid_reminder');
          }
          final ownerIsCurrent = _captureCoachSettingsOwnerGuard();
          final reminderService = await CoachReminderCommandService.production(
            languageCode: ref.read(appSettingsProvider).localeCode,
          );
          final result = await _runCoachPermissionBoundWrite(
            (canWrite) => reminderService.commit(
              kind: kind,
              enabled: enabled,
              hour: action.payload['hour'] as int?,
              minute: action.payload['minute'] as int?,
              isCurrentOwner: ownerIsCurrent,
              checkWritePermission: canWrite,
            ),
          );
          if (!result.committed) {
            if (mounted) {
              _appendToolReceipt(
                result.status == CoachReminderCommitStatus.permissionDenied
                    ? tr(
                        'Notification permission was not granted, so the reminder was not changed.',
                        'لم يُمنح إذن الإشعارات، لذلك لم يتغير التذكير.',
                      )
                    : tr(
                        'The reminder could not be verified in the device scheduler. The previous setting was restored.',
                        'تعذر التحقق من التذكير في مجدول الجهاز. تمت استعادة الإعداد السابق.',
                      ),
                verifiedResult: false,
              );
            }
            return false;
          }
          if (mounted) {
            BilActionReceipt receipt({DateTime? undoneAt}) => BilActionReceipt(
              actionId: action.id,
              committed: true,
              completedAt: DateTime.now(),
              entityType: 'notification_reminder',
              entityId: kind.name,
              before: _reminderReceiptMap(result.before),
              after: _reminderReceiptMap(result.persisted),
              toolId: action.toolId,
              operationId: action.operationId,
              undoable: true,
              undoneAt: undoneAt,
            );
            _appendToolReceipt(
              tr(
                'Reminder updated and verified.',
                'تم تحديث التذكير والتحقق منه.',
              ),
              receipt: receipt(),
              undoReadback: (checkWritePermission) async {
                checkWritePermission();
                final undone = await reminderService.commit(
                  kind: result.before.kind,
                  enabled: result.before.enabled,
                  hour: result.before.hour,
                  minute: result.before.minute,
                  isCurrentOwner: ownerIsCurrent,
                  checkWritePermission: () {
                    checkWritePermission();
                    return true;
                  },
                );
                if (!undone.committed) {
                  throw StateError('reminder_undo_readback_failed');
                }
                return receipt(undoneAt: DateTime.now());
              },
            );
          }
        case IntelligenceActionType.reviewMemories:
          await _openCoachRoute('/decision-memory', push: true);
        case IntelligenceActionType.prepareLocalExport:
          final query = <String, String>{};
          for (final key in const ['from', 'to']) {
            final value = action.payload[key];
            if (value is String) query[key] = value;
          }
          final datasets = action.payload['datasets'];
          if (datasets is List) {
            query['datasets'] = datasets.whereType<String>().join(',');
          }
          await _openCoachRoute(
            Uri(
              path: '/settings/local-export',
              queryParameters: query.isEmpty ? null : query,
            ).toString(),
            push: true,
          );
        case IntelligenceActionType.updateGoal:
        case IntelligenceActionType.saveMeasurements:
          if (!await _commitPreparedCoachNativeAction(
            action,
            preparedNative,
            checkWritePermission: checkWritePermission,
          )) {
            return false;
          }
        case IntelligenceActionType.quickAddMacros:
        case IntelligenceActionType.logFoods:
        case IntelligenceActionType.replaceMealItem:
        case IntelligenceActionType.updateMealItem:
        case IntelligenceActionType.deleteMealItem:
        case IntelligenceActionType.moveMealItem:
          if (!await _commitPreparedCoachMealAction(action, preparedMeal!)) {
            return false;
          }
        case IntelligenceActionType.requestAccountDeletion:
          await _openCoachRoute('/help/delete-account', push: true);
        case IntelligenceActionType.signOut:
          await CloudBeforeSignOutSync.runBounded();
          await Supabase.instance.client.auth.signOut();
          if (Supabase.instance.client.auth.currentSession != null) {
            throw StateError('sign_out_readback_failed');
          }
          if (mounted) {
            _appendToolReceipt(
              tr('Signed out successfully.', 'تم تسجيل الخروج بنجاح.'),
            );
          }
        case IntelligenceActionType.saveMemory:
        case IntelligenceActionType.healthCommand:
          if (!await _commitPreparedCoachNativeAction(
            action,
            preparedNative,
            checkWritePermission: checkWritePermission,
          )) {
            return false;
          }
        case IntelligenceActionType.smartPlan:
          if (!await _executeSmartPlanAction(action)) return false;
        case IntelligenceActionType.readHealthData:
          if (!await _executeCoachHealthRead(action)) return false;
      }
      if (action.operationId case final operationId?) {
        completedActionOperationIds.add(operationId);
      }
      succeeded = true;
      return true;
    } on _CoachHealthWritePermissionDenied {
      if (mounted) {
        _appendToolReceipt(
          tr(
            'Write permission changed during this action. Review the shield setting and prepare the action again.',
            'تغير إذن الكتابة أثناء هذا الإجراء. راجع إعداد الدرع وجهّز الإجراء مجددًا.',
          ),
          verifiedResult: false,
        );
      }
      return false;
    } on CoachMealConflict catch (error) {
      if (mounted) _showCoachMealConflict(error);
      return false;
    } on CoachNativeConflict catch (error) {
      if (mounted) _showCoachNativeConflict(error);
      return false;
    } on Object catch (error) {
      if (!mounted) return false;
      if (action.type == IntelligenceActionType.healthCommand) {
        _appendToolReceipt(
          _healthActionFailureText(error),
          verifiedResult: false,
        );
        return false;
      }
      if (tracksInlineNavigation) {
        _updateState(
          () => actionExecutionPhases[executionKey] =
              _CoachActionExecutionPhase.failed,
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'The action was not completed. Your data stayed unchanged; review the value and try again.',
              'لم يُنفذ الإجراء. بقيت بياناتك دون تغيير؛ راجع القيمة وحاول مجددًا.',
            ),
          ),
        ),
      );
      return false;
    } finally {
      permissionSubscription?.close();
      executingActionKeys.remove(executionKey);
      if (mounted && succeeded && tracksInlineNavigation) {
        _updateState(() => actionExecutionPhases.remove(executionKey));
      }
    }
  }

  Future<void> _openCoachRoute(
    String path, {
    bool push = false,
    DiaryRouteDay? day,
  }) => day == null
      ? ref.read(intelligenceCenterNavigationExecutorProvider)(
          context,
          path,
          push,
        )
      : ref.read(intelligenceCenterDiaryNavigationExecutorProvider)(
          context,
          path,
          push,
          day,
        );

  Future<void> _openCoachDiaryRoute(
    String path, {
    int? dayOffset,
    bool push = false,
    String? overviewDayKey,
  }) async {
    final owner = _captureCoachMealOwner();
    final ownerId = owner.database.localOwnerId;
    try {
      owner.scope.check(ownerId);
      final inherited = dayOffset == null && overviewDayKey == null
          ? DiaryRouteDay.fromSelection(context, ref)
          : null;
      if (inherited != null) {
        await _openCoachRoute(path, push: push, day: inherited);
        return;
      }
      final enteredAt = ref.read(intelligenceConversationClockProvider)();
      final policy = overviewDayKey == null
          ? await ref.read(coachDiaryPolicyProvider.future)
          : const DiaryDayPolicy.calendar();
      owner.scope.check(ownerId);
      final civil = policy
          .resolve(occurredAt: enteredAt, persistedDayKey: overviewDayKey)
          .civilDate;
      final date = DateTime(
        civil.year,
        civil.month,
        civil.day + (dayOffset ?? 0),
      );
      await _openCoachRoute(
        path,
        push: push,
        day: DiaryRouteDay(date: date, database: owner.database),
      );
    } finally {
      owner.dispose();
    }
  }

  Future<T> _runCoachPermissionBoundWrite<T>(
    Future<T> Function(bool Function() canWrite) action,
  ) async {
    var revoked =
        ref.read(coachActionPermissionModeProvider) ==
        CoachActionPermissionMode.readOnly;
    final subscription = ref.listenManual(coachActionPermissionModeProvider, (
      previous,
      next,
    ) {
      if (next == CoachActionPermissionMode.readOnly) revoked = true;
    });
    bool canWrite() =>
        !revoked &&
        mounted &&
        ref.read(coachActionPermissionModeProvider) !=
            CoachActionPermissionMode.readOnly;
    try {
      if (!canWrite()) throw StateError('coach_write_permission_revoked');
      return await action(canWrite);
    } finally {
      subscription.close();
    }
  }

  bool Function() _captureCoachSettingsOwnerGuard() {
    final database = ref.read(databaseProvider);
    final preferences = ref.read(preferencesRepositoryProvider);
    final witness = ref.read(coachNativeOwnerWitnessProvider);
    final epoch = conversationPersistenceEpoch;
    return () =>
        mounted &&
        conversationPersistenceEpoch == epoch &&
        preferences.localOwnerId == database.localOwnerId &&
        (witness == null || witness.readOwner() == database.localOwnerId) &&
        identical(ref.read(databaseProvider), database) &&
        identical(ref.read(preferencesRepositoryProvider), preferences);
  }

  BilActionReceipt _coachSettingReceipt(
    IntelligenceAction action,
    AppSettingsOperation operation, {
    bool undone = false,
  }) => BilActionReceipt(
    actionId: action.id,
    committed: true,
    completedAt: operation.committedAt,
    entityType: 'app_setting',
    entityId: operation.field == 'themeMode' ? 'theme_mode' : 'locale',
    before: {
      'value': operation.beforeValue,
      'revision': operation.beforeRevision,
    },
    after: {'value': operation.afterValue, 'revision': operation.afterRevision},
    toolId: action.toolId,
    operationId: operation.operationId,
    undoable: true,
    undoneAt: undone ? operation.undoneAt : null,
  );

  Map<String, Object?> _reminderReceiptMap(DailyReminder reminder) => {
    'enabled': reminder.enabled,
    'hour': reminder.hour,
    'minute': reminder.minute,
  };

  Future<void> _retireDurableAction(IntelligenceAction action) async {
    var changed = false;
    void retire() {
      for (var index = 0; index < messages.length; index += 1) {
        final message = messages[index];
        final retained = message.actionLinks
            .where(
              (candidate) => action.operationId != null
                  ? candidate.operationId != action.operationId
                  : candidate.type != action.type || candidate.id != action.id,
            )
            .toList(growable: false);
        if (retained.length == message.actionLinks.length) continue;
        messages[index] = message.copyWith(actionLinks: retained);
        changed = true;
      }
    }

    if (mounted) {
      _updateState(retire);
    } else {
      // The state object and its captured repositories remain valid while an
      // already-started commit finishes. Avoid setState/WidgetRef, but queue a
      // newer action-free snapshot after dispose's best-effort save.
      retire();
    }
    if (changed) await _saveConversation();
  }

  void _showActionCompleted(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _coachDateLabel(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  void _appendToolReceipt(
    String text, {
    BilActionReceipt? receipt,
    Future<void> Function()? undo,
    Future<BilActionReceipt> Function(void Function() checkWritePermission)?
    undoReadback,
    CoachMealCommit? mealCommit,
    CoachMessagePresentation? presentation,
    String? presentationOwnerKey,
    bool verifiedResult = true,
  }) {
    if (!mounted) return;
    final messageId = 'tool-${DateTime.now().microsecondsSinceEpoch}';
    _updateState(() {
      messages.add(
        IntelligenceMessage(
          id: messageId,
          role: IntelligenceMessageRole.bil,
          kind: IntelligenceMessageKind.action,
          text: text,
          createdAt: DateTime.now(),
          presentation: presentation,
          archivedPresentationOwnerKey: presentationOwnerKey,
          evidence: [
            if (verifiedResult) 'BIL verified tool result',
            if (receipt != null) jsonEncode(receipt.toStructuredPayload()),
          ],
          confidence: 1,
        ),
      );
      if (receipt != null &&
          (undo != null || undoReadback != null) &&
          receipt.undoable) {
        undoOperations[messageId] = _CoachUndoOperation(
          receipt: receipt,
          undo: undo,
          undoReadback: undoReadback,
          mealCommit: mealCommit,
        );
      }
    });
    _scrollToLatest();
    unawaited(_saveConversation());
  }

  bool _isCoachUndoRequest(String value) {
    final normalized = value.trim().toLowerCase();
    return const {
      'undo',
      'undo that',
      'revert',
      'تراجع',
      'تراجع عن ذلك',
    }.contains(normalized);
  }

  Future<void> _undoLatestCoachAction() async {
    final messageId = messages.reversed
        .map((message) => message.id)
        .firstWhere(
          (id) => undoOperations[id]?.completed == false,
          orElse: () => '',
        );
    if (messageId.isEmpty) {
      _appendToolReceipt(
        tr(
          'There is no recent reversible action.',
          'لا يوجد إجراء حديث قابل للتراجع.',
        ),
        verifiedResult: false,
      );
      return;
    }
    await _undoCoachAction(messageId);
  }

  Future<void> _undoCoachAction(String messageId) async {
    final operation = undoOperations[messageId];
    if (operation == null || operation.completed || operation.running) return;
    final epoch = conversationPersistenceEpoch;
    bool stillShowing() =>
        mounted &&
        epoch == conversationPersistenceEpoch &&
        identical(undoOperations[messageId], operation) &&
        messages.any((message) => message.id == messageId);
    bool mayWrite() =>
        mounted &&
        ref.read(coachActionPermissionModeProvider) !=
            CoachActionPermissionMode.readOnly;
    void showPermissionRequired() => _showActionCompleted(
      tr(
        'This action needs write permission. Change the shield setting to continue.',
        'يحتاج هذا الإجراء إلى إذن كتابة. غيّر إعداد الدرع للمتابعة.',
      ),
    );
    if (!mayWrite()) {
      showPermissionRequired();
      return;
    }
    var revoked = false;
    void checkWritePermission() {
      if (revoked || !mayWrite()) throw const _CoachUndoPermissionDenied();
    }

    final permissionSubscription = ref.listenManual(
      coachActionPermissionModeProvider,
      (previous, next) {
        if (next == CoachActionPermissionMode.readOnly) revoked = true;
      },
    );
    _updateState(() => operation.running = true);
    try {
      checkWritePermission();
      final readback = operation.undoReadback;
      final BilActionReceipt receipt;
      if (readback != null) {
        receipt = await readback(checkWritePermission);
      } else {
        await operation.undo!();
        receipt = BilActionReceipt(
          actionId: operation.receipt.actionId,
          operationId: operation.receipt.operationId,
          committed: true,
          completedAt: operation.receipt.completedAt,
          entityType: operation.receipt.entityType,
          entityId: operation.receipt.entityId,
          refreshTargets: operation.receipt.refreshTargets,
          before: operation.receipt.before,
          after: operation.receipt.after,
          toolId: operation.receipt.toolId,
          undoneAt: DateTime.now(),
        );
      }
      if (!stillShowing()) return;
      _updateState(() {
        operation.completed = true;
        undoOperations.remove(messageId);
      });
      _appendToolReceipt(
        tr('The previous action was undone.', 'تم التراجع عن الإجراء السابق.'),
        receipt: receipt,
      );
    } on _CoachUndoPermissionDenied {
      if (stillShowing()) showPermissionRequired();
    } on CoachMealConflict catch (error) {
      if (stillShowing()) _showCoachMealConflict(error);
    } on CoachNativeConflict catch (error) {
      if (stillShowing()) _showCoachNativeConflict(error);
    } on Object {
      if (stillShowing()) {
        _showActionCompleted(
          tr(
            'Undo could not be completed. Review your current data.',
            'تعذر إكمال التراجع. راجع بياناتك الحالية.',
          ),
        );
      }
    } finally {
      permissionSubscription.close();
      if (stillShowing()) _updateState(() => operation.running = false);
    }
  }

  Future<void> _recordFeedback(
    IntelligenceMessage message,
    bool helpful,
  ) async {
    final previous = messageFeedback[message.id];
    _updateState(() => messageFeedback[message.id] = helpful);
    try {
      await const AiCoachFeedbackService().record(
        responseId: message.id,
        helpful: helpful,
        locale: BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
        runtime:
            messageRuntimes[message.id] ?? CoachAnswerRuntime.localFallback,
      );
      if (!mounted) return;
      _showActionCompleted(
        tr('Thanks — your feedback was saved.', 'شكرًا — تم حفظ ملاحظتك.'),
      );
    } on Object {
      if (!mounted) return;
      _updateState(() {
        if (previous == null) {
          messageFeedback.remove(message.id);
        } else {
          messageFeedback[message.id] = previous;
        }
      });
      _showActionCompleted(
        tr('Feedback could not be saved right now.', 'تعذر حفظ الملاحظة الآن.'),
      );
    }
  }

  Future<void> _reportCoachAnswer(
    IntelligenceMessage message,
    AiCoachAnswerReportDraft draft,
  ) async {
    if (!_coachMessageVisitIsCurrent() ||
        reportedMessages.contains(message.id)) {
      return;
    }
    _updateState(() => reportedMessages.add(message.id));
    try {
      await ref
          .read(aiCoachSafetyReportServiceProvider)
          .submit(
            responseId: message.id,
            answerText: message.text,
            reason: draft.reason,
            explicitConsentAccepted: draft.explicitConsentAccepted,
            userNote: draft.optionalNote,
            locale: BilLocalePolicy.canonicalTag(
              Localizations.localeOf(context),
            ),
            runtime:
                messageRuntimes[message.id] ?? CoachAnswerRuntime.localFallback,
          );
      if (!mounted || !_coachMessageVisitIsCurrent()) return;
      final scheme = Theme.of(context).colorScheme;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Row(
            children: [
              Icon(Icons.check_circle_rounded, color: scheme.primary, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr(
                    'Report submitted for safety review.',
                    'تم إرسال البلاغ لمراجعة السلامة.',
                  ),
                  style: TextStyle(color: scheme.onSurface),
                ),
              ),
            ],
          ),
        ),
      );
    } on Object {
      if (!mounted || !_coachMessageVisitIsCurrent()) return;
      _updateState(() => reportedMessages.remove(message.id));
      _showActionCompleted(
        tr(
          'The report could not be sent. Please try again.',
          'تعذر إرسال البلاغ. حاول مرة أخرى.',
        ),
      );
    }
  }

  void usePrompt(String value) {
    // The retained opening row stays visible during a reply, but must not
    // overwrite a new draft or queue another turn while that reply is pending.
    if (sending || conversationRestarting) return;
    question.text = value;
    ask();
  }

  Future<void> _openAiCoachSettings() async {
    await context.push('/settings/ai-coach');
    if (!mounted) return;
    _updateState(() {
      lastServiceStatus = CoachServiceStatus.ready;
      lastRuntime = CoachAnswerRuntime.onDevice;
    });
  }
}
