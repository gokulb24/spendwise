import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_model.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Monthly spending limit per person (pocket money, a household allowance).
/// The same every month; leave empty for no limit. Shown as progress in
/// "Spending by Member", with alerts at 80% and 100%.
class AllowanceSection extends StatelessWidget {
  const AllowanceSection({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    return SectionCard(
      title: 'Allowance per person',
      subtitle: 'Monthly limit · leave empty for none',
      child: LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 640 ? 3 : 2;
        return GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            mainAxisExtent: 74,
          ),
          children: [
            for (final mb in m.members)
              _AllowanceField(member: mb, value: m.allowances[mb] ?? 0),
          ],
        );
      }),
    );
  }
}

class _AllowanceField extends StatefulWidget {
  final String member;
  final double value;
  const _AllowanceField({required this.member, required this.value});
  @override
  State<_AllowanceField> createState() => _AllowanceFieldState();
}

class _AllowanceFieldState extends State<_AllowanceField> {
  late final TextEditingController _c = TextEditingController(
      text: widget.value > 0 ? widget.value.round().toString() : '');
  Timer? _debounce;
  late final AppModel _model = context.read<AppModel>();

  @override
  void didUpdateWidget(covariant _AllowanceField old) {
    super.didUpdateWidget(old);
    final t = widget.value > 0 ? widget.value.round().toString() : '';
    if (!_c.selection.isValid && _c.text != t) _c.text = t;
  }

  void _save() {
    _debounce?.cancel();
    _debounce = null;
    final v = double.tryParse(_c.text.trim()) ?? 0;
    if (v != widget.value) _model.setAllowance(widget.member, v);
  }

  @override
  void dispose() {
    if (_debounce != null) _save();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(widget.member,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.labelSmall?.copyWith(
                color: context.scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        TextField(
          key: Key('allowance-${widget.member}'),
          controller: _c,
          keyboardType: TextInputType.number,
          decoration:
              const InputDecoration(prefixText: '₹ ', hintText: 'No limit'),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 800), _save);
          },
          onSubmitted: (_) => _save(),
          onTapOutside: (_) => _save(),
        ),
      ],
    );
  }
}
