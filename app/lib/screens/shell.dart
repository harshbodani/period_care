import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/cycle_engine.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/notification_service.dart';
import '../services/projection_sync.dart';
import '../services/providers.dart';
import '../services/reminders.dart';
import '../services/widget_service.dart';
import '../widgets/common.dart';
import 'care_screen.dart';
import 'calendar_screen.dart';
import 'partner_calendar_screen.dart';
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
  Timer? _debounce;
  String? _consentEnsuredFor;

  @override
  void initState() {
    super.initState();
    // periodcare://pair?code=123456  (invitation link or scanned QR payload)
    _links = AppLinks().uriLinkStream.listen(_onLink);
    WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
  }

  @override
  void dispose() {
    _links?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  /// Replaces the old server: re-plans local reminders and (for the data owner) rewrites the partner's view
  /// whenever data, consent, settings or the connection change. Failing closed: if consent has not loaded yet,
  /// nothing extra is shared.
  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 900), _sync);
  }

  Future<void> _sync() async {
    if (!mounted) return;
    final prefs = ref.read(notifPrefsProvider).valueOrNull ?? const NotificationPrefs();
    final loc = NotificationService.location;
    final now = DateTime.now();
    final cid = ref.read(coupleIdProvider);
    var plan = <PlannedReminder>[];
    try {
      if (widget.profile.isTracker) {
        final periodsAsync = ref.read(periodsProvider);
        if (!periodsAsync.hasValue) return;
        final periods = periodsAsync.value!;
        final stats = CycleEngine.analyze(periods.map((p) => PeriodSpan(p.start, p.end)).toList());
        plan = planOwnReminders(stats: stats.lastStart == null ? null : stats, prefs: prefs, loc: loc, now: now);
        WidgetService.refreshFromPrefs(stats, todayStr());

        if (cid != null) {
          if (_consentEnsuredFor != cid) {
            await Backend.instance.ensureConsent(cid);
            _consentEnsuredFor = cid;
          }
          final consent = ref.read(myConsentProvider).valueOrNull ?? const Consent();
          final today = todayStr();
          final log = ref.read(dailyLogProvider(today)).valueOrNull;
          final latest = periods.isEmpty ? null : periods.first;
          final active = latest != null &&
              latest.end == null &&
              latest.start.compareTo(today) <= 0 &&
              diffDays(today, latest.start) < 14;
          final built = buildProjection(
            consent,
            periods: periods,
            today: today,
            periodActive: active,
            symptomsToday: log?.symptoms ?? const [],
            moodToday: log?.mood,
            comfort: ref.read(comfortProvider).valueOrNull ?? const {},
          );
          try {
            await Backend.instance.writeProjection(cid, built);
            final shared = (built['fields'] as Map).keys.join(', ');
            _status('Partner view updated at ${TimeOfDay.now().format(context)}. Sharing: ${shared.isEmpty ? 'nothing (all switches off)' : shared}.'
                '${periods.isEmpty ? ' You have not logged any period yet, so there are no dates to share.' : ''}');
          } catch (e) {
            _status('Could not update partner view: $e');
          }
        }
      } else if (cid == null) {
        // Solo supporter: reminders from the manually entered estimate.
        plan = planOwnReminders(stats: ref.read(soloCycleProvider).valueOrNull, prefs: prefs, loc: loc, now: now);
      } else {
        // Paired supporter: only what she shares and allows.
        final proj = ref.read(partnerProjectionProvider).valueOrNull;
        final next = (proj?.fields['nextPeriod'] as Map?)?['estimatedDate'] as String?;
        final permits = ref.read(partnerConsentProvider).valueOrNull?.on('notifyPeriodExpected') ?? false;
        plan = planPartnerReminders(sharedNextDate: next, shePermitsExpectedAlerts: permits, prefs: prefs, loc: loc, now: now);
        // His widget shows only what she shares.
        final nextMap = proj?.fields['nextPeriod'] as Map?;
        if (next != null) {
          final d = diffDays(next, todayStr());
          WidgetService.setText(d > 0 ? 'Her period in ~$d day${d == 1 ? '' : 's'}' : d == 0 ? 'Her period expected today' : 'Her cycle check-in');
        } else if (nextMap == null) {
          WidgetService.setText('Period Care');
        }
      }
      final doodle = ref.read(partnerDoodleProvider).valueOrNull;
      if (doodle != null) WidgetService.updateDoodle(doodle);
      await NotificationService.replaceAll(plan);
      if (mounted) ref.read(plannedRemindersProvider.notifier).state = plan;
    } catch (e) {
      _status('Sync problem: $e');
    }
  }

  void _status(String m) {
    if (mounted) ref.read(syncStatusProvider.notifier).state = m;
  }


  Future<void> _onLink(Uri u) async {
    if (u.scheme != 'periodcare' || u.host != 'pair') return;
    final code = u.queryParameters['code'];
    if (code == null || ref.read(coupleIdProvider) != null || !mounted) return;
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
    // Anything that affects what is shared or scheduled re-triggers the sync.
    ref.listen(periodsProvider, (_, __) => _schedule());
    ref.listen(dailyLogProvider(todayStr()), (_, __) => _schedule());
    ref.listen(comfortProvider, (_, __) => _schedule());
    ref.listen(myConsentProvider, (_, __) => _schedule());
    ref.listen(syncRequestProvider, (_, __) {
      Backend.instance.forgetProjectionCache();
      _schedule();
    });
    ref.listen(coupleProvider, (_, __) => _schedule());
    ref.listen(notifPrefsProvider, (_, __) => _schedule());
    ref.listen(soloCycleProvider, (_, __) => _schedule());
    ref.listen(partnerProjectionProvider, (_, __) => _schedule());
    ref.listen(partnerDoodleProvider, (_, n) {
      final d = n.valueOrNull;
      if (d != null) WidgetService.updateDoodle(d);
    });
    ref.listen(partnerConsentProvider, (_, __) => _schedule());

    final tracker = widget.profile.isTracker;
    final pages = tracker
        ? <Widget>[const TodayScreen(), const CalendarScreen(), const InsightsScreen(), const SharingScreen(), const MoreScreen()]
        : <Widget>[const SupporterDashboard(), const PartnerCalendarScreen(), const CareScreen(), const SharingScreen(), const MoreScreen()];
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
            NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Calendar'),
            NavigationDestination(icon: Icon(Icons.checklist_outlined), selectedIcon: Icon(Icons.checklist), label: 'Care'),
            NavigationDestination(icon: Icon(Icons.link), label: 'Connect'),
            NavigationDestination(icon: Icon(Icons.menu), label: 'More'),
          ];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _i, children: pages)),
      bottomNavigationBar: NavigationBar(selectedIndex: _i, onDestinationSelected: (v) => setState(() => _i = v), destinations: dests),
    );
  }
}
