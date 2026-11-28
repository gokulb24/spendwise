import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../services/app_lock.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';

/// App-wide settings, laid out like Android's own Settings: one row per
/// section showing its current value, each opening its own page.
/// Opened from the gear in the top bar.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  /// Notifications only get a row when they're blocked. The app asks for
  /// permission on first launch, but once someone taps "Don't allow" Android
  /// stops asking, so this row is the way back.
  bool _notifBlocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshNotif();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the phone's notification settings: re-check.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshNotif();
  }

  Future<void> _refreshNotif() async {
    final on = await NotificationService.areEnabled();
    if (mounted) setState(() => _notifBlocked = !on);
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final mode = context.watch<ThemeController>().mode;
    final lockOn = context.watch<AppLock>().enabled;
    final sem = context.semantic;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          if (_notifBlocked)
            _SettingsRow(
              icon: Icons.notifications_off_outlined,
              iconColor: sem.negative,
              title: 'Notifications are off',
              subtitle: 'Reminders can\'t alert you. Tap to turn them on.',
              onTap: NotificationService.openNotificationSettings,
            ),
          _SettingsRow(
            icon: Icons.palette_outlined,
            title: 'Appearance',
            subtitle: _themeLabel(mode),
            onTap: () => _open(const _AppearancePage()),
          ),
          _SettingsRow(
            icon: Icons.lock_outline,
            title: 'Security',
            subtitle: lockOn ? 'App lock on' : 'App lock off',
            onTap: () => _open(const _SecurityPage()),
          ),
          FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (context, snap) => _SettingsRow(
              icon: Icons.info_outline,
              title: 'About',
              subtitle: snap.hasData
                  ? 'SpendWise ${snap.data!.version}'
                  : 'SpendWise',
              onTap: () => _open(const _AboutPage()),
            ),
          ),
        ],
      ),
    );
  }
}

String _themeLabel(ThemeMode m) => switch (m) {
      ThemeMode.system => 'Auto (follows your phone)',
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
    };

class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Icon(icon, color: iconColor ?? scheme.primary),
      title: Text(title, style: context.texts.titleMedium),
      subtitle: Text(subtitle,
          style: context.texts.bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant)),
      onTap: onTap,
    );
  }
}

// ---------------------------------------------------------------------------
// Appearance

class _AppearancePage extends StatelessWidget {
  const _AppearancePage();

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeController>();
    const options = [
      (ThemeMode.system, Icons.brightness_auto_outlined, 'Auto',
        'Light or dark, following your phone\'s setting'),
      (ThemeMode.light, Icons.light_mode_outlined, 'Light', 'Always light'),
      (ThemeMode.dark, Icons.dark_mode_outlined, 'Dark', 'Always dark'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: RadioGroup<ThemeMode>(
        groupValue: theme.mode,
        onChanged: (v) {
          if (v != null) theme.setMode(v);
        },
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final (mode, icon, label, hint) in options)
              RadioListTile<ThemeMode>(
                value: mode,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                secondary: Icon(icon),
                title: Text(label),
                subtitle: Text(hint),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Security

class _SecurityPage extends StatelessWidget {
  const _SecurityPage();

  Future<void> _toggleLock(BuildContext context, bool value) async {
    final lock = context.read<AppLock>();
    final messenger = ScaffoldMessenger.of(context);
    if (value) {
      if (!await lock.deviceCanAuthenticate()) {
        messenger.showSnackBar(const SnackBar(
            duration: Duration(seconds: 5),
            content: Text('Set up a fingerprint or screen lock (PIN/password) '
                'on your phone first, then enable this.')));
        return;
      }
      await lock.setEnabled(true);
      final ok = await lock.authenticate(); // confirm it works
      if (!ok) {
        await lock.setEnabled(false); // couldn't verify — leave it off
        messenger.showSnackBar(const SnackBar(
            content: Text('Couldn\'t verify — app lock left off.')));
      } else {
        messenger.showSnackBar(const SnackBar(
            content: Text(
                'App lock on. You\'ll unlock each time you open the app.')));
      }
    } else {
      await lock.setEnabled(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Security')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SwitchListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            secondary: Icon(Icons.fingerprint, color: scheme.primary),
            title: const Text('App lock'),
            subtitle: const Text(
                'Ask for your fingerprint or phone PIN each time SpendWise '
                'opens'),
            value: context.watch<AppLock>().enabled,
            onChanged: (v) => _toggleLock(context, v),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// About

class _AboutPage extends StatelessWidget {
  const _AboutPage();

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (context, snap) {
          final version = snap.data?.version ?? '…';
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 24),
            children: [
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Image.asset('assets/logo.png',
                      width: 88, height: 88, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: Text('SpendWise',
                    style: context.texts.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ),
              Center(
                child: Text('Version $version',
                    style: context.texts.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                    'Track your family\'s spending, budgets, goals, loans '
                    'and insurance fund together.',
                    textAlign: TextAlign.center,
                    style: context.texts.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ),
              const SizedBox(height: 24),
              const Divider(height: 1),
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: Icon(Icons.description_outlined,
                    color: scheme.primary),
                title: const Text('Open-source licences'),
                subtitle: const Text('Software and fonts SpendWise uses'),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'SpendWise',
                  applicationVersion: version,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
