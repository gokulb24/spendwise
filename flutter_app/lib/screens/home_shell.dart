import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:provider/provider.dart';

import '../services/notification_service.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../widgets/expense_tile.dart';
import 'dashboard_tab.dart';
import 'expenses_tab.dart';
import 'goals_tab.dart';
import 'money_hub_tab.dart';
import 'profile_tab.dart';
import 'settings_screen.dart';

/// Root of the signed-in experience: a top bar (SpendWise + profile avatar),
/// Material 3 NavigationBar tabs and the Add-expense FAB.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// The Add button collapses to a round "+" while scrolling down, so it
  /// doesn't cover content, and expands again when scrolling up.
  bool _fabExtended = true;

  bool _onScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final extend = switch (n.direction) {
      ScrollDirection.reverse => false,
      ScrollDirection.forward => true,
      ScrollDirection.idle => n.metrics.pixels <= 0 ? true : _fabExtended,
    };
    if (extend != _fabExtended) setState(() => _fabExtended = extend);
    return false;
  }

  @override
  void initState() {
    super.initState();
    // Ask for notification permission early so reminders can fire.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService.requestPermission();
    });
  }

  void _goToTab(int i) => setState(() {
        _index = i;
        _fabExtended = true;
      });

  void _openProfile(AppModel m) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider.value(
            value: m, child: const ProfileScreen())));
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    // Dashboard & Expenses; not for view-only members.
    final showFab = (_index == 0 || _index == 1) && m.canEdit;
    final initial = (m.user?.displayName?.trim().isNotEmpty ?? false)
        ? m.user!.displayName!.trim()[0].toUpperCase()
        : '?';
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        // Settings on the left, account & family on the right, so the
        // SpendWise title stays centred between them.
        leading: IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen())),
        ),
        // Other tabs have their own large heading, so the brand title only
        // shows on the Dashboard instead of repeating above every tab.
        title: _index == 0
            ? Text('SpendWise',
                style: TextStyle(
                    fontFamily: 'GrandHotel',
                    fontWeight: FontWeight.w400,
                    fontSize: 34,
                    color: scheme.onSurface))
            : null,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Tooltip(
              message: 'Account & family',
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: () => _openProfile(m),
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: scheme.primaryContainer,
                  // Google account photo when there is one, like Google apps.
                  foregroundImage: m.user?.photoURL == null
                      ? null
                      : NetworkImage(m.user!.photoURL!),
                  // Offline or a broken link: just show the initial.
                  onForegroundImageError: m.user?.photoURL == null
                      ? null
                      : (_, _) {},
                  child: Text(initial,
                      style: context.texts.titleMedium?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ),
        ],
      ),
      body: NotificationListener<UserScrollNotification>(
        onNotification: _onScroll,
        child: IndexedStack(
          index: _index,
          children: [
            DashboardTab(onSeeAllExpenses: () => _goToTab(1)),
            const ExpensesTab(),
            const GoalsTab(),
            const MoneyHubTab(),
          ],
        ),
      ),
      floatingActionButton: AnimatedScale(
        duration: const Duration(milliseconds: 200),
        scale: showFab ? 1 : 0,
        child: FloatingActionButton.extended(
          heroTag: 'addExpenseFab',
          isExtended: _fabExtended,
          tooltip: 'Add expense',
          onPressed: () =>
              showEditExpense(context, context.read<AppModel>(), null),
          icon: const Icon(Icons.add),
          label: const Text('Add'),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _goToTab,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'Expenses'),
          NavigationDestination(
              icon: Icon(Icons.savings_outlined),
              selectedIcon: Icon(Icons.savings),
              label: 'Goals'),
          NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(Icons.account_balance_wallet),
              label: 'MoneyHub'),
        ],
      ),
    );
  }
}
