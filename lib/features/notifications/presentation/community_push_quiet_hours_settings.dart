import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/localization/community_push_quiet_hours_copy.dart';
import '../../../app/localization/runtime_copy.dart';
import '../services/community_push_quiet_hours_service.dart';

class CommunityPushQuietHoursSettings extends StatefulWidget {
  const CommunityPushQuietHoursSettings({required this.service, super.key});

  final CommunityPushQuietHoursService service;

  @override
  State<CommunityPushQuietHoursSettings> createState() =>
      _CommunityPushQuietHoursSettingsState();
}

enum _Issue { unsupported, load, save, sameTime }

class _CommunityPushQuietHoursSettingsState
    extends State<CommunityPushQuietHoursSettings>
    with AutomaticKeepAliveClientMixin<CommunityPushQuietHoursSettings> {
  late final StreamSubscription<String?> _owners;
  String? _owner;
  int _visit = 0;
  CommunityPushQuietHours? _value;
  _Issue? _issue;
  bool _busy = false;
  ModalRoute<dynamic>? _picker;

  @override
  void initState() {
    super.initState();
    _owners = widget.service.ownerChanges.listen(
      _selectOwner,
      onError: (Object _) => _selectOwner(null),
    );
    _selectOwner(widget.service.currentOwner);
  }

  void _selectOwner(String? owner) {
    if (!mounted || _owner == owner) return;
    _dismissPicker();
    setState(() {
      _owner = owner;
      _visit++;
      _value = null;
      _issue = null;
      _busy = owner != null;
    });
    if (owner != null && _current(_visit)) unawaited(_load(_visit));
  }

  bool _current(int visit) =>
      mounted &&
      visit == _visit &&
      _owner != null &&
      widget.service.currentOwner == _owner;

  void _dismissPicker() {
    final route = _picker;
    _picker = null;
    if (route != null) {
      scheduleMicrotask(() {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
  }

  @override
  void dispose() {
    unawaited(_owners.cancel());
    _dismissPicker();
    super.dispose();
  }

  void _settle(int visit, CommunityPushQuietHours? value, _Issue? issue) {
    if (!_current(visit)) return;
    setState(() {
      _value = value;
      _issue = issue;
      _busy = false;
    });
  }

  Future<void> _load(int visit, {_Issue? afterSave}) async {
    try {
      _settle(visit, await widget.service.load(), afterSave);
    } on CommunityPushQuietHoursUnsupported {
      _settle(visit, null, _Issue.unsupported);
    } on Object {
      _settle(visit, null, _Issue.load);
    }
  }

  Future<void> _save({bool? enabled, int? startMinute, int? endMinute}) async {
    final visit = _visit;
    final previous = _value;
    if (_busy || previous == null || !_current(visit)) return;
    final nextEnabled = enabled ?? previous.enabled;
    final start = startMinute ?? previous.startMinute;
    final end = endMinute ?? previous.endMinute;
    if (!CommunityPushQuietHours.valid(nextEnabled, start, end)) {
      setState(() => _issue = _Issue.sameTime);
      return;
    }
    if (nextEnabled == previous.enabled &&
        start == previous.startMinute &&
        end == previous.endMinute) {
      return;
    }
    setState(() {
      _busy = true;
      _issue = null;
    });
    try {
      final receipt = await widget.service.save(
        previous: previous,
        enabled: nextEnabled,
        startMinute: start,
        endMinute: end,
      );
      _settle(visit, receipt, null);
    } on CommunityPushQuietHoursUnsupported {
      _settle(visit, null, _Issue.unsupported);
    } on Object {
      // A conflicting revision or lost reply must be reconciled from the owner.
      if (_current(visit)) await _load(visit, afterSave: _Issue.save);
    }
  }

  static TimeOfDay _time(int minute) =>
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

  Future<void> _chooseTime({required bool start}) async {
    final previous = _value;
    final visit = _visit;
    if (_busy || previous == null || !_current(visit)) return;
    final selected = await showTimePicker(
      context: context,
      initialTime: _time(start ? previous.startMinute : previous.endMinute),
      builder: (context, child) {
        _picker = ModalRoute.of(context);
        if (_current(visit)) return child!;
        _dismissPicker();
        return const SizedBox.shrink();
      },
    );
    if (!_current(visit)) return;
    _picker = null;
    if (selected == null || !identical(_value, previous)) return;
    final minute = selected.hour * 60 + selected.minute;
    await _save(
      startMinute: start ? minute : null,
      endMinute: start ? null : minute,
    );
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_current(_visit)) return const SizedBox.shrink();
    final locale = Localizations.localeOf(context).toLanguageTag();
    final value = _value;
    final issue = switch (_issue) {
      _Issue.unsupported => CommunityPushQuietHoursCopy.unsupported.resolve(
        locale,
      ),
      _Issue.load =>
        RuntimeCopy.resolve('Saved preference unavailable', locale) ??
            CommunityPushQuietHoursCopy.baseLoadFailure(locale),
      _Issue.save => RuntimeCopy.resolve('Could not save changes.', locale),
      _Issue.sameTime => CommunityPushQuietHoursCopy.sameTime.resolve(locale),
      null => null,
    };
    final title = CommunityPushQuietHoursCopy.title.resolve(locale);
    return Column(
      key: const Key('community-push-quiet-hours'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (value == null)
          ListTile(
            title: Text(title),
            subtitle: issue == null ? null : Text(issue),
            trailing: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _issue == _Issue.load
                ? IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).refreshIndicatorSemanticLabel,
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () {
                      setState(() {
                        _busy = true;
                        _issue = null;
                      });
                      unawaited(_load(_visit));
                    },
                  )
                : null,
          )
        else ...[
          SwitchListTile(
            key: const Key('community-push-quiet-hours-switch'),
            value: value.enabled,
            onChanged: _busy ? null : (enabled) => _save(enabled: enabled),
            title: Text(title),
            subtitle: Text(
              CommunityPushQuietHoursCopy.explanation.resolve(locale),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  key: const Key('community-push-quiet-hours-start'),
                  onPressed: _busy ? null : () => _chooseTime(start: true),
                  child: Text(
                    '${CommunityPushQuietHoursCopy.starts.resolve(locale)} ${_time(value.startMinute).format(context)}',
                  ),
                ),
              ),
              Expanded(
                child: TextButton(
                  key: const Key('community-push-quiet-hours-end'),
                  onPressed: _busy ? null : () => _chooseTime(start: false),
                  child: Text(
                    '${CommunityPushQuietHoursCopy.ends.resolve(locale)} ${_time(value.endMinute).format(context)}',
                  ),
                ),
              ),
            ],
          ),
          if (issue != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Semantics(liveRegion: true, child: Text(issue)),
            ),
        ],
      ],
    );
  }
}
