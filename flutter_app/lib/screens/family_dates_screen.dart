import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/family_extras.dart';
import '../services/notification_service.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/family_logic.dart';

/// Birthdays, anniversaries and other yearly dates to remember, soonest
/// first. Private: only you see yours, and only your phone reminds you (the
/// evening before and the morning of; Settings > Alerts).
class FamilyDatesScreen extends StatelessWidget {
  const FamilyDatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return Scaffold(
      appBar: AppBar(title: const Text('Important dates')),
      // Personal, so view-only members can keep their own too.
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'dateFab',
        onPressed: () => showFamilyDateEditor(context, m, null),
        icon: const Icon(Icons.add),
        label: const Text('Add date'),
      ),
      body: m.familyDates.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.cake_outlined, size: 48, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text('Never miss a birthday',
                      style: context.texts.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(
                      'Add birthdays and anniversaries you want to remember. '
                      'Only you see them, and your phone reminds you the '
                      'evening before and on the day, every year.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant)),
                ]),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Row(children: [
                    Icon(Icons.lock_outline,
                        size: 16, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Text('Only you see these',
                        style: TextStyle(color: scheme.onSurfaceVariant)),
                  ]),
                ),
                for (final f in m.familyDates)
                  Builder(builder: (context) {
                    final next = nextOccurrence(f, now);
                    final days = next.difference(today).inDays;
                    final years = f.year != null ? next.year - f.year! : null;
                    final when = days == 0
                        ? 'Today 🎉'
                        : days == 1
                            ? 'Tomorrow'
                            : 'In $days days';
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => showFamilyDateEditor(context, m, f),
                        leading: CircleAvatar(
                          backgroundColor: scheme.secondaryContainer,
                          child: Icon(
                              f.type == 'Birthday'
                                  ? Icons.cake_outlined
                                  : f.type == 'Anniversary'
                                      ? Icons.favorite_outline
                                      : Icons.event_outlined,
                              color: scheme.onSecondaryContainer),
                        ),
                        title: Text(f.name),
                        subtitle: Text([
                          DateFormat('d MMMM').format(next),
                          if (years != null && years > 0)
                            f.type == 'Birthday'
                                ? 'turns $years'
                                : '$years years',
                          AlertPrefs.dates
                              ? 'reminds you every year'
                              : 'reminders off in Settings',
                        ].join(' · ')),
                        trailing: Text(when,
                            style: context.texts.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: days <= 7
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant)),
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}

Future<void> showFamilyDateEditor(
    BuildContext context, AppModel m, FamilyDate? f) {
  final name = TextEditingController(text: f?.name ?? '');
  var type = f?.type ?? 'Birthday';
  var date = f != null
      ? DateTime(f.year ?? 2000, f.month, f.day)
      : DateTime(2000, DateTime.now().month, DateTime.now().day);
  var knowYear = f?.year != null;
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
                Text(f == null ? 'Add a date to remember' : 'Edit date',
                    style: ctx.texts.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 16),
                Wrap(spacing: 8, children: [
                  for (final t in kDateTypes)
                    ChoiceChip(
                      label: Text(t),
                      selected: type == t,
                      onSelected: (_) => setSt(() => type = t),
                    ),
                ]),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('dateName'),
                  controller: name,
                  autofocus: f == null,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                      labelText: type == 'Anniversary'
                          ? 'Whose anniversary?'
                          : type == 'Birthday'
                              ? 'Whose birthday?'
                              : 'What is it?',
                      hintText: type == 'Anniversary'
                          ? 'e.g. Amma & Appa'
                          : 'e.g. Amma',
                      errorText: error),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () async {
                    final d = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2100));
                    if (d != null) setSt(() => date = d);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                        labelText: 'Date', prefixIcon: Icon(Icons.event)),
                    child: Text(knowYear
                        ? DateFormat('d MMMM yyyy').format(date)
                        : DateFormat('d MMMM').format(date)),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: knowYear,
                  onChanged: (v) => setSt(() => knowYear = v ?? false),
                  title: Text(type == 'Birthday'
                      ? 'I know the year (shows their age)'
                      : 'I know the year (shows how many years)'),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  if (f != null)
                    TextButton(
                      onPressed: () async {
                        await m.deleteFamilyDate(f.id);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: Text('Delete',
                          style: TextStyle(color: ctx.semantic.negative)),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () async {
                      if (name.text.trim().isEmpty) {
                        setSt(() => error = 'Type a name');
                        return;
                      }
                      await m.saveFamilyDate(FamilyDate(
                        id: f?.id ?? '',
                        name: name.text.trim(),
                        type: type,
                        month: date.month,
                        day: date.day,
                        year: knowYear ? date.year : null,
                      ));
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(f == null ? 'Add' : 'Save'),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
