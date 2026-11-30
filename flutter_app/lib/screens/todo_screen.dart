import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/todo.dart';
import '../services/notification_service.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';

/// To-do: plan your day. Each to-do has a date and time and notifies you at
/// that time until you tick it off. Private to you.
class TodoScreen extends StatefulWidget {
  const TodoScreen({super.key});
  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen> with WidgetsBindingObserver {
  bool _notifOn = true;
  bool _showDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await NotificationService.requestPermission();
      _refreshNotif();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Re-check after coming back from the phone's notification settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshNotif();
  }

  Future<void> _refreshNotif() async {
    final on = await NotificationService.areEnabled();
    if (mounted && on != _notifOn) setState(() => _notifOn = on);
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final today = todayIso();
    final tomorrow = ymd(DateTime.now().add(const Duration(days: 1)));
    final overdue = m.todos.where((t) => t.isOverdue).toList();
    final open = m.todos.where((t) => !t.done && !t.isOverdue).toList();
    final done = m.todos.where((t) => t.done).toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));

    // Group open to-dos by day: Today, Tomorrow, then each later date.
    final byDay = <String, List<Todo>>{};
    for (final t in open) {
      byDay.putIfAbsent(t.date, () => []).add(t);
    }
    final days = byDay.keys.toList()..sort();
    String dayLabel(String d) => d == today
        ? 'Today'
        : d == tomorrow
            ? 'Tomorrow'
            : _longDate(d);

    return Scaffold(
      appBar: AppBar(title: const Text('To-do')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'todoFab',
        onPressed: () => showTodoEditor(context, m, null),
        icon: const Icon(Icons.add),
        label: const Text('New to-do'),
      ),
      body: Column(
        children: [
          // In a browser, reminders still ring on your phone.
          if (!_notifOn && !kIsWeb) _notifBanner(context),
          Expanded(
            child: m.todos.isEmpty
                ? _empty(context, m)
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                    children: [
                      if (overdue.isNotEmpty) ...[
                        _label(context, 'Overdue',
                            color: context.semantic.negative),
                        for (final t in overdue) TodoTile(t: t),
                      ],
                      if (!byDay.containsKey(today) && overdue.isEmpty) ...[
                        _label(context, 'Today'),
                        _nothingToday(context),
                      ],
                      for (final d in days) ...[
                        _label(context, dayLabel(d)),
                        for (final t in byDay[d]!) TodoTile(t: t),
                      ],
                      if (done.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft),
                          onPressed: () =>
                              setState(() => _showDone = !_showDone),
                          icon: Icon(_showDone
                              ? Icons.expand_less
                              : Icons.expand_more),
                          label: Text('Done (${done.length})'),
                        ),
                        if (_showDone)
                          for (final t in done) TodoTile(t: t),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _label(BuildContext context, String t, {Color? color}) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6, left: 4),
        child: Text(t,
            style: context.texts.titleSmall?.copyWith(
                color: color ?? context.scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700)),
      );

  Widget _nothingToday(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 4),
        child: Text('Nothing planned for today.',
            style: TextStyle(color: context.scheme.onSurfaceVariant)),
      );

  Widget _notifBanner(BuildContext context) {
    final scheme = context.scheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.semantic.warningContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.notifications_off_outlined,
              color: context.semantic.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Notifications are off',
                    style: context.texts.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                Text('Your to-dos can\'t alert you until you allow them.',
                    style: context.texts.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: NotificationService.openNotificationSettings,
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context, AppModel m) {
    final scheme = context.scheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.checklist_rounded, size: 48, color: scheme.primary),
            const SizedBox(height: 12),
            Text('Plan your day',
                style: context.texts.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
                'Add what you need to do, with a date and time. SpendWise '
                'notifies you at that time until you tick it off. Only you '
                'can see your to-dos.',
                textAlign: TextAlign.center,
                style: context.texts.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

String _longDate(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : DateFormat('EEE, d MMM').format(d);
}

String _time(BuildContext context, Todo t) =>
    TimeOfDay(hour: t.hour, minute: t.minute).format(context);

/// One to-do row: tick box, title, time (+ day when not today), note.
class TodoTile extends StatelessWidget {
  final Todo t;

  /// Hide the day when the list already groups by day.
  final bool showDay;
  const TodoTile({super.key, required this.t, this.showDay = false});

  @override
  Widget build(BuildContext context) {
    final m = context.read<AppModel>();
    final scheme = context.scheme;
    final isLate = t.isOverdue;
    final when = [
      if (showDay || isLate)
        t.date == todayIso() ? 'Today' : _longDate(t.date),
      _time(context, t),
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 4, right: 0),
        onTap: () => showTodoEditor(context, m, t),
        leading: Checkbox(
          value: t.done,
          onChanged: (v) => m.setTodoDone(t.id, v ?? false),
        ),
        title: Text(t.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                decoration: t.done ? TextDecoration.lineThrough : null,
                color: t.done ? scheme.onSurfaceVariant : null)),
        subtitle: Text(
            [when, if (t.note.isNotEmpty) t.note].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: isLate
                    ? context.semantic.negative
                    : scheme.onSurfaceVariant)),
        trailing: PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) {
            if (v == 'edit') showTodoEditor(context, m, t);
            if (v == 'delete') m.deleteTodo(t.id);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('Edit')),
            PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
    );
  }
}

/// Add or edit a to-do.
Future<void> showTodoEditor(BuildContext context, AppModel m, Todo? t) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: ChangeNotifierProvider.value(
          value: m, child: _TodoEditorSheet(todo: t)),
    ),
  );
}

class _TodoEditorSheet extends StatefulWidget {
  final Todo? todo;
  const _TodoEditorSheet({this.todo});
  @override
  State<_TodoEditorSheet> createState() => _TodoEditorSheetState();
}

class _TodoEditorSheetState extends State<_TodoEditorSheet> {
  late final _title = TextEditingController(text: widget.todo?.title ?? '');
  late final _note = TextEditingController(text: widget.todo?.note ?? '');
  // New to-dos default to the next half hour (tomorrow if that's past
  // midnight), so the default is never a time that has already gone.
  late final DateTime _defaultWhen = _nextHalfHour();
  late DateTime _date = widget.todo != null
      ? (DateTime.tryParse(widget.todo!.date) ?? DateTime.now())
      : _defaultWhen;
  late TimeOfDay _time = widget.todo != null
      ? TimeOfDay(hour: widget.todo!.hour, minute: widget.todo!.minute)
      : TimeOfDay.fromDateTime(_defaultWhen);
  String? _titleError;
  String? _timeError;

  static DateTime _nextHalfHour() {
    final n = DateTime.now().add(const Duration(minutes: 30));
    final base = DateTime(n.year, n.month, n.day, n.hour);
    return n.minute < 30
        ? base.add(const Duration(minutes: 30))
        : base.add(const Duration(hours: 1));
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime get _when =>
      DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _save() async {
    final title = _title.text.trim();
    final isNew = widget.todo == null;
    setState(() {
      _titleError = title.isEmpty ? 'Type what you need to do' : null;
      // A new to-do in the past would never notify; catch that typo.
      _timeError = isNew && _when.isBefore(DateTime.now())
          ? 'This time has already passed. Pick a later time.'
          : null;
    });
    if (_titleError != null || _timeError != null) return;

    final model = context.read<AppModel>();
    await NotificationService.requestPermission();
    if (await NotificationService.shouldOfferExactAlarms() && mounted) {
      final open = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.alarm_on_outlined),
          title: const Text('Get alerts on time?'),
          content: const Text(
              'To alert you at the exact minute, SpendWise needs the '
              '"Alarms & reminders" permission. The next screen lets you turn '
              'it on.\n\nWithout it, alerts still come, but may be a few '
              'minutes late.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Not now')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Allow')),
          ],
        ),
      );
      await NotificationService.answerExactAlarmOffer(open: open ?? false);
    }
    await model.saveTodo(Todo(
      id: widget.todo?.id ?? '',
      owner: widget.todo?.owner ?? '',
      title: title,
      note: _note.text.trim(),
      date: ymd(_date),
      hour: _time.hour,
      minute: _time.minute,
      // Moving a done to-do to a future time re-opens it.
      done: (widget.todo?.done ?? false) && !_when.isAfter(DateTime.now()),
    ));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.todo != null;
    final now = DateTime.now();
    final tomorrow = now.add(const Duration(days: 1));
    final isToday = _sameDay(_date, now);
    final isTomorrow = _sameDay(_date, tomorrow);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(isEdit ? 'Edit to-do' : 'New to-do',
                style: context.texts.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              key: const Key('todoTitle'),
              controller: _title,
              autofocus: !isEdit,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) {
                if (_titleError != null) setState(() => _titleError = null);
              },
              decoration: InputDecoration(
                  errorText: _titleError,
                  labelText: 'What do you need to do?',
                  hintText: 'e.g. Pay electricity bill',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixIcon: const Icon(Icons.check_circle_outline)),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Today'),
                  selected: isToday,
                  onSelected: (_) => setState(() {
                    _date = now;
                    _timeError = null;
                  }),
                ),
                ChoiceChip(
                  label: const Text('Tomorrow'),
                  selected: isTomorrow,
                  onSelected: (_) => setState(() {
                    _date = tomorrow;
                    _timeError = null;
                  }),
                ),
                ActionChip(
                  avatar: const Icon(Icons.event, size: 18),
                  label: Text(isToday || isTomorrow
                      ? 'Pick a date'
                      : DateFormat('EEE, d MMM').format(_date)),
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(now.year - 1),
                        lastDate: DateTime(now.year + 5));
                    if (d != null) {
                      setState(() {
                        _date = d;
                        _timeError = null;
                      });
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            InkWell(
              key: const Key('todoTime'),
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final t =
                    await showTimePicker(context: context, initialTime: _time);
                if (t != null) {
                  setState(() {
                    _time = t;
                    _timeError = null;
                  });
                }
              },
              child: InputDecorator(
                decoration: InputDecoration(
                    labelText: 'Remind me at',
                    errorText: _timeError,
                    errorMaxLines: 2,
                    prefixIcon: const Icon(Icons.alarm)),
                child: Text(_time.format(context)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'Optional',
                  prefixIcon: Icon(Icons.notes)),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check),
              label: Text(isEdit ? 'Save changes' : 'Add to-do'),
            ),
          ],
        ),
      ),
    );
  }
}
