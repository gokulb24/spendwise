import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/family_extras.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/expense_tile.dart';

/// Events with their own budget (wedding, trip, festival). Expenses are
/// linked to an event from the expense form, and can span months.
class EventsScreen extends StatelessWidget {
  const EventsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Events')),
      floatingActionButton: m.canEdit
          ? FloatingActionButton.extended(
              heroTag: 'eventFab',
              onPressed: () => showEventEditor(context, m, null),
              icon: const Icon(Icons.add),
              label: const Text('New event'),
            )
          : null,
      body: m.events.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.celebration_outlined,
                      size: 48, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text('Budget a big occasion',
                      style: context.texts.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(
                      'Create an event like a wedding, a trip or Diwali, then '
                      'pick it when adding expenses. You see its total, even '
                      'across months.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant)),
                ]),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                for (final e in m.events) _EventCard(e: e),
              ],
            ),
    );
  }
}

class _EventCard extends StatelessWidget {
  final FamilyEvent e;
  const _EventCard({required this.e});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final spent = m.spentOnEvent(e.id);
    final pct = e.budget > 0 ? spent / e.budget : 0.0;
    final color = pct >= 1
        ? context.semantic.negative
        : pct >= 0.8
            ? context.semantic.warning
            : context.semantic.positive;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ChangeNotifierProvider.value(
                value: m, child: EventDetailScreen(eventId: e.id)))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(e.name,
                      style: context.texts.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
                if (e.closed)
                  Text('Finished',
                      style: context.texts.labelMedium
                          ?.copyWith(color: scheme.onSurfaceVariant)),
              ]),
              const SizedBox(height: 4),
              Text(
                  e.budget > 0
                      ? '${inr(spent)} of ${inr(e.budget)} · from ${_date(e.start)}'
                      : '${inr(spent)} spent · from ${_date(e.start)}',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              if (e.budget > 0) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: pct.clamp(0, 1).toDouble(),
                    minHeight: 6,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: color,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _date(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : DateFormat('d MMM yyyy').format(d);
}

/// One event: its total against budget and every expense linked to it.
class EventDetailScreen extends StatelessWidget {
  final String eventId;
  const EventDetailScreen({super.key, required this.eventId});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final e = m.events.where((x) => x.id == eventId).firstOrNull;
    if (e == null) {
      return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('This event was deleted.')));
    }
    final items = m.expensesForEvent(e.id);
    final spent = items.fold(0.0, (s, x) => s + x.amt);
    return Scaffold(
      appBar: AppBar(
        title: Text(e.name),
        actions: [
          if (m.canEdit)
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) async {
                if (v == 'edit') showEventEditor(context, m, e);
                if (v == 'close') {
                  m.saveEvent(FamilyEvent(
                      id: e.id,
                      name: e.name,
                      budget: e.budget,
                      start: e.start,
                      closed: !e.closed));
                }
                if (v == 'delete') {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text('Delete "${e.name}"?'),
                      content: const Text(
                          'Its expenses stay; they just won\'t be linked to '
                          'an event any more.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Cancel')),
                        FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Delete')),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await m.deleteEvent(e.id);
                    if (context.mounted) Navigator.pop(context);
                  }
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(
                    value: 'close',
                    child: Text(e.closed ? 'Reopen' : 'Mark as finished')),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(inr(spent),
              style: context.texts.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w800)),
          Text(
              e.budget > 0
                  ? (spent <= e.budget
                      ? '${inr(e.budget - spent)} left of ${inr(e.budget)}'
                      : '${inr(spent - e.budget)} over the ${inr(e.budget)} budget')
                  : '${items.length} expenses',
              style: TextStyle(
                  color: e.budget > 0 && spent > e.budget
                      ? context.semantic.negative
                      : scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          if (items.isEmpty)
            Text(
                'No expenses yet. When adding an expense, choose '
                '"${e.name}" under Event.',
                style: TextStyle(color: scheme.onSurfaceVariant))
          else
            for (final x in items) ExpenseListItem(e: x),
        ],
      ),
    );
  }
}

Future<void> showEventEditor(BuildContext context, AppModel m, FamilyEvent? e) {
  final name = TextEditingController(text: e?.name ?? '');
  final budget = TextEditingController(
      text: (e?.budget ?? 0) > 0 ? e!.budget.round().toString() : '');
  var start = DateTime.tryParse(e?.start ?? '') ?? DateTime.now();
  String? error;
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: StatefulBuilder(
        builder: (ctx, setSt) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(e == null ? 'New event' : 'Edit event',
                    style: ctx.texts.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('eventName'),
                  controller: name,
                  autofocus: e == null,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                      labelText: 'Event name',
                      hintText: 'e.g. Priya\'s wedding, Goa trip, Diwali',
                      errorText: error,
                      prefixIcon: const Icon(Icons.celebration_outlined)),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('eventBudget'),
                  controller: budget,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Budget',
                      prefixText: '₹ ',
                      hintText: 'Optional'),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () async {
                    final d = await showDatePicker(
                        context: ctx,
                        initialDate: start,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100));
                    if (d != null) setSt(() => start = d);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                        labelText: 'Starts', prefixIcon: Icon(Icons.event)),
                    child: Text(DateFormat('d MMM yyyy').format(start)),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () async {
                    if (name.text.trim().isEmpty) {
                      setSt(() => error = 'Give the event a name');
                      return;
                    }
                    await m.saveEvent(FamilyEvent(
                      id: e?.id ?? '',
                      name: name.text.trim(),
                      budget: double.tryParse(
                              budget.text.trim().replaceAll(',', '')) ??
                          0,
                      start: ymd(start),
                      closed: e?.closed ?? false,
                    ));
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: Text(e == null ? 'Create event' : 'Save changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
