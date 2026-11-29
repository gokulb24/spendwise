import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/budget_table.dart';
import '../widgets/allowance_section.dart';
import '../widgets/income_section.dart';

/// Full-screen editor for the selected month's income and category budgets
/// (moved off the Dashboard so the home screen stays a clean summary).
class BudgetEditorScreen extends StatelessWidget {
  const BudgetEditorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    return GestureDetector(
      // Tapping empty space closes the keyboard (fields save on their own).
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Income & budgets'),
              Text(monthLabel(m.currentMonth),
                  style: context.texts.bodySmall
                      ?.copyWith(color: context.scheme.onSurfaceVariant)),
            ],
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: const [
            IncomeSection(),
            SizedBox(height: 14),
            BudgetTable(),
            SizedBox(height: 14),
            AllowanceSection(),
          ],
        ),
      ),
    );
  }
}
