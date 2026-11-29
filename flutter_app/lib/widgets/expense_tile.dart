import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/constants.dart';
import '../models/expense.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';

/// Icon shown for a category (small visual cue in lists).
IconData iconForCategory(String cat) {
  switch (cat) {
    case 'Housing / Rent':
      return Icons.home_outlined;
    case 'Utilities':
      return Icons.bolt_outlined;
    case 'Groceries':
      return Icons.local_grocery_store_outlined;
    case 'Dining Out':
      return Icons.restaurant_outlined;
    case 'Transport / Fuel':
      return Icons.local_gas_station_outlined;
    case 'Healthcare':
      return Icons.medical_services_outlined;
    case 'Education':
      return Icons.school_outlined;
    case 'Childcare':
      return Icons.child_care_outlined;
    case 'Insurance':
      return Icons.verified_user_outlined;
    case 'Entertainment':
      return Icons.movie_outlined;
    case 'Shopping':
      return Icons.shopping_bag_outlined;
    case 'Personal Care':
      return Icons.spa_outlined;
    case 'Loan / EMI':
      return Icons.account_balance_outlined;
    case 'Savings / Investment':
      return Icons.savings_outlined;
    default:
      return Icons.receipt_long_outlined;
  }
}

/// A single expense row: leading category icon, description + meta, amount.
/// Swipe left to delete; tap to edit.
class ExpenseListItem extends StatelessWidget {
  final Expense e;
  final bool dense;

  /// Show the day in the row (off when the list already has day headings).
  final bool showDate;

  /// Activity-feed style: "Amma added · 2h ago" instead of date/member/pay.
  final bool activity;
  const ExpenseListItem({
    super.key,
    required this.e,
    this.dense = false,
    this.showDate = true,
    this.activity = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final m = context.read<AppModel>();
    final adder = m.nameOfUid(e.by);
    final details = activity
        ? [
            '${adder.isNotEmpty ? adder : e.mem} added',
            if (e.at != null) timeAgo(e.at!) else fmtDay(e.date),
          ].join(' · ')
        : [
            if (showDate) fmtDay(e.date),
            e.mem,
            e.pay,
          ].where((x) => x.isNotEmpty).join(' · ');
    return Dismissible(
      key: ValueKey(e.id),
      // View-only members can't delete or edit.
      direction: m.canEdit
          ? DismissDirection.endToStart
          : DismissDirection.none,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: context.semantic.negativeContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(Icons.delete_outline, color: context.semantic.negative),
      ),
      // Delete straight away; the snackbar's Undo brings it back.
      onDismissed: (_) => deleteExpenseWithUndoSnack(context, m, e),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: m.canEdit ? () => showEditExpense(context, m, e) : null,
        onLongPress: m.canEdit ? () => showExpenseActions(context, m, e) : null,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: dense ? 8 : 10),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  iconForCategory(e.cat),
                  size: 20,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.desc,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$details'
                      '${e.tags.isNotEmpty ? '  ${e.tags.map((t) => '#$t').join(' ')}' : ''}',
                      maxLines: 1,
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
                inr(e.amt),
                style: context.texts.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Delete [e] now and offer Undo for a few seconds.
Future<void> deleteExpenseWithUndoSnack(
  BuildContext context,
  AppModel m,
  Expense e,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final undo = await m.deleteExpenseWithUndo(e.id);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('Deleted "${e.desc}" · ${inr(e.amt)}'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ),
    );
}

/// Open the editor prefilled from [e] as a NEW expense dated today, for
/// repeat purchases (milk, petrol…).
Future<void> duplicateExpense(BuildContext context, AppModel m, Expense e) =>
    showEditExpense(
      context,
      m,
      Expense(
        id: '',
        date: ymd(DateTime.now()),
        desc: e.desc,
        cat: e.cat,
        mem: e.mem,
        amt: e.amt,
        pay: e.pay,
        tags: e.tags,
        note: e.note,
        event: e.event,
        split: e.split,
      ),
    );

/// Long-press menu for an expense.
Future<void> showExpenseActions(BuildContext context, AppModel m, Expense e) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      // Scrolls if very large system text makes it taller than the screen.
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                e.desc,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  fmtDay(e.date),
                  inr(e.amt),
                  if (m.nameOfUid(e.by).isNotEmpty)
                    'added by ${m.nameOfUid(e.by)}',
                ].join(' · '),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit'),
              onTap: () {
                Navigator.pop(sheet);
                showEditExpense(context, m, e);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('Duplicate'),
              subtitle: const Text('Add the same expense again, dated today'),
              onTap: () {
                Navigator.pop(sheet);
                duplicateExpense(context, m, e);
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: context.semantic.negative,
              ),
              title: Text(
                'Delete',
                style: TextStyle(color: context.semantic.negative),
              ),
              onTap: () {
                Navigator.pop(sheet);
                deleteExpenseWithUndoSnack(context, m, e);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showEditExpense(BuildContext context, AppModel m, Expense? e) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: ChangeNotifierProvider.value(
        value: m,
        child: ExpenseEditorSheet(expense: e),
      ),
    ),
  );
}

/// Bottom-sheet form for adding a new expense or editing an existing one.
class ExpenseEditorSheet extends StatefulWidget {
  final Expense? expense; // null = add new
  const ExpenseEditorSheet({super.key, this.expense});
  @override
  State<ExpenseEditorSheet> createState() => _ExpenseEditorSheetState();
}

class _ExpenseEditorSheetState extends State<ExpenseEditorSheet> {
  late final _desc = TextEditingController(text: widget.expense?.desc ?? '');
  late final _amt = TextEditingController(
    // A prefilled expense with no amount (e.g. from the shopping list) starts
    // with an empty field rather than "0".
    text: (widget.expense?.amt ?? 0) > 0
        ? widget.expense!.amt.round().toString()
        : '',
  );
  late DateTime _date =
      DateTime.tryParse(widget.expense?.date ?? '') ?? DateTime.now();
  late String _cat = widget.expense?.cat ?? kCategories.first;
  late String _mem = widget.expense?.mem ?? '';
  late String _pay = widget.expense?.pay ?? kPayments.first;
  late final _tags = TextEditingController(
    text: (widget.expense?.tags ?? const []).join(', '),
  );
  late final _note = TextEditingController(text: widget.expense?.note ?? '');
  late String _event = widget.expense?.event ?? '';
  late bool _splitOn = (widget.expense?.split.length ?? 0) > 1;
  late final Set<String> _split = {...?widget.expense?.split};

  /// Editing an existing expense (has an id). A prefilled expense with no id
  /// is a "Duplicate": it opens as a new expense.
  bool get _isEdit => (widget.expense?.id ?? '').isNotEmpty;

  @override
  void initState() {
    super.initState();
    final members = context.read<AppModel>().members;
    if (_mem.isEmpty) _mem = members.isNotEmpty ? members.first : '';
  }

  @override
  void dispose() {
    _desc.dispose();
    _amt.dispose();
    _tags.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amt = double.tryParse(_amt.text.trim()) ?? 0;
    if (amt <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter an amount greater than 0.')),
      );
      return;
    }
    final m = context.read<AppModel>();
    final mem = m.members.contains(_mem)
        ? _mem
        : (m.members.isNotEmpty ? m.members.first : '');
    final tags = _tags.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final exp = Expense(
      id: widget.expense?.id ?? '',
      date: ymd(_date),
      desc: _desc.text.trim().isEmpty ? '(no description)' : _desc.text.trim(),
      cat: _cat,
      mem: mem,
      amt: amt,
      pay: _pay,
      tags: tags,
      note: _note.text.trim(),
      event: _event,
      // The payer always shares the cost; fewer than two people = not split.
      split: _splitOn && {mem, ..._split}.length > 1
          ? {mem, ..._split}.toList()
          : const [],
    );
    // Warn about a likely duplicate before adding a brand-new expense.
    if (!_isEdit) {
      final dup = m.findPossibleDuplicate(exp);
      if (dup != null) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Possible duplicate'),
            content: Text(
              'You already have "${dup.desc}" (${inr(dup.amt)}) in ${dup.cat} '
              'on ${fmtDay(dup.date)}. Add this one anyway?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Add anyway'),
              ),
            ],
          ),
        );
        if (proceed != true) return;
      }
      await m.addExpense(exp);
    } else {
      await m.updateExpense(widget.expense!.id, exp);
    }
    if (mounted) Navigator.pop(context);
  }

  /// Optional event (wedding, trip) and "split with family" for Settle up.
  List<Widget> _eventAndSplit(BuildContext context, AppModel model) {
    final open = model.events.where((e) => !e.closed || e.id == _event).toList();
    final people = {...model.members, _mem}.where((s) => s.isNotEmpty).toList();
    return [
      if (open.isNotEmpty) ...[
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: open.any((e) => e.id == _event) ? _event : '',
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Event (optional)',
            prefixIcon: Icon(Icons.celebration_outlined),
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('None')),
            for (final e in open)
              DropdownMenuItem(
                value: e.id,
                child: Text(e.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => _event = v ?? ''),
        ),
      ],
      if (people.length > 1) ...[
        const SizedBox(height: 4),
        SwitchListTile(
          key: const Key('splitSwitch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Split with family'),
          subtitle: Text(_splitOn
              ? '$_mem paid · shared equally, see Settle up'
              : 'Share this cost between members'),
          value: _splitOn,
          onChanged: (v) => setState(() {
            _splitOn = v;
            if (v && _split.isEmpty) _split.addAll(people);
          }),
        ),
        if (_splitOn)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in people)
                FilterChip(
                  label: Text(p),
                  // The payer always shares the cost.
                  selected: p == _mem || _split.contains(p),
                  onSelected: p == _mem
                      ? null
                      : (on) => setState(() => on ? _split.add(p) : _split.remove(p)),
                ),
            ],
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final members = {
      ...model.members,
      _mem,
    }.where((s) => s.isNotEmpty).toList();
    final cats = {...model.categories, _cat}.toList();
    final isEdit = _isEdit;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isEdit ? 'Edit expense' : 'Add expense',
              style: context.texts.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (d != null) setState(() => _date = d);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Date',
                        prefixIcon: Icon(Icons.event),
                      ),
                      child: Text(fmtDay(ymd(_date))),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _amt,
                    keyboardType: TextInputType.number,
                    autofocus: !isEdit,
                    decoration: const InputDecoration(
                      labelText: 'Amount',
                      prefixText: '₹ ',
                      hintText: '0',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _desc,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'e.g. Groceries',
              ),
            ),
            const SizedBox(height: 12),
            _dropdown(
              'Category',
              cats,
              _cat,
              Icons.category_outlined,
              (v) => setState(() => _cat = v!),
            ),
            const SizedBox(height: 12),
            _dropdown(
              'Member',
              members,
              _mem,
              Icons.person_outline,
              (v) => setState(() => _mem = v!),
            ),
            const SizedBox(height: 12),
            _dropdown(
              'Payment',
              kPayments,
              _pay,
              Icons.credit_card,
              (v) => setState(() => _pay = v!),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _tags,
              decoration: const InputDecoration(
                labelText: 'Tags (comma separated)',
                hintText: 'e.g. trip, reimbursable',
                prefixIcon: Icon(Icons.label_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                prefixIcon: Icon(Icons.sticky_note_2_outlined),
              ),
            ),
            ..._eventAndSplit(context, model),
            if (isEdit && model.nameOfUid(widget.expense!.by).isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Added by ${model.nameOfUid(widget.expense!.by)}'
                '${widget.expense!.at != null ? ' · ${timeAgo(widget.expense!.at!)}' : ''}',
                style: context.texts.bodySmall?.copyWith(
                  color: context.scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: Icon(isEdit ? Icons.check : Icons.add),
              label: Text(isEdit ? 'Save changes' : 'Add expense'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dropdown(
    String label,
    List<String> items,
    String value,
    IconData icon,
    ValueChanged<String?> onChanged,
  ) {
    final safe = items.contains(value)
        ? value
        : (items.isNotEmpty ? items.first : null);
    return DropdownButtonFormField<String>(
      initialValue: safe,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      items: items
          .map(
            (e) => DropdownMenuItem(
              value: e,
              child: Text(e, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }
}
