part of 'intelligence_center_page.dart';

// Native I/O boundaries stay injectable so cancellation, permissions and late
// results can be exercised without opening hardware or making a paid request.
final intelligenceCoachImagePickerProvider =
    Provider<BilRecoverableImagePicker>(
      (ref) => BilRecoverableImagePicker.instance,
    );
final intelligenceCoachImageAnalysisProvider =
    Provider<MealImageAnalysisService Function(String)>(
      (ref) =>
          (locale) => MealImageAnalysisService(requestedLocale: locale),
    );
final intelligenceCoachMealVisionConsentProvider =
    Provider<Future<bool> Function(BuildContext)>((ref) {
      return ensureMealVisionConsent;
    });

final intelligenceCoachMediaRuntimePermissionProvider =
    Provider<Future<BilRuntimePermissionState> Function(BilRuntimeCapability)>(
      (ref) => const BilRuntimePermissionPolicy().status,
    );

/// Local catalog rows only. This does not call the network-first search or
/// create a second food store; an unavailable local identity stays unresolved.
final intelligenceCoachMediaCatalogProvider =
    Provider<CoachMediaCatalogLookup Function(String)>((ref) {
      final repository = ref.watch(foodRepositoryProvider);
      return (ownerKey) => (input) async {
        final rows = await repository.getFoods();
        final query = FoodSearchNormalizer.normalize(input.name ?? '');
        final barcode = input.source == CoachMediaFoodSource.barcode
            ? BarcodeIdentity.parse(input.barcode ?? '')
            : null;
        final matched = rows.where((row) {
          if (barcode != null) {
            final candidate = BarcodeIdentity.parse(row.barcode ?? '');
            return barcode.isValid &&
                candidate.isValid &&
                barcode.digits == candidate.digits;
          }
          return query.isNotEmpty &&
              (FoodSearchNormalizer.normalize(row.name) == query ||
                  FoodSearchNormalizer.normalize(row.arabicName ?? '') ==
                      query);
        });
        return [
          for (final row in matched)
            if (CoachMediaCatalogEntry.fromLocalFood(row, ownerKey: ownerKey)
                case final CoachMediaCatalogEntry entry)
              entry,
        ];
      };
    });

/// A no-match can offer real installed-catalog candidates for explicit user
/// selection. This never calls network/community enrichment or saves a row.
final intelligenceCoachInstalledCatalogProvider =
    Provider<CoachMediaInstalledCatalogLookup Function(String)>((ref) {
      final database = ref.watch(databaseProvider);
      final expectedOwner = LocalDatabaseScope.keyForOwner(
        database.localOwnerId,
      );
      final resolver = ref.watch(activeMobileCatalogResolverProvider);
      var active = true;
      ref.onDispose(() => active = false);
      return (ownerKey) => CoachMediaInstalledCatalogLookup(
        openCatalog: resolver.openIfAvailable,
        ownerKey: expectedOwner,
        isCurrent: () => active && ref.mounted && ownerKey == expectedOwner,
      );
    });

typedef _CoachBarcodeIngress = ({
  String barcode,
  AppDatabase database,
  DateTime occurredAt,
  DateTime? explicitDate,
});

final class _CoachMediaPageRequest {
  _CoachMediaPageRequest({
    required this.operationId,
    required this.owner,
    required this.attempt,
  });
  final String operationId;
  final _CoachMealOwnerHandle owner;
  final CoachMediaAttempt attempt;
  DateTime? diaryDay;
  DateTime? occurredAt;
  ProviderSubscription<CoachActionPermissionMode>? permissionSubscription;
  StreamSubscription<String?>? ownerSubscription;
  final capabilities = <BilRuntimeCapability>[];
  bool retainOwner = false;
  final visionReviewLifetime = MealVisionReviewLifetime();
  VoidCallback? releaseVoiceDraftListener;
  void cancel() {
    attempt.cancel();
    visionReviewLifetime.retire();
  }

  void dispose() {
    visionReviewLifetime.retire();
    attempt.dispose();
    permissionSubscription?.close();
    unawaited(ownerSubscription?.cancel());
    releaseVoiceDraftListener?.call();
    releaseVoiceDraftListener = null;
    if (!retainOwner) owner.dispose();
  }
}

extension _IntelligenceVisionFlow on _IntelligenceCenterPageState {
  _CoachMediaPageRequest _newCoachMediaRequest() {
    final owner = _captureCoachMealOwner();
    final epoch = conversationPersistenceEpoch;
    final ownerKey = LocalDatabaseScope.keyForOwner(
      owner.database.localOwnerId,
    );
    final permission = ref.read(coachActionPermissionModeProvider);
    final foodScope = CoachFoodOwnerScope(
      captured: CoachFoodOwnerStamp(ownerKey: ownerKey, epoch: epoch),
      readCurrent: () {
        owner.scope.check(owner.database.localOwnerId);
        return CoachFoodOwnerStamp(
          ownerKey: ownerKey,
          epoch: conversationPersistenceEpoch,
        );
      },
    );
    final request = _CoachMediaPageRequest(
      operationId: 'media:${const Uuid().v4()}',
      owner: owner,
      attempt: CoachMediaAttempt(
        ownerScope: foodScope,
        conversationEpoch: epoch,
        requestGeneration: requestGeneration,
        readConversationEpoch: () => conversationPersistenceEpoch,
        readRequestGeneration: () => requestGeneration,
        isAuthorized: () =>
            mounted &&
            conversationReady &&
            !coachInBackground &&
            ref.read(coachActionPermissionModeProvider) == permission,
      ),
    );
    request.permissionSubscription = ref.listenManual(
      coachActionPermissionModeProvider,
      (_, next) {
        if (next != permission) request.cancel();
      },
    );
    // The captured scope already rejects late results. Also retire its visible
    // local photo routes immediately on a delivered owner transition.
    final witness = ref.read(coachNativeOwnerWitnessProvider);
    request.ownerSubscription = witness?.changes.listen((nextOwner) {
      if (nextOwner != owner.database.localOwnerId) request.cancel();
    }, onError: (Object _, StackTrace _) => request.cancel());
    return request;
  }

  Future<bool> _mediaRequestCurrent(_CoachMediaPageRequest request) async {
    if (!request.attempt.isCurrent) {
      request.cancel();
      return false;
    }
    for (final capability in request.capabilities) {
      try {
        final status = await ref.read(
          intelligenceCoachMediaRuntimePermissionProvider,
        )(capability);
        if (!request.attempt.isCurrent ||
            status != BilRuntimePermissionState.granted) {
          request.cancel();
          return false;
        }
      } on Object {
        request.cancel();
        return false;
      }
    }
    return request.attempt.isCurrent;
  }

  void _cancelCoachMediaRequests({bool notify = true}) {
    foodMediaRequest?.dispose();
    voiceMediaRequest?.dispose();
    voiceTranscriptBridge.cancel();
    foodMediaRequest = null;
    voiceMediaRequest = null;
    queuedMediaBarcode = null;
    if (notify && mounted) {
      _updateState(() {
        analyzingFoodImage = false;
        foodImageFlowOpening = false;
      });
    }
  }

  void _finishFoodMediaRequest(_CoachMediaPageRequest request) {
    request.dispose();
    if (!identical(foodMediaRequest, request)) return;
    foodMediaRequest = null;
    if (!mounted) return;
    ref.read(aiCoachUsageRefreshProvider.notifier).requestAuthoritativeReload();
    ref.invalidate(aiVisionCreditStateProvider);
    _updateState(() {
      analyzingFoodImage = false;
      foodImageFlowOpening = false;
    });
    final next = queuedMediaBarcode;
    queuedMediaBarcode = null;
    if (next != null) {
      unawaited(_reviewBarcodeInChat(next.barcode, ingress: next));
    }
  }

  void _showMediaIssue(CoachMediaFoodIssue issue) {
    if (!mounted) return;
    final copy = CoachMediaBridgeCopy(arabic: arabic);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${copy.issue(issue)} ${copy.noFoodLogged}')),
    );
  }

  CoachMediaFoodBridge _foodMediaBridge(_CoachMediaPageRequest request) =>
      CoachMediaFoodBridge(
        lookupLocal: ref.read(intelligenceCoachMediaCatalogProvider)(
          request.attempt.ownerScope.captured.ownerKey,
        ),
      );

  Future<CoachMediaFoodReady?> _matchMediaFood(
    _CoachMediaPageRequest request,
    CoachMediaFoodBridge bridge,
    CoachMediaFoodInput input, {
    void Function(CoachMediaFoodIssue issue)? onIssue,
  }) async {
    void report(CoachMediaFoodIssue issue) {
      if (onIssue != null) {
        onIssue(issue);
      } else {
        _showMediaIssue(issue);
      }
    }

    var found = await bridge.lookup(input: input, attempt: request.attempt);
    if (!await _mediaRequestCurrent(request) || !mounted) return null;
    if (input.source == CoachMediaFoodSource.photo &&
        found is CoachMediaFoodUnresolved &&
        found.issue == CoachMediaFoodIssue.noMatch) {
      final installed = ref.read(intelligenceCoachInstalledCatalogProvider)(
        request.attempt.ownerScope.captured.ownerKey,
      );
      found = await CoachMediaFoodBridge(
        lookupLocal: (candidate) =>
            installed.lookup(candidate.name!, request.attempt),
      ).lookup(input: input, attempt: request.attempt);
      if (!await _mediaRequestCurrent(request) || !mounted) return null;
    }
    if (found is! CoachMediaFoodMatches) {
      report((found as CoachMediaFoodUnresolved).issue);
      return null;
    }
    // This existing picker deliberately starts with no selected food, even
    // for one result. A barcode alone must not choose the first product.
    final selected = await showTrustedVisionFoodMatchDialog(
      context,
      recognizedName: input.source == CoachMediaFoodSource.barcode
          ? '${tr('Barcode', 'الباركود')}: ${BarcodeIdentity.parse(input.barcode!).digits}'
          : input.name!,
      foods: found.candidates.map((entry) => entry.row).toList(),
      // Only the Coach adapter has already validated an owner-bound modern
      // Food V2 label snapshot. Standard Vision remains verified-catalog only.
      evidenceOwnerKey: request.attempt.ownerScope.captured.ownerKey,
      lifetime: request.visionReviewLifetime,
    );
    if (!await _mediaRequestCurrent(request) || selected == null) return null;
    final entries = found.candidates
        .where((entry) => identical(entry.row, selected))
        .toList();
    if (entries.length != 1) {
      report(CoachMediaFoodIssue.selectionRequired);
      return null;
    }
    var result = bridge.select(matches: found, selected: entries.single);
    if (result is CoachMediaFoodUnresolved &&
        const {
          CoachMediaFoodIssue.missingQuantity,
          CoachMediaFoodIssue.missingDensity,
          CoachMediaFoodIssue.missingUnitWeight,
          CoachMediaFoodIssue.unsupportedUnit,
        }.contains(result.issue)) {
      final grams = await _askMediaGrams(request, issue: result.issue);
      if (!await _mediaRequestCurrent(request) || grams == null) return null;
      result = bridge.select(
        matches: found,
        selected: entries.single,
        reviewedInput: input.withUserQuantity(grams, 'g'),
      );
    }
    if (result is CoachMediaFoodReady) return result;
    report((result as CoachMediaFoodUnresolved).issue);
    return null;
  }

  Future<double?> _askMediaGrams(
    _CoachMediaPageRequest request, {
    required CoachMediaFoodIssue issue,
  }) async {
    if (!await _mediaRequestCurrent(request) || !mounted) return null;
    return showDialog<double>(
      context: context,
      builder: (_) => guardMealVisionReview(
        lifetime: request.visionReviewLifetime,
        child: _CoachMediaGramsDialog(
          request: request,
          issue: issue,
          copy: CoachMediaBridgeCopy(arabic: arabic),
        ),
      ),
    );
  }

  Future<void> _reviewBarcodeInChat(
    String rawBarcode, {
    _CoachBarcodeIngress? ingress,
  }) async {
    if (!mounted || !conversationReady || sending) return;
    final capture =
        ingress ??
        (
          barcode: rawBarcode,
          occurredAt: ref.read(intelligenceConversationClockProvider)().toUtc(),
          explicitDate: DiaryRouteDay.fromSelection(context, ref)?.date,
          database: ref.read(databaseProvider),
        );
    if (!identical(capture.database, ref.read(databaseProvider))) return;
    if (foodImageFlowOpening) {
      foodMediaRequest?.cancel();
      queuedMediaBarcode = capture;
      return;
    }
    questionFocus.unfocus();
    final request = _newCoachMediaRequest();
    foodMediaRequest = request;
    _updateState(() => foodImageFlowOpening = true);
    if (listening || voiceCaptureStarting) {
      unawaited(_stopVoiceCapture(resetMode: true));
    }
    try {
      if (!await _assignMediaDiaryDay(
        request,
        enteredAt: capture.occurredAt,
        explicitDate: capture.explicitDate,
      )) {
        return;
      }
      request.occurredAt = capture.occurredAt;
      final bridge = _foodMediaBridge(request);
      final ready = await _matchMediaFood(
        request,
        bridge,
        CoachMediaFoodInput(
          source: CoachMediaFoodSource.barcode,
          requestId: request.operationId,
          barcode: rawBarcode,
        ),
      );
      if (ready == null || !await _mediaRequestCurrent(request)) return;
      final review = bridge.takeReview([ready]);
      if (review != null && await _mediaRequestCurrent(request)) {
        await _handoffMediaFoodReview(request, review);
      }
    } on Object {
      if (request.attempt.isCurrent) {
        _showMediaIssue(CoachMediaFoodIssue.unavailable);
      }
    } finally {
      _finishFoodMediaRequest(request);
    }
  }

  Future<void> _analyzeFoodImageInChat() async {
    if (!mounted || !conversationReady || foodImageFlowOpening || sending) {
      return;
    }
    questionFocus.unfocus();
    final clock = ref.read(intelligenceConversationClockProvider);
    final enteredAt = clock();
    final explicitDate = DiaryRouteDay.fromSelection(context, ref)?.date;
    final request = _newCoachMediaRequest();
    MealVisionEstimateVisit? estimateVisit;
    foodMediaRequest = request;
    _updateState(() => foodImageFlowOpening = true);
    if (listening || voiceCaptureStarting) {
      unawaited(_stopVoiceCapture(resetMode: true));
    }
    try {
      if (!await _assignMediaDiaryDay(
            request,
            enteredAt: enteredAt,
            explicitDate: explicitDate,
          ) ||
          !mounted) {
        return;
      }
      final copy = MealVisionUiCopy.ofLocale(Localizations.localeOf(context));
      final service = ref.read(intelligenceCoachImageAnalysisProvider)(
        BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
      );
      if (service.usesGeminiEstimates) {
        estimateVisit = MealVisionEstimateVisit.capture(
          database: request.owner.database,
          isCurrentDatabase: () =>
              mounted &&
              request.attempt.isCurrent &&
              identical(ref.read(databaseProvider), request.owner.database),
        );
        if (estimateVisit == null) return;
      }
      final consent = service.usesGeminiEstimates
          ? await ensureMealVisionEstimateConsent(
              context,
              isCurrent: () =>
                  mounted &&
                  request.attempt.isCurrent &&
                  estimateVisit?.current == true,
            )
          : await ref.read(intelligenceCoachMealVisionConsentProvider)(context);
      if (!consent || !await _mediaRequestCurrent(request) || !mounted) return;
      final source = await showBilPearlBottomSheet<ImageSource>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                key: const Key('ai-coach-image-source-camera'),
                leading: const Icon(Icons.camera_alt_outlined),
                title: Text(copy.text('take')),
                onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
              ),
              ListTile(
                key: const Key('ai-coach-image-source-gallery'),
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(copy.text('choose')),
                onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
              ),
              ListTile(
                key: const Key('ai-coach-image-source-cancel'),
                leading: const Icon(Icons.close),
                title: Text(copy.text('cancel')),
                onTap: () => Navigator.pop(sheetContext),
              ),
            ],
          ),
        ),
      );
      if (source == null || !await _mediaRequestCurrent(request) || !mounted) {
        return;
      }
      final XFile? image;
      DateTime? occurredAt;
      if (source == ImageSource.gallery) {
        image = await ref
            .read(intelligenceCoachImagePickerProvider)
            .pickImage(
              purpose: BilImagePickerPurpose.coachFoodPhoto,
              source: ImageSource.gallery,
              maxWidth: 2048,
              maxHeight: 2048,
              imageQuality: 88,
              requestFullMetadata: false,
            );
        if (image != null) occurredAt = clock().toUtc();
      } else {
        if (!await _ensureCoachRuntimePermission(
              BilRuntimeCapability.camera,
              isCurrent: () => request.attempt.isCurrent,
            ) ||
            !await _mediaRequestCurrent(request)) {
          return;
        }
        request.capabilities.add(BilRuntimeCapability.camera);
        if (!await _mediaRequestCurrent(request) || !mounted) return;
        image = await Navigator.of(context).push<XFile>(
          MaterialPageRoute<XFile>(
            builder: (_) => BilCameraCapturePage(
              title: tr('Food photo', 'صورة الطعام'),
              captureLabel: tr('Capture', 'التقاط'),
              onPhotoSelected: (_) => occurredAt = clock().toUtc(),
            ),
          ),
        );
      }
      final captureInstant = occurredAt ?? clock().toUtc();
      if (image == null || !await _mediaRequestCurrent(request) || !mounted) {
        return;
      }
      request.occurredAt = captureInstant;
      _updateState(() => analyzingFoodImage = true);
      final analysis = service.usesGeminiEstimates
          ? await service.analyzeForOwner(
              image,
              isCurrent: () => mounted && request.attempt.isCurrent,
            )
          : await service.analyze(image);
      if (!await _mediaRequestCurrent(request) || !mounted) return;
      _updateState(() => analyzingFoodImage = false);
      if (analysis.schemaVersion == 2) {
        final visit = estimateVisit;
        if (visit == null || !visit.current) return;
        final reviewed = await showGeminiVisionEstimateReview(
          context,
          analysis: analysis,
          imagePath: image.path,
          isCurrent: () =>
              mounted && request.attempt.isCurrent && visit.current,
          lifetime: visit.lifetime,
        );
        if (reviewed != null &&
            reviewed.isNotEmpty &&
            await _mediaRequestCurrent(request) &&
            mounted &&
            visit.current) {
          await _handoffGeminiVisionEstimate(
            request,
            analysis.requestId,
            reviewed,
            visit,
          );
        }
        return;
      }
      final bridge = _foodMediaBridge(request);
      final mediaCopy = CoachMediaBridgeCopy(arabic: arabic);
      var ready = <CoachMediaFoodReady>[];
      final selections = await showMealImageReviewDialog(
        context,
        analysis: analysis,
        imagePath: image.path,
        photographedAt: captureInstant.toLocal(),
        lifetime: request.visionReviewLifetime,
        onConfirm: (drafts) async {
          if (!await _mediaRequestCurrent(request)) {
            return const MealVisionReviewDecision.retired();
          }
          final matched = <CoachMediaFoodReady>[];
          for (final selection in drafts) {
            final candidate = selection.candidate;
            final guessed =
                candidate.amount == selection.amount &&
                (candidate.unit ?? '').trim().toLowerCase() ==
                    selection.unit.trim().toLowerCase();
            final unit =
                const {
                  'piece',
                  'pieces',
                  'item',
                  'items',
                }.contains(selection.unit.trim().toLowerCase())
                ? 'item'
                : selection.unit;
            CoachMediaFoodIssue? issue;
            final result = await _matchMediaFood(
              request,
              bridge,
              CoachMediaFoodInput(
                source: CoachMediaFoodSource.photo,
                requestId: request.operationId,
                name: candidate.name,
                amount: selection.amount,
                unit: unit,
                quantityKind: guessed
                    ? CoachFoodQuantityKind.estimated
                    : CoachFoodQuantityKind.userDeclared,
                recognitionConfidence: candidate.confidence,
              ),
              onIssue: (value) => issue = value,
            );
            if (!await _mediaRequestCurrent(request)) {
              return const MealVisionReviewDecision.retired();
            }
            if (result == null) {
              return issue == null
                  ? const MealVisionReviewDecision.cancelled()
                  : MealVisionReviewDecision.retry(
                      '${mediaCopy.issue(issue!)} ${mediaCopy.noFoodLogged}',
                    );
            }
            matched.add(result);
          }
          ready = matched;
          return const MealVisionReviewDecision.accepted();
        },
      );
      if (!await _mediaRequestCurrent(request) ||
          selections == null ||
          selections.isEmpty ||
          ready.isEmpty) {
        return;
      }
      final review = bridge.takeReview(ready);
      if (review != null && await _mediaRequestCurrent(request)) {
        await _handoffMediaFoodReview(request, review);
      }
    } on MealImageAnalysisException catch (error) {
      if (!mounted || !request.attempt.isCurrent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message(
              arabic: arabic,
              languageCode: BilLocalePolicy.canonicalTag(
                Localizations.localeOf(context),
              ),
            ),
          ),
        ),
      );
    } on Object {
      if (!mounted || !request.attempt.isCurrent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Food image analysis failed. Nothing was logged.',
              'فشل تحليل صورة الطعام. لم يُسجّل شيء.',
            ),
          ),
        ),
      );
    } finally {
      estimateVisit?.dispose();
      _finishFoodMediaRequest(request);
    }
  }

  Future<bool> _assignMediaDiaryDay(
    _CoachMediaPageRequest request, {
    required DateTime enteredAt,
    required DateTime? explicitDate,
  }) async {
    final day = await resolveDiaryCaptureDay(
      container: ProviderScope.containerOf(context, listen: false),
      database: request.owner.database,
      isCurrent: () => mounted && request.attempt.isCurrent,
      enteredAt: enteredAt,
      explicitDate: explicitDate,
    );
    if (day == null || !mounted || !request.attempt.isCurrent) return false;
    request.diaryDay = DateUtils.dateOnly(day.localDisplayDate);
    return true;
  }
}
