import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/family_extras.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// Insurance policies: premium schedule, cover, insured person and nominee.
/// Reminds a week and a day before each premium (Settings > Alerts).
class PoliciesScreen extends StatelessWidget {
  const PoliciesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final yearly = m.policies.fold(
        0.0,
        (s, p) =>
            s + p.premium * (12 / (kPremiumFrequencies[p.frequency] ?? 12)));
    final cover = m.policies.fold(0.0, (s, p) => s + p.sumAssured);
    return Scaffold(
      appBar: AppBar(title: const Text('Insurance policies')),
      floatingActionButton: m.canEdit
          ? FloatingActionButton.extended(
              heroTag: 'policyFab',
              onPressed: () => showPolicyEditor(context, m, null),
              icon: const Icon(Icons.add),
              label: const Text('Add policy'),
            )
          : null,
      body: m.policies.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.shield_outlined, size: 48, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text('Keep every policy in one place',
                      style: context.texts.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(
                      'Add LIC, health, vehicle and other policies with their '
                      'premium dates and nominee. SpendWise reminds you before '
                      'each premium is due.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant)),
                ]),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                SectionCard(
                  title: '${m.policies.length} '
                      '${m.policies.length == 1 ? 'policy' : 'policies'}',
                  child: Row(children: [
                    Expanded(child: _stat(context, 'Premiums a year', inr(yearly))),
                    Expanded(child: _stat(context, 'Total cover', inr(cover))),
                  ]),
                ),
                const SizedBox(height: 12),
                for (final p in m.policies) _PolicyCard(p: p),
              ],
            ),
    );
  }

  Widget _stat(BuildContext context, String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: context.texts.labelSmall
                  ?.copyWith(color: context.scheme.onSurfaceVariant)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value,
                style: context.texts.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ],
      );
}

class _PolicyCard extends StatelessWidget {
  final Policy p;
  const _PolicyCard({required this.p});

  @override
  Widget build(BuildContext context) {
    final m = context.read<AppModel>();
    final scheme = context.scheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime.tryParse(p.nextDue);
    final days = due?.difference(today).inDays;
    final dueText = due == null
        ? 'No due date'
        : days! < 0
            ? 'Overdue since ${DateFormat('d MMM').format(due)}'
            : days == 0
                ? 'Due today'
                : days <= 30
                    ? 'Due in $days ${days == 1 ? 'day' : 'days'} · ${DateFormat('d MMM').format(due)}'
                    : 'Next due ${DateFormat('d MMM yyyy').format(due)}';
    final urgent = days != null && days <= 7;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: m.canEdit ? () => showPolicyEditor(context, m, p) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name,
                          style: context.texts.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                          [p.type, if (p.insurer.isNotEmpty) p.insurer]
                              .join(' · '),
                          style: TextStyle(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (m.canEdit)
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    onSelected: (v) async {
                      if (v == 'edit') showPolicyEditor(context, m, p);
                      if (v == 'delete') m.deletePolicy(p.id);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
              ]),
              const SizedBox(height: 8),
              Text(
                  [
                    if (p.premium > 0) '${inr(p.premium)} ${p.frequency.toLowerCase()}',
                    if (p.sumAssured > 0) 'cover ${inr(p.sumAssured)}',
                  ].join(' · '),
                  style: context.texts.bodyMedium),
              if (p.insured.isNotEmpty || p.nominee.isNotEmpty)
                Text(
                    [
                      if (p.insured.isNotEmpty) 'Insured: ${p.insured}',
                      if (p.nominee.isNotEmpty) 'Nominee: ${p.nominee}',
                    ].join(' · '),
                    style: context.texts.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              Row(children: [
                Icon(Icons.event,
                    size: 16,
                    color: urgent
                        ? context.semantic.negative
                        : scheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(dueText,
                      style: TextStyle(
                          fontWeight: urgent ? FontWeight.w700 : null,
                          color: urgent
                              ? context.semantic.negative
                              : scheme.onSurfaceVariant)),
                ),
                if (m.canEdit && days != null && days <= 30)
                  TextButton(
                    onPressed: () => _markPaid(context, m),
                    child: const Text('Mark paid'),
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _markPaid(BuildContext context, AppModel m) async {
    final add = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Premium paid for ${p.name}?'),
        content: Text(
            'The next due date moves on by ${p.frequency.toLowerCase()}.'
            '${p.premium > 0 ? '\n\nAlso add ${inr(p.premium)} as an Insurance expense today?' : ''}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          if (p.premium > 0)
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Just mark paid')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(p.premium > 0 ? 'Mark paid & add' : 'Mark paid')),
        ],
      ),
    );
    if (add == null) return;
    await m.markPremiumPaid(p, addAsExpense: add);
  }
}

Future<void> showPolicyEditor(BuildContext context, AppModel m, Policy? p) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: ChangeNotifierProvider.value(
          value: m, child: _PolicyEditor(policy: p)),
    ),
  );
}

class _PolicyEditor extends StatefulWidget {
  final Policy? policy;
  const _PolicyEditor({this.policy});
  @override
  State<_PolicyEditor> createState() => _PolicyEditorState();
}

class _PolicyEditorState extends State<_PolicyEditor> {
  late final _p = widget.policy;
  late final _name = TextEditingController(text: _p?.name ?? '');
  late final _insurer = TextEditingController(text: _p?.insurer ?? '');
  late final _no = TextEditingController(text: _p?.policyNo ?? '');
  late final _premium = TextEditingController(
      text: (_p?.premium ?? 0) > 0 ? _p!.premium.round().toString() : '');
  late final _cover = TextEditingController(
      text: (_p?.sumAssured ?? 0) > 0 ? _p!.sumAssured.round().toString() : '');
  late final _nominee = TextEditingController(text: _p?.nominee ?? '');
  late final _note = TextEditingController(text: _p?.note ?? '');
  late String _type = _p?.type ?? kPolicyTypes.first;
  late String _freq = _p?.frequency ?? 'Yearly';
  late String _insured = _p?.insured ?? '';
  late DateTime _due = DateTime.tryParse(_p?.nextDue ?? '') ??
      DateTime.now().add(const Duration(days: 30));
  String? _nameError;

  @override
  void dispose() {
    for (final c in [_name, _insurer, _no, _premium, _cover, _nominee, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '')) ?? 0;

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = 'Give the policy a name');
      return;
    }
    await context.read<AppModel>().savePolicy(Policy(
          id: _p?.id ?? '',
          name: _name.text.trim(),
          type: _type,
          insurer: _insurer.text.trim(),
          policyNo: _no.text.trim(),
          premium: _num(_premium),
          frequency: _freq,
          nextDue: ymd(_due),
          insured: _insured,
          nominee: _nominee.text.trim(),
          sumAssured: _num(_cover),
          note: _note.text.trim(),
        ));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final m = context.read<AppModel>();
    final people = {'', ...m.members, _insured}.toList();
    Widget gap() => const SizedBox(height: 12);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_p == null ? 'Add policy' : 'Edit policy',
                style: context.texts.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              key: const Key('policyName'),
              controller: _name,
              autofocus: _p == null,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                  labelText: 'Policy name',
                  hintText: 'e.g. LIC Jeevan Anand',
                  errorText: _nameError,
                  prefixIcon: const Icon(Icons.shield_outlined)),
            ),
            gap(),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: [
                    for (final t in {...kPolicyTypes, _type})
                      DropdownMenuItem(value: t, child: Text(t)),
                  ],
                  onChanged: (v) => setState(() => _type = v ?? _type),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _insurer,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                      labelText: 'Insurer', hintText: 'e.g. LIC'),
                ),
              ),
            ]),
            gap(),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('policyPremium'),
                  controller: _premium,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Premium', prefixText: '₹ '),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _freq,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Paid'),
                  items: [
                    for (final f in kPremiumFrequencies.keys)
                      DropdownMenuItem(value: f, child: Text(f)),
                  ],
                  onChanged: (v) => setState(() => _freq = v ?? _freq),
                ),
              ),
            ]),
            gap(),
            InkWell(
              onTap: () async {
                final d = await showDatePicker(
                    context: context,
                    initialDate: _due,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100));
                if (d != null) setState(() => _due = d);
              },
              child: InputDecorator(
                decoration: const InputDecoration(
                    labelText: 'Next premium due', prefixIcon: Icon(Icons.event)),
                child: Text(DateFormat('d MMM yyyy').format(_due)),
              ),
            ),
            gap(),
            TextField(
              controller: _cover,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Sum assured / cover',
                  prefixText: '₹ ',
                  hintText: 'Optional'),
            ),
            gap(),
            DropdownButtonFormField<String>(
              initialValue: _insured,
              isExpanded: true,
              decoration: const InputDecoration(
                  labelText: 'Who is insured',
                  prefixIcon: Icon(Icons.person_outline)),
              items: [
                for (final p in people)
                  DropdownMenuItem(
                      value: p, child: Text(p.isEmpty ? 'Not set' : p)),
              ],
              onChanged: (v) => setState(() => _insured = v ?? ''),
            ),
            gap(),
            TextField(
              controller: _nominee,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Nominee',
                  hintText: 'Optional',
                  prefixIcon: Icon(Icons.volunteer_activism_outlined)),
            ),
            gap(),
            TextField(
              controller: _no,
              decoration: const InputDecoration(
                  labelText: 'Policy number', hintText: 'Optional'),
            ),
            gap(),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                  labelText: 'Note', hintText: 'Optional'),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _save,
              child: Text(_p == null ? 'Add policy' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}
