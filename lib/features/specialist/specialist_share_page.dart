import 'dart:async';

import '../../shared/widgets/bil_pearl_material.dart';
import '../web_diary/web_diary_print.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:uuid/uuid.dart';

import 'specialist_private_report_print.dart';
import 'specialist_proposal_draft_store.dart';
import 'specialist_share_adapters.dart';
import 'specialist_share_repository.dart';

part 'specialist_share_widgets.dart';
part 'specialist_proposal_draft_actions.dart';

typedef SpecialistPlanDraftOpener =
    Future<void> Function(
      BuildContext context,
      String ownerId,
      SpecialistSavedProposalDraft draft,
      bool Function() isCurrent,
      Stream<void> sessionEnd,
    );

final class SpecialistSharePage extends StatefulWidget {
  const SpecialistSharePage({
    required this.gateway,
    required this.loadSnapshot,
    this.loadDraftStore,
    this.openRecipeDraft,
    this.openPlanDraft,
    super.key,
  });

  final SpecialistShareGateway gateway;
  final SpecialistSnapshotLoader loadSnapshot;
  final SpecialistDraftStoreLoader? loadDraftStore;
  final Future<void> Function(
    BuildContext context,
    String ownerId,
    SpecialistSavedProposalDraft draft,
    bool Function() isCurrent,
  )?
  openRecipeDraft;
  final SpecialistPlanDraftOpener? openPlanDraft;

  @override
  State<SpecialistSharePage> createState() => _SpecialistSharePageState();
}

final class _SpecialistSharePageState extends State<SpecialistSharePage>
    with WidgetsBindingObserver {
  static const _refreshInterval = Duration(seconds: 10);
  static const _viewLifetime = Duration(seconds: 15);

  final _code = TextEditingController();
  final _proposalTitle = TextEditingController();
  final _proposalItems = TextEditingController();
  final _proposalSteps = TextEditingController();
  final _scopes = <SpecialistScope>{};
  final _privatePrint = SpecialistPrivateReportPrint();

  StreamSubscription<String?>? _ownerSubscription;
  StreamController<void>? _planReviewSessionEnd;
  SpecialistShareRepository? _repository;
  String? _sessionOwner;
  int _sessionEpoch = 0;
  bool _foreground = true;
  bool _busy = false;
  bool _inviting = false;
  String? _notice;
  List<SpecialistGrant> _grants = const [];
  bool _hasMore = false;

  SpecialistRecipient? _recipient;
  SpecialistPeriod? _period;
  DateTime? _inviteExpiry, _accessExpiry;
  SpecialistInvitation? _draft;

  SpecialistGrant? _opened;
  SpecialistReport? _report;
  List<SpecialistProposal>? _proposals;
  List<int> _proposalCursors = const [0];
  List<SpecialistSavedProposalDraft> _savedProposalDrafts = const [];
  int _savedDraftRequest = 0;
  SpecialistProposalKind _proposalKind = SpecialistProposalKind.plan;
  String? _proposalRequestId;
  DateTime? _visibleUntil;
  Timer? _refreshTimer, _hideTimer;
  int _accessEpoch = 0;
  int _viewRequest = 0;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant SpecialistSharePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.gateway, oldWidget.gateway)) {
      unawaited(_ownerSubscription?.cancel());
      _dropSession();
      _subscribe();
    }
  }

  void _subscribe() {
    final gateway = widget.gateway;
    _ownerSubscription = gateway.ownerChanges.listen(
      (owner) {
        if (mounted &&
            identical(widget.gateway, gateway) &&
            owner != _sessionOwner) {
          _bindOwner(owner);
        }
      },
      onError: (Object _, StackTrace _) {
        if (mounted && identical(widget.gateway, gateway)) _bindOwner(null);
      },
    );
    _bindOwner(gateway.ownerId);
  }

  void _bindOwner(String? owner) {
    setState(() {
      _dropSession();
      _sessionOwner = owner;
      if (owner != null) {
        final epoch = _sessionEpoch;
        _repository = SpecialistShareRepository(
          widget.gateway,
          owner,
          () => mounted && _foreground && _sessionEpoch == epoch,
        );
      }
    });
    if (owner != null && _foreground) {
      unawaited(_refresh());
      unawaited(_loadSavedProposalDrafts());
    }
  }

  void _dropSession() {
    _sessionEpoch++;
    _planReviewSessionEnd?.add(null);
    _planReviewSessionEnd = null;
    _savedDraftRequest++;
    _savedProposalDrafts = const [];
    _repository = null;
    _sessionOwner = null;
    _grants = const [];
    _hasMore = false;
    _busy = false;
    _notice = null;
    _resetInvite();
    _hidePrivate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (!mounted || foreground == _foreground) return;
    setState(() {
      _foreground = foreground;
      _dropSession();
    });
    if (foreground) _bindOwner(widget.gateway.ownerId);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_ownerSubscription?.cancel());
    _dropSession();
    _code.dispose();
    _proposalTitle.dispose();
    _proposalItems.dispose();
    _proposalSteps.dispose();
    super.dispose();
  }

  void _resetInvite() {
    _inviting = false;
    _recipient = null;
    _code.clear();
    _period = null;
    _scopes.clear();
    _inviteExpiry = null;
    _accessExpiry = null;
    _draft = null;
  }

  void _hidePrivate() {
    _accessEpoch++;
    _refreshTimer?.cancel();
    _hideTimer?.cancel();
    _opened = null;
    _report = null;
    _proposals = null;
    _proposalCursors = const [0];
    _visibleUntil = null;
    _privatePrint.clear();
    _clearProposal();
  }

  void _clearProposal() {
    _proposalRequestId = null;
    _proposalTitle.clear();
    _proposalItems.clear();
    _proposalSteps.clear();
  }

  bool _current(SpecialistShareRepository repository) =>
      mounted && identical(repository, _repository) && repository.isCurrent;

  String _text(String en, String ar) => specialistText(context, en, ar);

  void _setFailure() => _notice = _text(
    'This action is unavailable. Check your account, access, and connection.',
    'هذا الإجراء غير متاح الآن. تحقّق من الحساب والصلاحية والاتصال.',
  );

  Future<void> _run(
    Future<void> Function(SpecialistShareRepository repository) action,
  ) async {
    final repository = _repository;
    if (repository == null || !_current(repository) || _busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await action(repository);
    } on Object {
      if (_current(repository)) setState(_setFailure);
    } finally {
      if (_current(repository)) setState(() => _busy = false);
    }
  }

  Future<void> _readGrants(
    SpecialistShareRepository repository, {
    bool append = false,
  }) async {
    final after = append && _grants.isNotEmpty ? _grants.last.id : null;
    final items = await repository.list(after: after);
    if (!_current(repository)) return;
    setState(() {
      _grants = append ? [..._grants, ...items] : items;
      _hasMore = items.length == 50;
    });
  }

  Future<void> _refresh({bool append = false}) =>
      _run((repository) => _readGrants(repository, append: append));

  Future<void> _findRecipient() => _run((repository) async {
    final searched = _code.text;
    final result = await repository.resolveRecipient(searched);
    if (!_current(repository) || searched != _code.text) return;
    setState(() {
      _recipient = result;
      _draft = null;
      if (result == null) {
        _notice = _text(
          'No available account for this code.',
          'لا يوجد حساب متاح بهذا الرمز.',
        );
      }
    });
  });

  Future<void> _choosePeriod() async {
    final repository = _repository;
    if (repository == null || !_current(repository)) return;
    final now = DateUtils.dateOnly(DateTime.now());
    final prior = _period;
    final result = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      initialDateRange: prior == null
          ? null
          : DateTimeRange(
              start: DateTime(
                prior.from.year,
                prior.from.month,
                prior.from.day,
              ),
              end: DateTime(
                prior.through.year,
                prior.through.month,
                prior.through.day,
              ),
            ),
    );
    if (result == null || !_current(repository)) return;
    setState(() {
      _period = SpecialistPeriod(result.start, result.end);
      _draft = null;
    });
  }

  Future<void> _chooseExpiry({required bool invite}) async {
    final repository = _repository;
    if (repository == null || !_current(repository)) return;
    final now = DateTime.now();
    final current = invite ? _inviteExpiry : _accessExpiry;
    final initial = current == null || current.isBefore(now)
        ? now.add(Duration(days: invite ? 2 : 7))
        : current;
    final day = await showDatePicker(
      context: context,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(now.year + 10, 12, 31),
      initialDate: initial,
    );
    if (day == null || !mounted || !_current(repository)) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !_current(repository)) return;
    final expiry = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (invite) {
        _inviteExpiry = expiry;
      } else {
        _accessExpiry = expiry;
      }
      _draft = null;
    });
  }

  Future<void> _preview() => _run((repository) async {
    final recipient = _recipient;
    final period = _period;
    final invite = _inviteExpiry;
    final access = _accessExpiry;
    if (recipient == null ||
        period == null ||
        invite == null ||
        access == null ||
        _scopes.isEmpty ||
        !invite.isAfter(DateTime.now()) ||
        access.isBefore(invite)) {
      setState(
        () => _notice = _text(
          'Select an account, data, and dates. The access deadline cannot be earlier than the invitation deadline.',
          'اختر الحساب والبيانات والتواريخ. يجب ألّا ينتهي الوصول قبل انتهاء الدعوة.',
        ),
      );
      return;
    }
    final scopes = Set<SpecialistScope>.unmodifiable(_scopes);
    final days = await widget.loadSnapshot(
      repository.ownerId,
      period,
      scopes,
      () => _current(repository),
    );
    if (!_current(repository)) return;
    if (days.isEmpty) {
      setState(
        () => _notice = _text(
          'There are no selected journal values in this period.',
          'لا توجد قيم من سجل BIL ضمن الفترة والبيانات المختارة.',
        ),
      );
      return;
    }
    setState(() {
      _draft = SpecialistInvitation(
        requestId: const Uuid().v4(),
        recipient: recipient,
        scopes: scopes,
        period: period,
        inviteExpiresAt: invite,
        accessExpiresAt: access,
        days: days,
      );
    });
  });

  Future<void> _sendInvite() => _run((repository) async {
    final draft = _draft;
    if (draft == null) return;
    await repository.invite(draft);
    if (!_current(repository)) return;
    setState(() {
      _resetInvite();
      _notice = _text('Invitation sent.', 'أُرسلت الدعوة.');
    });
    await _readGrants(repository);
  });

  Future<void> _accept(SpecialistGrant grant) => _run((repository) async {
    await repository.accept(grant);
    if (!_current(repository)) return;
    await _readGrants(repository);
  });

  Future<void> _revoke(SpecialistGrant grant) async {
    final repository = _repository;
    if (_busy || repository == null || !_current(repository)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => BilPearlMaterialAlertDialog(
        title: Text(
          _text('Revoke this sharing access?', 'إلغاء هذه المشاركة؟'),
        ),
        content: Text(
          _text(
            'The other account will lose access to the shared report in BIL.',
            'سيفقد الحساب الآخر الوصول إلى التقرير المشارك في BIL.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_text('Keep access', 'إبقاء الوصول')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(_text('Revoke', 'إلغاء المشاركة')),
          ),
        ],
      ),
    );
    if (confirmed != true || !_current(repository)) return;
    setState(_hidePrivate);
    await _run((repository) async {
      await repository.revoke(grant);
      if (_current(repository)) await _readGrants(repository);
    });
  }

  Future<void> _open(SpecialistGrant grant) => _run((repository) async {
    setState(() {
      _hidePrivate();
      _opened = grant;
      _resetInvite();
    });
    await _authorizeView(repository, grant, _accessEpoch);
  });

  bool _sameView(
    SpecialistShareRepository repository,
    SpecialistGrant grant,
    int epoch,
  ) => _current(repository) && _accessEpoch == epoch && _opened?.id == grant.id;

  Future<void> _authorizeView(
    SpecialistShareRepository repository,
    SpecialistGrant grant,
    int epoch, {
    List<int>? proposalCursors,
  }) async {
    if (!_sameView(repository, grant, epoch)) return;
    _refreshTimer?.cancel();
    final request = ++_viewRequest;
    final cursors = proposalCursors ?? _proposalCursors;
    bool current() =>
        _sameView(repository, grant, epoch) && request == _viewRequest;
    try {
      final isRecipient =
          grant.relationship == SpecialistRelationship.recipient;
      final report = isRecipient ? await repository.report(grant) : null;
      final proposals = isRecipient
          ? null
          : await repository.proposals(grant, after: cursors.last);
      if (!current()) return;
      final now = DateTime.now();
      final viewDeadline = now.add(_viewLifetime);
      final deadline = grant.accessExpiresAt.isBefore(viewDeadline)
          ? grant.accessExpiresAt
          : viewDeadline;
      if (!deadline.isAfter(now)) throw const SpecialistSessionChanged();
      _hideTimer?.cancel();
      setState(() {
        _report = report;
        _proposals = proposals;
        _proposalCursors = cursors;
        _visibleUntil = deadline;
      });
      _hideTimer = Timer(deadline.difference(now), () {
        // A newer request is not itself proof that the current view is valid.
        if (_sameView(repository, grant, epoch)) setState(_hidePrivate);
      });
      _refreshTimer = Timer(_refreshInterval, () {
        if (current()) unawaited(_authorizeView(repository, grant, epoch));
      });
    } on Object {
      if (current()) {
        setState(() {
          _hidePrivate();
          _setFailure();
        });
      }
    }
  }

  bool get _privateVisible =>
      _opened != null &&
      _repository?.isCurrent == true &&
      (_visibleUntil?.isAfter(DateTime.now()) ?? false);

  Future<void> _changeProposalPage({required bool previous}) => _run((
    repository,
  ) async {
    final grant = _opened;
    final items = _proposals;
    if (!_privateVisible || grant == null || items == null) return;
    final List<int> cursors;
    if (previous) {
      if (_proposalCursors.length == 1) return;
      cursors = _proposalCursors.sublist(0, _proposalCursors.length - 1);
    } else {
      if (items.length != SpecialistShareRepository.proposalPageSize) return;
      cursors = [..._proposalCursors, items.last.id];
    }
    await _authorizeView(
      repository,
      grant,
      _accessEpoch,
      proposalCursors: cursors,
    );
  });

  Future<void> _print() => _run((repository) async {
    final grant = _opened;
    if (grant == null || !_privateVisible || _report == null) return;
    final epoch = _accessEpoch;
    bool current() => _sameView(repository, grant, epoch) && _privateVisible;

    void notePrintUnavailable() {
      if (!current()) return;
      setState(() {
        _notice = _text(
          'Your browser could not open the report for printing.',
          'تعذّر على متصفحك فتح التقرير للطباعة.',
        );
      });
    }

    final surface = openPrivateWebPrintSurface();
    if (surface == null) {
      notePrintUnavailable();
      return;
    }
    try {
      final handedToBrowser = await _privatePrint.present(
        surface: surface,
        authorize: () => repository.report(grant),
        isCurrent: current,
        render: (report) => (
          title: _text('Shared BIL report', 'تقرير BIL المشارك'),
          lines: [
            _periodLabel(report.period),
            for (final row in report.days) _rowLabel(row),
          ],
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      );
      if (!handedToBrowser) notePrintUnavailable();
    } on Object {
      if (!_sameView(repository, grant, epoch)) return;
      setState(() {
        _hidePrivate();
        _notice = _text(
          'BIL could not verify access and closed the report.',
          'تعذّر على BIL التحقّق من الوصول، فأغلق التقرير.',
        );
      });
    }
  });

  Future<void> _sendProposal() => _run((repository) async {
    final grant = _opened;
    if (grant == null || !_privateVisible) return;
    final epoch = _accessEpoch;
    final content = SpecialistProposalContent(
      kind: _proposalKind,
      title: _proposalTitle.text,
      lines: _lines(_proposalItems.text),
      steps: _proposalKind == SpecialistProposalKind.recipe
          ? _lines(_proposalSteps.text)
          : const [],
    );
    final requestId = _proposalRequestId ??= const Uuid().v4();
    await repository.sendProposal(grant, content, requestId: requestId);
    if (!_current(repository) || epoch != _accessEpoch) return;
    setState(() {
      _clearProposal();
      _notice = _text('Proposal sent for review.', 'أُرسل المقترح للمراجعة.');
    });
  });

  static List<String> _lines(String text) => text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  void _update(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) => _buildPage();
}
