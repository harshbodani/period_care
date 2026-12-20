import 'package:home_widget/home_widget.dart';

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
    await HomeWidget.saveWidgetData<String>('pc_text', text);
    await HomeWidget.updateWidget(name: 'PeriodCareWidget', iOSName: 'PeriodCareWidget');
  }
}
