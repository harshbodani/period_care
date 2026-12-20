import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../services/backend.dart';
import '../widgets/common.dart';
import 'care_screen.dart';
import 'calendar_screen.dart';
import 'education_screen.dart';
import 'insights_screen.dart';
import 'settings_screen.dart';
import 'sharing_screen.dart';
import 'supporter_dashboard.dart';
import 'today_screen.dart';

class Shell extends ConsumerStatefulWidget {
  final UserProfile profile;
  const Shell({super.key, required this.profile});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _i = 0;
  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    // periodcare://pair?code=123456  (invitation link or scanned QR payload)
    _links = AppLinks().uriLinkStream.listen(_onLink);
  }

  @override
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  Future<void> _onLink(Uri u) async {
    if (u.scheme != 'periodcare' || u.host != 'pair') return;
    final code = u.queryParameters['code'];
    if (code == null || widget.profile.coupleId != null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Connect with your partner?'),
        content: const Text('Nothing is shared until each of you chooses what to share. You can disconnect at any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Connect')),
        ],
      ),
    );
    if (ok == true && mounted) {
      await runGuarded(context, () => Backend.instance.acceptInvite(code), ok: 'Connected');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final tracker = p.isTracker;
    final pages = tracker
        ? <Widget>[const TodayScreen(), const CalendarScreen(), const InsightsScreen(), const SharingScreen(), const MoreScreen()]
        : <Widget>[const SupporterDashboard(), const CareScreen(), const EducationScreen(), const SharingScreen(), const MoreScreen()];
    final dests = tracker
        ? const [
            NavigationDestination(icon: Icon(Icons.favorite_outline), selectedIcon: Icon(Icons.favorite), label: 'Today'),
            NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Calendar'),
            NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'Insights'),
            NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Partner'),
            NavigationDestination(icon: Icon(Icons.menu), label: 'More'),
          ]
        : const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.checklist_outlined), selectedIcon: Icon(Icons.checklist), label: 'Care'),
            NavigationDestination(icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book), label: 'Learn'),
            NavigationDestination(icon: Icon(Icons.link), label: 'Connect'),
            NavigationDestination(icon: Icon(Icons.menu), label: 'More'),
          ];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _i, children: pages)),
      bottomNavigationBar: NavigationBar(selectedIndex: _i, onDestinationSelected: (v) => setState(() => _i = v), destinations: dests),
    );
  }
}
