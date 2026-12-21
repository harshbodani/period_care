import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/doodle.dart';
import 'doodle_render.dart';

import '../core/cycle_engine.dart';
import '../core/theme.dart';

/// Pushes ONLY what the account holder chose to display to the home-screen widget.
/// Widgets can be visible on a locked or shared screen, so nothing is shown unless enabled
/// and the default text is generic. The native widget UI lives in android/ and ios/ (see README).
class WidgetService {
  static Future<void> update({
    required bool enabled,
    required bool showDay,
    required bool showPhase,
    required bool showCountdown,
    required CycleStats stats,
    required String today,
  }) async {
    String text = 'Period Care';
    if (enabled && stats.lastStart != null) {
      final ph = CycleEngine.phaseFor(today, stats);
      final next = CycleEngine.predictNext(stats);
      final parts = <String>[];
      if (showDay && ph != null) parts.add('Day ${ph.cycleDay}');
      if (showPhase && ph != null) parts.add(Pc.phaseLabel(ph.phase));
      if (showCountdown && next != null) {
        final d = diffDays(next, today);
        parts.add(d >= 0 ? '~$d d' : 'cycle check-in');
      }
      if (parts.isNotEmpty) text = parts.join(' · ');
    }
    await setText(text);
  }

  /// Sets the line shown on the cycle widget. Failures are ignored (the widget is optional).
  static Future<void> setText(String text) async {
    try {
      await HomeWidget.saveWidgetData<String>('pc_text', text);
      await HomeWidget.updateWidget(name: 'PeriodCareWidget', androidName: 'PeriodCareWidget', iOSName: 'PeriodCareWidget');
    } catch (_) {}
  }

  /// Re-applies HER saved widget choices (Settings > Home-screen widget) after her data changes.
  static Future<void> refreshFromPrefs(CycleStats stats, String today) async {
    final p = await SharedPreferences.getInstance();
    await update(
      enabled: p.getBool('w_on') ?? false,
      showDay: p.getBool('w_day') ?? false,
      showPhase: p.getBool('w_phase') ?? false,
      showCountdown: p.getBool('w_count') ?? false,
      stats: stats,
      today: today,
    );
  }

  static int? _lastDoodleMs;

  /// Draws the partner's latest doodle to a PNG and tells the doodle widget to reload it.
  static Future<void> updateDoodle(Doodle d) async {
    final ms = d.at?.millisecondsSinceEpoch ?? d.strokes.length;
    if (_lastDoodleMs == ms) return;
    try {
      final dir = (await getApplicationSupportDirectory()).path;
      final path = await renderDoodleFile(d.strokes, dir);
      await HomeWidget.saveWidgetData<String>('doodle_path', path);
      await HomeWidget.updateWidget(name: 'DoodleWidget', androidName: 'DoodleWidget');
      _lastDoodleMs = ms;
    } catch (_) {}
  }
}
