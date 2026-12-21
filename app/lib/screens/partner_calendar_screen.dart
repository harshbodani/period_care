import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../core/cycle_engine.dart';
import '../core/theme.dart';
import '../services/providers.dart';
import '../widgets/common.dart';

/// His calendar: shows ONLY what she has chosen to share (estimates, clearly labelled).
class PartnerCalendarScreen extends ConsumerStatefulWidget {
  const PartnerCalendarScreen({super.key});
  @override
  ConsumerState<PartnerCalendarScreen> createState() => _PartnerCalendarState();
}

class _PartnerCalendarState extends ConsumerState<PartnerCalendarScreen> {
  DateTime _focused = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final connected = ref.watch(coupleIdProvider) != null;
    final f = ref.watch(partnerProjectionProvider).valueOrNull?.fields ?? const <String, dynamic>{};
    final next = (f['nextPeriod'] as Map?)?['estimatedDate'] as String?;
    final fw = f['fertileWindow'] as Map?;
    final phase = f['phase'] as Map?;

    final period = <String>{};
    if (next != null) {
      for (var i = 0; i < 5; i++) {
        period.add(addDays(next, i));
      }
    }
    final fertile = <String>{};
    if (fw != null && fw['start'] != null && fw['end'] != null) {
      for (var d = fw['start'] as String; d.compareTo(fw['end'] as String) <= 0; d = addDays(d, 1)) {
        fertile.add(d);
      }
    }
    final ovulation = fw?['ovulation'] as String?;

    Widget? cell(DateTime day, bool today) {
      final k = fmtDate(day);
      Color? c;
      if (period.contains(k)) {
        c = Pc.rose;
      } else if (k == ovulation) {
        c = Pc.amber;
      } else if (fertile.contains(k)) {
        c = Pc.sage;
      }
      if (c == null && !today) return null;
      return Center(
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c?.withOpacity(0.28),
            shape: BoxShape.circle,
            border: today ? Border.all(color: Pc.roseDeep, width: 1.6) : (c != null ? Border.all(color: c, width: 1.2) : null),
          ),
          child: Text('${day.day}'),
        ),
      );
    }

    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Her cycle', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 12),
      if (!connected)
        const SoftCard(color: Pc.blush, child: Text('Connect with your partner to see what she shares here.'))
      else ...[
        if (phase != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: HeroCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Day ${phase['cycleDay']}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('${Pc.phaseLabel(phase['phase'] as String)} phase · estimate', style: const TextStyle(color: Colors.white70)),
                if (next != null) ...[
                  const SizedBox(height: 10),
                  Text('Next period around ${DateFormat.MMMEd().format(parseDate(next))}', style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ]),
            ),
          ),
        SoftCard(
          padding: const EdgeInsets.all(8),
          child: TableCalendar(
            firstDay: DateTime.utc(2015),
            lastDay: DateTime.utc(2035),
            focusedDay: _focused,
            startingDayOfWeek: StartingDayOfWeek.monday,
            headerStyle: const HeaderStyle(formatButtonVisible: false, titleCentered: true),
            onPageChanged: (d) => _focused = d,
            calendarBuilders: CalendarBuilders(
              defaultBuilder: (_, day, __) => cell(day, false),
              todayBuilder: (_, day, __) => cell(day, true),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 14, runSpacing: 6, children: const [
          _Key(Pc.rose, 'Period (about 5 days, estimate)'),
          _Key(Pc.sage, 'Fertile window (estimate)'),
          _Key(Pc.amber, 'Ovulation (estimate)'),
        ]),
        if (next == null && fw == null && phase == null)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: SoftCard(
              color: Pc.blush,
              child: Text('Nothing is shared yet. Only she can choose to share her cycle dates with you.'),
            ),
          ),
        const Disclaimer('Predictions are estimates and can be wrong. The fertile window is not contraception.'),
      ],
    ]);
  }
}

class _Key extends StatelessWidget {
  final Color color;
  final String label;
  const _Key(this.color, this.label);
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(radius: 6, backgroundColor: color),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ]);
}
