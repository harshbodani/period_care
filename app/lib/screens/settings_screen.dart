import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/cycle_engine.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../services/widget_service.dart';
import '../widgets/common.dart';
import 'alerts_screen.dart';
import 'comfort_screen.dart';
import 'education_screen.dart';
import 'lock_screen.dart';
import 'today_screen.dart' show todayStr;

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).valueOrNull;
    if (profile == null) return const SizedBox.shrink();
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('More', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      if (profile.isTracker) ...[
        _tile(context, Icons.favorite_border, 'Comfort profile', () => const ComfortScreen()),
      ],
      if (!profile.isTracker) _tile(context, Icons.menu_book_outlined, 'Learn', () => const _LearnPage()),
      _tile(context, Icons.notifications_none, 'Upcoming reminders', () => const AlertsScreen()),
      _tile(context, Icons.tune, 'Notification settings', () => const NotificationSettingsScreen()),
      _tile(context, Icons.widgets_outlined, 'Home-screen widget', () => const WidgetSettingsScreen()),
      ListTile(leading: const Icon(Icons.lock_outline), title: const Text('App lock (PIN)'), trailing: const Icon(Icons.chevron_right), onTap: () => editAppLock(context)),
      const SectionTitle('Your data'),
      ListTile(
        leading: const Icon(Icons.download_outlined),
        title: const Text('Export my data'),
        onTap: () => runGuarded(context, () async {
          final d = await Backend.instance.exportMyData();
          await Share.share(const JsonEncoder.withIndent('  ').convert(d), subject: 'Period Care data export');
        }),
      ),
      ListTile(
        leading: const Icon(Icons.logout),
        title: const Text('Sign out'),
        onTap: () => runGuarded(context, Backend.instance.signOut),
      ),
      ListTile(
        leading: const Icon(Icons.delete_outline, color: Colors.red),
        title: const Text('Delete my account and data', style: TextStyle(color: Colors.red)),
        onTap: () => _confirmDelete(context),
      ),
      const Disclaimer('Deleting removes your logs, settings and connection permanently. Your partner\'s own account is not affected.'),
    ]);
  }

  Widget _tile(BuildContext c, IconData i, String t, Widget Function() page) => ListTile(
        leading: Icon(i),
        title: Text(t),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => page())),
      );

  Future<void> _confirmDelete(BuildContext context) async {
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete everything?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('This permanently deletes your account, your data and your connection. It cannot be undone. Enter your password to confirm.'),
          const SizedBox(height: 12),
          TextField(controller: pass, obscureText: true, decoration: const InputDecoration(hintText: 'Password')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(backgroundColor: Colors.red), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true && context.mounted) await runGuarded(context, () => Backend.instance.deleteAccount(pass.text));
  }
}

class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(notifPrefsProvider).valueOrNull ?? const NotificationPrefs();
    final tz = ref.watch(profileProvider).valueOrNull?.tz ?? 'UTC';
    final premium = ref.watch(isPremiumProvider).valueOrNull ?? false;
    final tracker = ref.watch(profileProvider).valueOrNull?.isTracker ?? true;
    Future<void> save(NotificationPrefs n) => runGuarded(context, () => Backend.instance.saveNotificationPrefs(n, tz));

    Widget time(String label, String value, void Function(String) set) => ListTile(
          title: Text(label),
          trailing: Text(value),
          onTap: () async {
            final parts = value.split(':').map(int.parse).toList();
            final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: parts[0], minute: parts[1]));
            if (t != null) set('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
          },
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SwitchListTile(
          title: const Text('Discreet mode'),
          subtitle: const Text('Lock-screen text says "Check-in reminder" instead of period details.'),
          value: p.discreet,
          onChanged: (v) => save(p.copyWith(discreet: v)),
        ),
        const SectionTitle('Reminders'),
        SwitchListTile(title: const Text('Period heads-up (3 days, 1 day, morning of)'), value: p.preHeadsUp, onChanged: (v) => save(p.copyWith(preHeadsUp: v))),
        if (tracker) ...[
          SwitchListTile(title: const Text('Remind me to log my period'), value: p.periodLogging, onChanged: (v) => save(p.copyWith(periodLogging: v))),
          SwitchListTile(title: const Text('Remind me to log symptoms'), value: p.symptomLogging, onChanged: (v) => save(p.copyWith(symptomLogging: v))),
        ],
        if (!premium)
          const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: PremiumGate(feature: 'advanced_notifications', child: SizedBox.shrink()))
        else ...[
          SwitchListTile(title: const Text('Luteal-phase reminder (gentle, no mood predictions)'), value: p.luteal, onChanged: (v) => save(p.copyWith(luteal: v))),
          SwitchListTile(
            title: const Text('Fertile-window reminder (estimate, not contraception)'),
            value: p.ovulation,
            onChanged: (v) => save(p.copyWith(ovulation: v)),
          ),
          SwitchListTile(title: const Text('Period end / phase change'), value: p.periodEnd, onChanged: (v) => save(p.copyWith(periodEnd: v))),
        ],
        const SectionTitle('Timing'),
        time('Delivery time', p.time, (v) => save(p.copyWith(time: v))),
        time('Quiet hours start', p.quietStart, (v) => save(p.copyWith(quietStart: v))),
        time('Quiet hours end', p.quietEnd, (v) => save(p.copyWith(quietEnd: v))),
        ListTile(
          title: const Text('Snooze length'),
          trailing: DropdownButton<int>(
            value: p.snoozeMinutes,
            items: const [10, 30, 60, 120].map((m) => DropdownMenuItem(value: m, child: Text('$m min'))).toList(),
            onChanged: (v) => v == null ? null : save(p.copyWith(snoozeMinutes: v)),
          ),
        ),
        Disclaimer('Times use your phone\'s time zone ($tz) and adjust for daylight saving. Partner notifications only arrive for things the data owner has chosen to share.'),
      ]),
    );
  }
}

class WidgetSettingsScreen extends ConsumerStatefulWidget {
  const WidgetSettingsScreen({super.key});
  @override
  ConsumerState<WidgetSettingsScreen> createState() => _WidgetSettingsState();
}

class _WidgetSettingsState extends ConsumerState<WidgetSettingsScreen> {
  bool _on = false, _day = false, _phase = false, _count = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => setState(() {
          _on = p.getBool('w_on') ?? false;
          _day = p.getBool('w_day') ?? false;
          _phase = p.getBool('w_phase') ?? false;
          _count = p.getBool('w_count') ?? false;
        }));
  }

  Future<void> _apply() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('w_on', _on);
    await p.setBool('w_day', _day);
    await p.setBool('w_phase', _phase);
    await p.setBool('w_count', _count);
    final stats = ref.read(ownStatsProvider);
    final solo = ref.read(soloCycleProvider).valueOrNull;
    await WidgetService.update(
        enabled: _on, showDay: _day, showPhase: _phase, showCountdown: _count, stats: solo ?? stats, today: todayStr());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Home-screen widget')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Disclaimer('Widgets can be seen on a locked or shared screen. Choose exactly what appears. By default it only shows "Period Care".'),
          PremiumGate(
            feature: 'home_widget',
            child: Column(children: [
              SwitchListTile(title: const Text('Enable widget data'), value: _on, onChanged: (v) => setState(() => _on = v)),
              SwitchListTile(title: const Text('Show cycle day'), value: _day, onChanged: _on ? (v) => setState(() => _day = v) : null),
              SwitchListTile(title: const Text('Show estimated phase'), value: _phase, onChanged: _on ? (v) => setState(() => _phase = v) : null),
              SwitchListTile(title: const Text('Show countdown (estimate)'), value: _count, onChanged: _on ? (v) => setState(() => _count = v) : null),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => runGuarded(context, _apply, ok: 'Widget updated'), child: const Text('Apply')),
            ]),
          ),
        ]),
      );
}

class _LearnPage extends StatelessWidget {
  const _LearnPage();
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Learn')), body: const SafeArea(child: EducationScreen()));
}
