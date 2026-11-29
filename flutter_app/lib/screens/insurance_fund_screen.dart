import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/debt.dart';
import '../models/fund_use.dart';
import '../models/goal.dart';
import '../models/payout.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../utils/insurance_import.dart';
import '../utils/pdf_report.dart';
import '../widgets/common.dart';
import 'debts_screen.dart' show iconForDebt;

/// Insurance fund: track payouts (claims, arrears, settlements) as they
/// arrive, and pay down debts / fund goals from them.
class InsuranceFundScreen extends StatelessWidget {
  const InsuranceFundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Insurance fund'),
        actions: [
          if (m.payouts.isNotEmpty)
            IconButton(
              tooltip: 'Download PDF report',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => _downloadReport(context, m),
            ),
          // Import is rare, so it lives in the ⋮ menu instead of a second
          // download-looking icon next to the PDF button.
          PopupMenuButton<String>(
            tooltip: 'More options',
            onSelected: (v) {
              if (v == 'import') importInsuranceBackupFlow(context, m);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'import',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.settings_backup_restore),
                  title: Text('Import Insurance Fund backup'),
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: !context.watch<AppModel>().canEdit
          ? null
          : FloatingActionButton.extended(
              heroTag: 'payoutFab',
              onPressed: () => showPayoutEditor(context, m, null),
              icon: const Icon(Icons.add),
              label: const Text('Add payout'),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          _FundHero(m: m),
          if (m.fundAllocated > m.fundReceived && m.fundAllocated > 0) ...[
            const SizedBox(height: 12),
            _Banner(
              icon: Icons.warning_amber_rounded,
              text:
                  'You\'ve allocated ${inr(m.fundAllocated - m.fundReceived)} '
                  'more than you\'ve received so far.',
              fg: context.semantic.warning,
              bg: context.semantic.warningContainer,
            ),
          ],
          const SizedBox(height: 16),
          if (m.payouts.isEmpty)
            _EmptyFund(onImport: () => importInsuranceBackupFlow(context, m))
          else ...[
            _WhereMoneyGoes(m: m),
            const SizedBox(height: 12),
            _PayoutsCard(m: m),
            const SizedBox(height: 12),
            _AllocationsCard(m: m),
          ],
        ],
      ),
    );
  }
}

Future<void> _downloadReport(BuildContext context, AppModel m) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await shareInsuranceFundReport(
      payouts: m.payouts,
      debts: m.debts,
      goals: m.goals,
      uses: m.fundUses,
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't create the PDF: $e")),
    );
  }
}

// ---------------------------------------------------------------------------
// Header

class _FundHero extends StatelessWidget {
  final AppModel m;
  const _FundHero({required this.m});

  @override
  Widget build(BuildContext context) {
    final on = context.gloss.onHero;
    final soft = on.withValues(alpha: 0.9);
    final pct = m.fundTotal > 0 ? m.fundReceived / m.fundTotal : 0.0;

    Widget stat(String label, double v) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.texts.labelSmall?.copyWith(color: soft)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              inrShort(v),
              style: context.texts.titleMedium?.copyWith(
                color: on,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: context.gloss.heroShadow,
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
        gradient: LinearGradient(
          colors: context.gloss.heroColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AVAILABLE CASH',
            style: context.texts.labelSmall?.copyWith(
              color: soft,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              inr(m.fundAvailable),
              style: context.texts.headlineMedium?.copyWith(
                color: on,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Received ${inr(m.fundReceived)} − allocated ${inr(m.fundAllocated)}',
            style: context.texts.bodySmall?.copyWith(color: soft),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: pct.clamp(0, 1),
              minHeight: 8,
              backgroundColor: on.withValues(alpha: 0.25),
              color: on,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${(pct * 100).floor()}% of payouts received',
            style: context.texts.labelSmall?.copyWith(color: soft),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              stat('Total payouts', m.fundTotal),
              stat('Received', m.fundReceived),
              stat('To receive', m.fundToReceive),
            ],
          ),
        ],
      ),
    );
  }
}

/// ₹1.63 Cr / ₹28.88 L / ₹67,000 — compact Indian notation.
String inrShort(num v) {
  final a = v.abs();
  String trim(double x) =>
      x.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  final s = a >= 1e7
      ? '₹${trim(a / 1e7)} Cr'
      : a >= 1e5
      ? '₹${trim(a / 1e5)} L'
      : inr(a);
  return v < 0 ? '−$s' : s;
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color fg, bg;
  const _Banner({
    required this.icon,
    required this.text,
    required this.fg,
    required this.bg,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Icon(icon, color: fg, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: fg, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _EmptyFund extends StatelessWidget {
  final VoidCallback onImport;
  const _EmptyFund({required this.onImport});

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Icon(
            Icons.health_and_safety_outlined,
            size: 44,
            color: scheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            'No payouts yet',
            style: context.texts.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Add insurance claims, pension arrears and settlements as you '
            'expect them, then pay off loans or fund goals from the money.',
            textAlign: TextAlign.center,
            style: context.texts.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: onImport,
            icon: const Icon(Icons.settings_backup_restore),
            label: const Text('Import from Insurance Fund app'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Where the money goes

class _WhereMoneyGoes extends StatelessWidget {
  final AppModel m;
  const _WhereMoneyGoes({required this.m});

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final segs = <(String, double, Color)>[
      ('Debts paid', m.fundToDebts, scheme.primary),
      ('Goals funded', m.fundToGoals, context.semantic.positive),
      ('Spent', m.fundSpent, scheme.tertiary),
      ('Lent to people', m.fundLentOut, context.semantic.warning),
      ('Not yet allocated', m.fundUnallocated, scheme.outlineVariant),
    ];
    final positive = segs.where((s) => s.$2 > 0).toList();
    final total = positive.fold(0.0, (a, s) => a + s.$2);

    return SectionCard(
      title: 'Where the money goes',
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Out of ${inr(m.fundTotal)} in payouts',
              style: context.texts.bodySmall?.copyWith(
                color: context.scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 12,
              width: double.infinity,
              child: total <= 0
                  ? ColoredBox(color: scheme.surfaceContainerHighest)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < positive.length; i++) ...[
                          if (i > 0) const SizedBox(width: 3),
                          Expanded(
                            flex: math.max(
                              1,
                              (positive[i].$2 / total * 1000).round(),
                            ),
                            child: ColoredBox(color: positive[i].$3),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          for (final (label, v, c) in segs)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(label)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      inr(v),
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Payouts

({IconData icon, Color fg, Color bg}) _statusLook(
  BuildContext context,
  PayoutStatus s,
) {
  final sem = context.semantic;
  final scheme = context.scheme;
  return switch (s) {
    PayoutStatus.received => (
      icon: Icons.check_circle,
      fg: sem.positive,
      bg: sem.positiveContainer,
    ),
    PayoutStatus.progress => (
      icon: Icons.hourglass_top,
      fg: sem.warning,
      bg: sem.warningContainer,
    ),
    PayoutStatus.pending => (
      icon: Icons.schedule,
      fg: scheme.onSurfaceVariant,
      bg: scheme.surfaceContainerHighest,
    ),
  };
}

class _PayoutsCard extends StatelessWidget {
  final AppModel m;
  const _PayoutsCard({required this.m});

  @override
  Widget build(BuildContext context) => SectionCard(
    title: 'Payouts',
    subtitle: '${m.payouts.length} · ${inr(m.fundTotal)}',
    child: Column(
      children: [for (final p in m.payouts) _PayoutRow(m: m, p: p)],
    ),
  );
}

class _PayoutRow extends StatelessWidget {
  final AppModel m;
  final Payout p;
  const _PayoutRow({required this.m, required this.p});

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final look = _statusLook(context, p.status);
    final details = [
      p.status.label,
      if (p.date.isNotEmpty) fmtDay(p.date),
      if (p.note.isNotEmpty) p.note,
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showPayoutEditor(context, m, p),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: look.bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(look.icon, color: look.fg, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              p.amount > 0 ? inrShort(p.amount) : '—',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'edit') {
                  showPayoutEditor(context, m, p);
                } else if (v == 'delete') {
                  final ok = await _confirm(
                    context,
                    'Delete ${p.name}?',
                    'This removes the payout from the fund.',
                    'Delete',
                  );
                  if (ok) m.deletePayout(p.id);
                } else {
                  m.setPayoutStatus(p.id, PayoutStatus.parse(v));
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit')),
                for (final s in PayoutStatus.values)
                  if (s != p.status)
                    PopupMenuItem(
                      value: s.name,
                      child: Text('Mark ${s.label.toLowerCase()}'),
                    ),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String body,
  String action,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

Future<void> showPayoutEditor(BuildContext context, AppModel m, Payout? p) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: ChangeNotifierProvider.value(
        value: m,
        child: _PayoutEditorSheet(payout: p),
      ),
    ),
  );
}

class _PayoutEditorSheet extends StatefulWidget {
  final Payout? payout;
  const _PayoutEditorSheet({this.payout});
  @override
  State<_PayoutEditorSheet> createState() => _PayoutEditorSheetState();
}

class _PayoutEditorSheetState extends State<_PayoutEditorSheet> {
  late final _name = TextEditingController(text: widget.payout?.name ?? '');
  late final _amount = TextEditingController(
    text: (widget.payout?.amount ?? 0) > 0
        ? widget.payout!.amount.round().toString()
        : '',
  );
  late final _note = TextEditingController(text: widget.payout?.note ?? '');
  late PayoutStatus _status = widget.payout?.status ?? PayoutStatus.progress;
  late DateTime? _date = DateTime.tryParse(widget.payout?.date ?? '');

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount =
        double.tryParse(_amount.text.trim().replaceAll(',', '')) ?? 0;
    if (_name.text.trim().isEmpty || amount < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a name for the payout.')),
      );
      return;
    }
    await context.read<AppModel>().savePayout(
      Payout(
        id: widget.payout?.id ?? '',
        name: _name.text.trim(),
        amount: amount,
        status: _status,
        date: _date == null ? '' : ymd(_date!),
        note: _note.text.trim(),
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.payout != null;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isEdit ? 'Edit payout' : 'Add a payout',
              style: context.texts.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Source / claim',
                hintText: 'e.g. LIC claim, pension arrear',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
                hintText: '0',
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<PayoutStatus>(
              showSelectedIcon: false,
              segments: [
                for (final s in PayoutStatus.values)
                  ButtonSegment(value: s, label: Text(s.label)),
              ],
              selected: {_status},
              onSelectionChanged: (v) => setState(() => _status = v.first),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (d != null) setState(() => _date = d);
              },
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: _status == PayoutStatus.received
                      ? 'Received on'
                      : 'Expected on',
                  prefixIcon: const Icon(Icons.event),
                  suffixIcon: _date == null
                      ? null
                      : IconButton(
                          tooltip: 'Clear date',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _date = null),
                        ),
                ),
                child: Text(_date == null ? 'Not set' : fmtDay(ymd(_date!))),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note',
                hintText: 'optional',
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: Icon(isEdit ? Icons.check : Icons.add),
              label: Text(isEdit ? 'Save payout' : 'Add payout'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Allocations (debts paid / goals funded from the fund)

class _AllocationsCard extends StatelessWidget {
  final AppModel m;
  const _AllocationsCard({required this.m});

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final debts = m.debts.where((d) => d.paidFromFund > 0).toList()
      ..sort((a, b) => b.paidFromFund.compareTo(a.paidFromFund));
    final goals = m.goals.where((g) => g.fundSaved > 0).toList();
    final spends = m.fundUses.where((u) => !u.isLend).toList();
    final lends = m.fundUses.where((u) => u.isLend).toList();
    final rows =
        debts.isEmpty && goals.isEmpty && spends.isEmpty && lends.isEmpty
        ? <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Nothing used yet. Pay off a loan, fund a goal, or record '
                'something you bought or money you lent.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          ]
        : <Widget>[
            for (final d in debts) _DebtAllocRow(d: d),
            for (final g in goals) _GoalAllocRow(m: m, g: g),
            for (final u in spends) _FundUseRow(m: m, u: u),
            for (final u in lends) _FundUseRow(m: m, u: u),
          ];
    return SectionCard(
      title: 'Paid from the fund',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...rows,
          const SizedBox(height: 4),
          FilledButton.tonalIcon(
            onPressed: () => showAllocateSheet(context, m),
            icon: const Icon(Icons.call_split, size: 18),
            label: const Text('Use money from the fund'),
          ),
        ],
      ),
    );
  }
}

class _DebtAllocRow extends StatelessWidget {
  final Debt d;
  const _DebtAllocRow({required this.d});
  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        child: Icon(
          iconForDebt(d.type),
          color: scheme.onSecondaryContainer,
          size: 20,
        ),
      ),
      title: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        d.isFullyPaid
            ? 'Paid off 🎉'
            : 'Outstanding ${inr(d.outstanding)} of ${inr(d.principal)}',
        style: context.texts.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      trailing: Text(
        inr(d.paidFromFund),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _GoalAllocRow extends StatelessWidget {
  final AppModel m;
  final Goal g;
  const _GoalAllocRow({required this.m, required this.g});
  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: context.semantic.positiveContainer,
        child: Icon(
          Icons.savings_outlined,
          color: context.semantic.positive,
          size: 20,
        ),
      ),
      title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        'Saved ${inr(g.saved)} of ${inr(g.target)}',
        style: context.texts.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            inr(g.fundSaved),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          PopupMenuButton<String>(
            onSelected: (_) async {
              final ok = await _confirm(
                context,
                'Return ${inr(g.fundSaved)} to the fund?',
                'This takes the fund\'s share back out of "${g.name}".',
                'Return',
              );
              if (ok) m.unallocateFromGoal(g.id, g.fundSaved);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'undo', child: Text('Return to fund')),
            ],
          ),
        ],
      ),
    );
  }
}

class _FundUseRow extends StatelessWidget {
  final AppModel m;
  final FundUse u;
  const _FundUseRow({required this.m, required this.u});

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final sem = context.semantic;
    final fg = u.isLend ? sem.warning : scheme.onTertiaryContainer;
    final bg = u.isLend ? sem.warningContainer : scheme.tertiaryContainer;
    final when = u.date.isEmpty ? '' : _longDay(u.date);
    final subtitle = u.isLend
        ? (u.isFullyReturned
              ? 'Paid back in full ✓'
              : u.returned > 0
              ? 'Paid back ${inr(u.returned)} of ${inr(u.amount)}'
              : 'Lent $when · not paid back yet')
        : [
            when,
            if (u.note.isNotEmpty) u.note,
          ].where((x) => x.isNotEmpty).join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: () => showFundUseEditor(context, m, u),
      leading: CircleAvatar(
        backgroundColor: bg,
        child: Icon(
          u.isLend ? Icons.handshake_outlined : Icons.shopping_bag_outlined,
          color: fg,
          size: 20,
        ),
      ),
      title: Text(
        u.isLend ? 'Lent to ${u.title}' : u.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: context.texts.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            inr(u.isLend ? u.stillOut : u.amount),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              decoration: u.isFullyReturned ? TextDecoration.lineThrough : null,
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') {
                await showFundUseEditor(context, m, u);
              } else if (v == 'return') {
                await _recordReturn(context, m, u);
              } else if (v == 'delete') {
                final ok = await _confirm(
                  context,
                  'Delete this entry?',
                  '${inr(u.amount)} will go back into available cash.',
                  'Delete',
                );
                if (ok) m.deleteFundUse(u.id);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              if (u.isLend && !u.isFullyReturned)
                const PopupMenuItem(
                  value: 'return',
                  child: Text('Record money paid back'),
                ),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Edit a purchase or money lent from the fund.
Future<void> showFundUseEditor(BuildContext context, AppModel m, FundUse u) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: _FundUseEditor(m: m, u: u),
    ),
  );
}

class _FundUseEditor extends StatefulWidget {
  final AppModel m;
  final FundUse u;
  const _FundUseEditor({required this.m, required this.u});
  @override
  State<_FundUseEditor> createState() => _FundUseEditorState();
}

class _FundUseEditorState extends State<_FundUseEditor> {
  late final _title = TextEditingController(text: widget.u.title);
  late final _amount = TextEditingController(
    text: widget.u.amount.round().toString(),
  );
  late final _returned = TextEditingController(
    text: widget.u.returned.round().toString(),
  );
  late final _note = TextEditingController(text: widget.u.note);
  late DateTime _date = DateTime.tryParse(widget.u.date) ?? DateTime.now();
  late FundUseKind _kind = widget.u.kind;
  String? _titleError, _amountError, _returnedError;

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _returned.dispose();
    _note.dispose();
    super.dispose();
  }

  double _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '')) ?? 0;

  Future<void> _save() async {
    final title = _title.text.trim();
    final amount = _num(_amount);
    final lend = _kind == FundUseKind.lend;
    final returned = lend ? _num(_returned) : 0.0;
    setState(() {
      _titleError = title.isEmpty
          ? (lend ? 'Type who you gave it to' : 'Type what you bought')
          : RegExp(r'^[\d,.\s₹]+$').hasMatch(title)
          ? 'Type a name here. Put the money in the amount box below'
          : null;
      _amountError = amount <= 0 ? 'Enter the amount' : null;
      _returnedError = returned < 0
          ? 'Can\'t be negative'
          : returned > amount
          ? 'Can\'t be more than the amount given'
          : null;
    });
    if (_titleError != null || _amountError != null || _returnedError != null) {
      return;
    }
    await widget.m.saveFundUse(
      FundUse(
        id: widget.u.id,
        kind: _kind,
        title: title,
        amount: amount,
        date: ymd(_date),
        note: _note.text.trim(),
        returned: returned,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final lend = _kind == FundUseKind.lend;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              lend ? 'Edit money lent' : 'Edit purchase',
              style: context.texts.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            SegmentedButton<FundUseKind>(
              segments: const [
                ButtonSegment(
                  value: FundUseKind.spend,
                  label: Text('Spent'),
                  icon: Icon(Icons.shopping_bag_outlined),
                ),
                ButtonSegment(
                  value: FundUseKind.lend,
                  label: Text('Lent'),
                  icon: Icon(Icons.handshake_outlined),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (v) => setState(() => _kind = v.first),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('editTitle'),
              controller: _title,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) {
                if (_titleError != null) setState(() => _titleError = null);
              },
              decoration: InputDecoration(
                errorText: _titleError,
                errorMaxLines: 2,
                labelText: lend
                    ? 'Who did you give it to?'
                    : 'What did you buy or pay for?',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                prefixIcon: Icon(
                  lend ? Icons.person_outline : Icons.shopping_bag_outlined,
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('editAmount'),
              controller: _amount,
              keyboardType: TextInputType.number,
              onChanged: (_) {
                if (_amountError != null) setState(() => _amountError = null);
              },
              decoration: InputDecoration(
                errorText: _amountError,
                labelText: lend ? 'Amount given' : 'Amount spent',
                prefixText: '₹ ',
                floatingLabelBehavior: FloatingLabelBehavior.always,
              ),
            ),
            if (lend) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('editReturned'),
                controller: _returned,
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  if (_returnedError != null) {
                    setState(() => _returnedError = null);
                  }
                },
                decoration: InputDecoration(
                  errorText: _returnedError,
                  labelText: 'Paid back so far',
                  prefixText: '₹ ',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
            ],
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (d != null) setState(() => _date = d);
              },
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: lend ? 'Given on' : 'Bought on',
                  prefixIcon: const Icon(Icons.event),
                ),
                child: Text(_longDay(ymd(_date))),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note'),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check),
              label: const Text('Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}

String _longDay(String iso) {
  try {
    final d = DateTime.parse(iso);
    const mo = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${mo[d.month - 1]} ${d.year}';
  } catch (_) {
    return iso;
  }
}

Future<void> _recordReturn(BuildContext context, AppModel m, FundUse u) async {
  final ctrl = TextEditingController(text: u.stillOut.round().toString());
  final amount = await showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Money paid back by ${u.title}'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Amount paid back',
          prefixText: '₹ ',
          helperText: 'Still owed: ${inr(u.stillOut)}',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            c,
            double.tryParse(ctrl.text.trim().replaceAll(',', '')),
          ),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  // ctrl is left to GC: disposing it here would break the dialog's exit
  // animation, which still renders the field.
  if (amount != null && amount > 0) await m.recordFundReturn(u.id, amount);
}

Future<void> showAllocateSheet(BuildContext context, AppModel m) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: ChangeNotifierProvider.value(
        value: m,
        child: const _AllocateSheet(),
      ),
    ),
  );
}

/// What the money is being used for in the allocate sheet.
enum _Use {
  loan('Pay a loan', Icons.account_balance_outlined),
  goal('Fund a goal', Icons.savings_outlined),
  spend('Spent on something', Icons.shopping_bag_outlined),
  lend('Lent to someone', Icons.handshake_outlined);

  const _Use(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _AllocateSheet extends StatefulWidget {
  const _AllocateSheet();
  @override
  State<_AllocateSheet> createState() => _AllocateSheetState();
}

class _AllocateSheetState extends State<_AllocateSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _goalName = TextEditingController();
  final _goalTarget = TextEditingController();
  final _title = TextEditingController();
  static const _newGoal = '__new_goal__';
  String? _nameError;
  String? _amountError;
  String? _targetError;
  String? _titleError;
  _Use _use = _Use.loan;
  String? _targetId;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _goalName.dispose();
    _goalTarget.dispose();
    _title.dispose();
    super.dispose();
  }

  static final _onlyNumber = RegExp(r'^[\d,.\s₹]+$');

  Future<void> _save(AppModel m) async {
    final a = double.tryParse(_amount.text.trim().replaceAll(',', '')) ?? 0;
    final name = _goalName.text.trim();
    final title = _title.text.trim();
    final creating = _use == _Use.goal && _targetId == _newGoal;
    final picks = _use == _Use.loan || _use == _Use.goal;
    final free = _use == _Use.spend || _use == _Use.lend;
    setState(() {
      _targetError = picks && _targetId == null
          ? (_use == _Use.loan ? 'Pick a loan' : 'Pick a goal')
          : null;
      _nameError = !creating
          ? null
          : name.isEmpty
          ? 'Type a name, like Home or Education'
          : _onlyNumber.hasMatch(name)
          ? 'This is the name. Put the money in the amount box below'
          : null;
      _titleError = !free
          ? null
          : title.isEmpty
          ? (_use == _Use.spend
                ? 'Type what you bought, like Bike'
                : 'Type who you gave it to')
          : _onlyNumber.hasMatch(title)
          ? 'Type a name here. Put the money in the amount box below'
          : null;
      _amountError = a <= 0 ? 'Enter the amount' : null;
    });
    if (_targetError != null ||
        _nameError != null ||
        _titleError != null ||
        _amountError != null) {
      return;
    }
    switch (_use) {
      case _Use.loan:
        await m.allocateToDebt(
          _targetId!,
          a,
          ymd(_date),
          note: _note.text.trim(),
        );
      case _Use.goal:
        if (creating) {
          final target =
              double.tryParse(_goalTarget.text.trim().replaceAll(',', '')) ?? 0;
          await m.createGoalFromFund(name, target > 0 ? target : a, a);
        } else {
          await m.allocateToGoal(_targetId!, a);
        }
      case _Use.spend:
      case _Use.lend:
        await m.saveFundUse(
          FundUse(
            id: '',
            kind: _use == _Use.lend ? FundUseKind.lend : FundUseKind.spend,
            title: title,
            amount: a,
            date: ymd(_date),
            note: _note.text.trim(),
          ),
        );
    }
    if (mounted) Navigator.pop(context);
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(
      text,
      style: context.texts.labelSmall?.copyWith(
        color: context.scheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final openDebts = m.debts.where((d) => !d.isFullyPaid).toList();
    final options = <(String, String, double)>[
      if (_use == _Use.loan)
        for (final d in openDebts) (d.id, d.name, d.outstanding),
      if (_use == _Use.goal)
        for (final g in m.goals) (g.id, g.name, g.remaining),
    ];
    final creatingGoal = _use == _Use.goal && _targetId == _newGoal;
    if (_targetId != null &&
        !creatingGoal &&
        !options.any((o) => o.$1 == _targetId)) {
      _targetId = null;
    }
    final noLoans = _use == _Use.loan && options.isEmpty;
    final hasDate = _use != _Use.goal;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Use money from the fund',
              style: context.texts.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Available cash: ${inr(m.fundAvailable)}',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            _heading(context, 'WHAT IS IT FOR?'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final u in _Use.values)
                  ChoiceChip(
                    avatar: Icon(u.icon, size: 18),
                    label: Text(u.label),
                    showCheckmark: false,
                    selected: _use == u,
                    onSelected: (_) => setState(() {
                      _use = u;
                      _targetId = null;
                      _targetError = _nameError = _titleError = _amountError =
                          null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (noLoans)
              Text(
                'No open loans. Add one in Debt tracker first.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              )
            else if (_use == _Use.loan || _use == _Use.goal)
              DropdownButtonFormField<String>(
                key: ValueKey(_use),
                initialValue: _targetId,
                isExpanded: true,
                decoration: InputDecoration(
                  errorText: _targetError,
                  labelText: _use == _Use.loan ? 'Loan' : 'Goal',
                  prefixIcon: Icon(_use.icon),
                ),
                items: [
                  for (final (id, name, left) in options)
                    DropdownMenuItem(
                      value: id,
                      child: Text(
                        '$name · ${inr(left)} left',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (_use == _Use.goal)
                    const DropdownMenuItem(
                      value: _newGoal,
                      child: Row(
                        children: [
                          Icon(Icons.add, size: 18),
                          SizedBox(width: 8),
                          Text('New goal…'),
                        ],
                      ),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _targetId = v;
                  _targetError = null;
                  if (v == _newGoal) return;
                  final left = options.firstWhere((o) => o.$1 == v).$3;
                  final avail = math.max(0.0, m.fundAvailable);
                  final suggest = avail > 0 ? math.min(left, avail) : left;
                  if (suggest > 0) _amount.text = suggest.round().toString();
                }),
              )
            else
              TextField(
                key: ValueKey('title-${_use.name}'),
                controller: _title,
                keyboardType: TextInputType.text,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  if (_titleError != null) setState(() => _titleError = null);
                },
                decoration: InputDecoration(
                  errorText: _titleError,
                  errorMaxLines: 2,
                  labelText: _use == _Use.spend
                      ? 'What did you buy or pay for?'
                      : 'Who did you give it to?',
                  hintText: _use == _Use.spend
                      ? 'e.g. Bike, Phone, House repair'
                      : 'e.g. Ravi (cousin)',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixIcon: Icon(
                    _use == _Use.spend
                        ? Icons.shopping_bag_outlined
                        : Icons.person_outline,
                  ),
                ),
              ),
            if (creatingGoal) ...[
              _heading(context, 'NEW GOAL'),
              TextField(
                key: const Key('newGoalName'),
                controller: _goalName,
                autofocus: true,
                keyboardType: TextInputType.text,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
                decoration: InputDecoration(
                  errorText: _nameError,
                  errorMaxLines: 2,
                  labelText: 'What is this goal for?',
                  hintText: 'e.g. Home, Education, Travel',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixIcon: const Icon(Icons.flag_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('newGoalTarget'),
                controller: _goalTarget,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Goal target (total you want to save)',
                  prefixText: '₹ ',
                  hintText: 'Optional',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixIcon: Icon(Icons.track_changes_outlined),
                ),
              ),
              _heading(context, 'FROM THE FUND'),
            ] else
              const SizedBox(height: 12),
            if (!noLoans)
              TextField(
                key: const Key('allocAmount'),
                controller: _amount,
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  if (_amountError != null) {
                    setState(() => _amountError = null);
                  }
                },
                decoration: InputDecoration(
                  errorText: _amountError,
                  labelText: switch (_use) {
                    _Use.goal when creatingGoal => 'Amount to put in now',
                    _Use.spend => 'Amount spent',
                    _Use.lend => 'Amount given',
                    _ => 'Amount',
                  },
                  prefixText: '₹ ',
                  hintText: '0',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
            if (hasDate && !noLoans) ...[
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setState(() => _date = d);
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: switch (_use) {
                      _Use.spend => 'Bought on',
                      _Use.lend => 'Given on',
                      _ => 'Paid on',
                    },
                    prefixIcon: const Icon(Icons.event),
                  ),
                  child: Text(fmtDay(ymd(_date))),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                decoration: InputDecoration(
                  labelText: 'Note',
                  hintText: switch (_use) {
                    _Use.spend => 'Optional, e.g. Honda Shine, paid cash',
                    _Use.lend => 'Optional, e.g. to return by March',
                    _ => 'From insurance fund',
                  },
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: noLoans ? null : () => _save(m),
              icon: const Icon(Icons.check),
              label: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Import

/// Pick an Insurance Fund backup (.json), show what it contains, and merge it.
Future<void> importInsuranceBackupFlow(BuildContext context, AppModel m) async {
  final messenger = ScaffoldMessenger.of(context);
  PlatformFile? file;
  try {
    file = await FilePicker.pickFile(type: FileType.any);
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not open the file picker.')),
    );
    return;
  }
  if (file == null) return;

  InsuranceImport data;
  try {
    final size = file.lengthSync() ?? await file.length();
    if (size != null && size > 5 * 1024 * 1024) {
      throw const FormatException('Too large');
    }
    data = parseInsuranceBackup(
      jsonDecode(utf8.decode(await file.readAsBytes())),
    );
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text("That file isn't an Insurance Fund backup."),
      ),
    );
    return;
  }
  if (!context.mounted) return;

  final payments = data.debts.fold(0, (s, d) => s + d.payments.length);
  final ok = await _confirm(
    context,
    'Import Insurance Fund data?',
    '${data.payouts.length} payouts, ${data.debts.length} loans'
        '${payments > 0 ? ' with $payments repayments (${inr(data.fundPaidToDebts)}) from the fund' : ''}'
        '${data.goals.isNotEmpty ? ' and ${data.goals.length} goals' : ''}.\n\n'
        'Items are matched by name: existing payouts are updated, loans you '
        'already track get the fund repayments added, and nothing is '
        'duplicated if you import again.',
    'Import',
  );
  if (!ok) return;
  try {
    final summary = await m.importInsuranceFund(data);
    messenger.showSnackBar(SnackBar(content: Text('Imported · $summary')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Import failed. $e')));
  }
}
