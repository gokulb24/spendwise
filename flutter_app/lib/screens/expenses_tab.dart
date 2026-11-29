import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/expense.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/expense_tile.dart';
import '../widgets/month_picker.dart';

enum ExpenseSort {
  newest('Newest first'),
  highest('Highest amount'),
  lowest('Lowest amount');

  const ExpenseSort(this.label);
  final String label;
}

/// Everything the Filter sheet controls. Search text lives separately.
@immutable
class ExpenseFilters {
  final String member; // 'All' or a member name
  final String category; // 'All' or a category
  final ExpenseSort sort;
  final bool allMonths; // search/filter every month, not just the picked one

  const ExpenseFilters({
    this.member = 'All',
    this.category = 'All',
    this.sort = ExpenseSort.newest,
    this.allMonths = false,
  });

  /// How many filters differ from the defaults (shown on the Filter button).
  int get activeCount =>
      (member != 'All' ? 1 : 0) +
      (category != 'All' ? 1 : 0) +
      (sort != ExpenseSort.newest ? 1 : 0) +
      (allMonths ? 1 : 0);

  ExpenseFilters copyWith(
          {String? member,
          String? category,
          ExpenseSort? sort,
          bool? allMonths}) =>
      ExpenseFilters(
        member: member ?? this.member,
        category: category ?? this.category,
        sort: sort ?? this.sort,
        allMonths: allMonths ?? this.allMonths,
      );
}

class ExpensesTab extends StatefulWidget {
  const ExpensesTab({super.key});
  @override
  State<ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends State<ExpensesTab> {
  final _search = TextEditingController();
  String _query = '';
  ExpenseFilters _f = const ExpenseFilters();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Expense> _filtered(AppModel m) {
    final source = _f.allMonths ? m.expenses : m.monthExpenses;
    final q = _query.toLowerCase();
    final items = source.where((e) {
      if (_f.member != 'All' && e.mem != _f.member) return false;
      if (_f.category != 'All' && e.cat != _f.category) return false;
      if (q.isNotEmpty) {
        final hay =
            [e.desc, e.cat, e.mem, e.note, ...e.tags].join(' ').toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
    int newest(Expense a, Expense b) {
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : b.id.compareTo(a.id);
    }

    items.sort(switch (_f.sort) {
      ExpenseSort.newest => newest,
      ExpenseSort.highest => (a, b) {
          final d = b.amt.compareTo(a.amt);
          return d != 0 ? d : newest(a, b);
        },
      ExpenseSort.lowest => (a, b) {
          final d = a.amt.compareTo(b.amt);
          return d != 0 ? d : newest(a, b);
        },
    });
    return items;
  }

  void _clearAll() => setState(() {
        _f = const ExpenseFilters();
        _search.clear();
        _query = '';
      });

  Future<void> _openFilters(AppModel m) async {
    final picked = await showModalBottomSheet<ExpenseFilters>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FilterSheet(
        initial: _f,
        members: m.members,
        categories: m.categories,
        monthLabel: monthLabel(m.currentMonth),
      ),
    );
    if (picked != null) setState(() => _f = picked);
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final items = _filtered(m);
    final total = items.fold<double>(0, (s, e) => s + e.amt);
    final filtering = _query.isNotEmpty || _f.activeCount > 0;
    final count = _f.activeCount;

    return Column(
      children: [
        // Title + month.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          // Wrap: with very large system text the month chip drops below
          // the title instead of overflowing.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text('Expenses',
                  style: context.texts.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              if (_f.allMonths)
                ActionChip(
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: const Text('All months'),
                  onPressed: () =>
                      setState(() => _f = _f.copyWith(allMonths: false)),
                )
              else
                _MonthChip(m: m),
            ],
          ),
        ),
        // Search + Filter on one row.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('expenseSearch'),
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search expenses',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Badge(
                isLabelVisible: count > 0,
                label: Text('$count'),
                child: IconButton.filledTonal(
                  tooltip: 'Filter and sort',
                  onPressed: () => _openFilters(m),
                  icon: const Icon(Icons.tune),
                ),
              ),
            ],
          ),
        ),
        // Active filters as removable chips.
        if (count > 0)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              children: [
                if (_f.member != 'All')
                  _ActiveChip(
                      label: _f.member,
                      icon: Icons.person_outline,
                      onRemove: () => setState(
                          () => _f = _f.copyWith(member: 'All'))),
                if (_f.category != 'All')
                  _ActiveChip(
                      label: _f.category,
                      icon: Icons.category_outlined,
                      onRemove: () => setState(
                          () => _f = _f.copyWith(category: 'All'))),
                if (_f.sort != ExpenseSort.newest)
                  _ActiveChip(
                      label: _f.sort.label,
                      icon: Icons.sort,
                      onRemove: () => setState(
                          () => _f = _f.copyWith(sort: ExpenseSort.newest))),
                if (_f.allMonths)
                  _ActiveChip(
                      label: 'All months',
                      icon: Icons.date_range,
                      onRemove: () => setState(
                          () => _f = _f.copyWith(allMonths: false))),
                TextButton(onPressed: _clearAll, child: const Text('Clear all')),
              ],
            ),
          ),
        // What's shown.
        if (items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                      '${items.length} ${items.length == 1 ? 'expense' : 'expenses'}',
                      style: context.texts.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                ),
                Text('Total ${inr(total)}',
                    style: context.texts.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        Expanded(
          child: items.isEmpty
              ? _EmptyState(
                  filtering: filtering,
                  month: monthLabel(m.currentMonth),
                  canSearchAllMonths: _query.isNotEmpty && !_f.allMonths,
                  onClear: _clearAll,
                  onSearchAll: () =>
                      setState(() => _f = _f.copyWith(allMonths: true)),
                  onAdd: () => showEditExpense(context, m, null),
                )
              : _f.sort == ExpenseSort.newest
                  ? _GroupedList(items: items)
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                      itemCount: items.length,
                      separatorBuilder: (_, i) => const Divider(height: 1),
                      itemBuilder: (_, i) => ExpenseListItem(e: items[i]),
                    ),
        ),
      ],
    );
  }
}

/// Newest-first list grouped under day headings with each day's total.
class _GroupedList extends StatelessWidget {
  final List<Expense> items;
  const _GroupedList({required this.items});

  String _dayLabel(String iso) {
    final today = todayIso();
    final yesterday = ymd(DateTime.now().subtract(const Duration(days: 1)));
    if (iso == today) return 'Today';
    if (iso == yesterday) return 'Yesterday';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    final sameYear = d.year == DateTime.now().year;
    return DateFormat(sameYear ? 'EEE, d MMM' : 'EEE, d MMM yyyy').format(d);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    // Headers and rows in one flat list (items are already newest first).
    final rows = <Widget>[];
    var i = 0;
    while (i < items.length) {
      final day = items[i].date;
      var j = i;
      var dayTotal = 0.0;
      while (j < items.length && items[j].date == day) {
        dayTotal += items[j].amt;
        j++;
      }
      final headStyle = context.texts.titleSmall?.copyWith(
          color: scheme.onSurfaceVariant, fontWeight: FontWeight.w700);
      rows.add(Padding(
        padding: EdgeInsets.fromLTRB(4, rows.isEmpty ? 4 : 16, 4, 4),
        child: Row(
          children: [
            Expanded(child: Text(_dayLabel(day), style: headStyle)),
            Text(inr(dayTotal), style: headStyle),
          ],
        ),
      ));
      for (var k = i; k < j; k++) {
        if (k > i) rows.add(const Divider(height: 1));
        rows.add(ExpenseListItem(e: items[k], showDate: false));
      }
      i = j;
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      children: rows,
    );
  }
}

class _ActiveChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onRemove;
  const _ActiveChip(
      {required this.label, required this.icon, required this.onRemove});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: InputChip(
          avatar: Icon(icon, size: 18),
          label: Text(label),
          onDeleted: onRemove,
          deleteButtonTooltipMessage: 'Remove filter',
        ),
      );
}

class _EmptyState extends StatelessWidget {
  final bool filtering;
  final String month;
  final bool canSearchAllMonths;
  final VoidCallback onClear;
  final VoidCallback onSearchAll;
  final VoidCallback onAdd;
  const _EmptyState({
    required this.filtering,
    required this.month,
    required this.canSearchAllMonths,
    required this.onClear,
    required this.onSearchAll,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(filtering ? Icons.search_off : Icons.receipt_long_outlined,
                size: 44, color: scheme.onSurfaceVariant),
            const SizedBox(height: 10),
            Text(filtering ? 'No expenses match' : 'No expenses in $month',
                textAlign: TextAlign.center,
                style: context.texts.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
                filtering
                    ? 'Try another search, or clear the filters.'
                    : 'Tap Add to record what you spend.',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (filtering)
                  OutlinedButton(
                      onPressed: onClear, child: const Text('Clear filters')),
                if (canSearchAllMonths)
                  FilledButton.tonal(
                      onPressed: onSearchAll,
                      child: const Text('Search all months')),
                if (!filtering)
                  FilledButton.icon(
                      onPressed: onAdd,
                      icon: const Icon(Icons.add),
                      label: const Text('Add expense')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Filter & sort sheet. Returns the new filters when "Show results" is tapped.
class _FilterSheet extends StatefulWidget {
  final ExpenseFilters initial;
  final List<String> members;
  final List<String> categories;
  final String monthLabel;
  const _FilterSheet({
    required this.initial,
    required this.members,
    required this.categories,
    required this.monthLabel,
  });
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late ExpenseFilters _f = widget.initial;

  Widget _heading(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(t,
            style: context.texts.labelSmall?.copyWith(
                color: context.scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5)),
      );

  Widget _chips<T>(List<(T, String)> options, T selected, ValueChanged<T> on) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (value, label) in options)
            ChoiceChip(
              label: Text(label),
              selected: selected == value,
              onSelected: (_) => setState(() => on(value)),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Filter & sort',
                      style: context.texts.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
                TextButton(
                  onPressed: () => setState(() => _f = const ExpenseFilters()),
                  child: const Text('Reset'),
                ),
              ],
            ),
            _heading('SHOW'),
            _chips<bool>([
              (false, widget.monthLabel),
              (true, 'All months'),
            ], _f.allMonths, (v) => _f = _f.copyWith(allMonths: v)),
            _heading('SORT BY'),
            _chips<ExpenseSort>([
              for (final s in ExpenseSort.values) (s, s.label),
            ], _f.sort, (v) => _f = _f.copyWith(sort: v)),
            _heading('MEMBER'),
            _chips<String>([
              ('All', 'Everyone'),
              for (final mb in widget.members) (mb, mb),
            ], _f.member, (v) => _f = _f.copyWith(member: v)),
            _heading('CATEGORY'),
            _chips<String>([
              ('All', 'All categories'),
              for (final c in widget.categories) (c, c),
            ], _f.category, (v) => _f = _f.copyWith(category: v)),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, _f),
              child: const Text('Show results'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthChip extends StatelessWidget {
  final AppModel m;
  const _MonthChip({required this.m});
  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: const Icon(Icons.calendar_month, size: 18),
      label: Text(monthLabel(m.currentMonth)),
      onPressed: () async {
        final picked = await showMonthPicker(context, m.currentMonth);
        if (picked != null) m.setMonth(picked);
      },
    );
  }
}
