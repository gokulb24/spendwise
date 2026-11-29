import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/expense.dart';
import '../models/family_extras.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/expense_tile.dart';

/// Shared family shopping list: everyone sees the same list, adds items and
/// ticks them off. A bought item can be turned into an expense in one tap.
class ShoppingScreen extends StatefulWidget {
  const ShoppingScreen({super.key});
  @override
  State<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends State<ShoppingScreen> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _showBought = true;

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add(AppModel m) async {
    final text = _name.text.trim();
    if (text.isEmpty) return;
    _name.clear();
    _focus.requestFocus(); // keep typing the next item
    await m.addShoppingItem(text);
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final toBuy = m.shopping.where((i) => !i.done).toList();
    final bought = m.shopping.where((i) => i.done).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Shopping list'),
        actions: [
          if (bought.isNotEmpty)
            TextButton(
              onPressed: () => m.clearBoughtItems(),
              child: const Text('Clear bought'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              key: const Key('shoppingAdd'),
              controller: _name,
              focusNode: _focus,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _add(m),
              decoration: InputDecoration(
                hintText: 'Add an item, e.g. Milk 2 L',
                prefixIcon: const Icon(Icons.add_shopping_cart),
                suffixIcon: IconButton(
                  tooltip: 'Add',
                  icon: const Icon(Icons.add),
                  onPressed: () => _add(m),
                ),
              ),
            ),
          ),
          Expanded(
            child: m.shopping.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                          'Nothing on the list. Add what the family needs; '
                          'everyone sees the same list.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: scheme.onSurfaceVariant)),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    children: [
                      _label(context, 'To buy (${toBuy.length})'),
                      if (toBuy.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text('All done 🎉',
                              style:
                                  TextStyle(color: scheme.onSurfaceVariant)),
                        ),
                      for (final i in toBuy) _ShoppingTile(item: i),
                      if (bought.isNotEmpty) ...[
                        TextButton.icon(
                          style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft),
                          onPressed: () =>
                              setState(() => _showBought = !_showBought),
                          icon: Icon(_showBought
                              ? Icons.expand_less
                              : Icons.expand_more),
                          label: Text('Bought (${bought.length})'),
                        ),
                        if (_showBought)
                          for (final i in bought) _ShoppingTile(item: i),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _label(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 6, left: 4),
        child: Text(t,
            style: context.texts.titleSmall?.copyWith(
                color: context.scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700)),
      );
}

class _ShoppingTile extends StatelessWidget {
  final ShoppingItem item;
  const _ShoppingTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final m = context.read<AppModel>();
    final scheme = context.scheme;
    final who = item.done
        ? (m.nameOfUid(item.doneBy).isNotEmpty
            ? 'Bought by ${m.nameOfUid(item.doneBy)}'
            : 'Bought')
        : (m.nameOfUid(item.addedBy).isNotEmpty
            ? 'Added by ${m.nameOfUid(item.addedBy)}'
                '${item.at > 0 ? ' · ${timeAgo(item.at)}' : ''}'
            : '');
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: context.semantic.negativeContainer,
        child: Icon(Icons.delete_outline, color: context.semantic.negative),
      ),
      onDismissed: (_) => m.deleteShoppingItem(item.id),
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          contentPadding: const EdgeInsets.only(left: 4),
          leading: Checkbox(
            value: item.done,
            onChanged: (v) => m.setShoppingDone(item.id, v ?? false),
          ),
          title: Text(item.name,
              style: TextStyle(
                  decoration: item.done ? TextDecoration.lineThrough : null,
                  color: item.done ? scheme.onSurfaceVariant : null)),
          subtitle: who.isEmpty
              ? null
              : Text(who,
                  style: TextStyle(color: scheme.onSurfaceVariant)),
          trailing: PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) {
              if (v == 'expense') {
                showEditExpense(
                    context,
                    m,
                    Expense(
                      id: '',
                      date: todayIso(),
                      desc: item.name,
                      cat: m.categories.contains('Groceries')
                          ? 'Groceries'
                          : m.categories.first,
                      mem: m.members.isNotEmpty ? m.members.first : '',
                      amt: 0,
                      pay: 'UPI',
                    ));
              }
              if (v == 'delete') m.deleteShoppingItem(item.id);
            },
            itemBuilder: (_) => [
              if (m.canEdit)
                const PopupMenuItem(
                    value: 'expense', child: Text('Add as expense')),
              const PopupMenuItem(value: 'delete', child: Text('Remove')),
            ],
          ),
        ),
      ),
    );
  }
}
