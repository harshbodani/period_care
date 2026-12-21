import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/cycle_engine.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../widgets/common.dart';
import '../widgets/doodle_card.dart';
import '../widgets/order_buttons.dart';
import 'sharing_screen.dart' show kComfortFields;
import 'today_screen.dart' show todayStr;

/// Phase-specific ideas, phrased as possibilities, never assumptions about her mood or needs.
const _tips = <String, List<String>>{
  'menstrual': [
    'You could ask whether she would like a warm drink or a heating pad.',
    'Offering to pick up dinner may take something off her plate, if she wants that.',
    'Ask whether she would like company, practical help or some space today.',
  ],
  'follicular': [
    'Some people feel more energetic around now. You could suggest a plan she might enjoy, if she is up for it.',
    'A simple "anything I can do this week?" keeps the door open.',
  ],
  'ovulation': [
    'You could suggest something fun together, if she feels like it.',
    'Check in rather than assume how she is feeling.',
  ],
  'luteal': [
    'Some people feel more tired or sensitive in this phase, and many do not. A gentle "how are you feeling?" is a good start.',
    'Offer to handle a chore or two, and let her say yes or no.',
  ],
  'unknown': [
    'A quick "how are you feeling today?" is always welcome.',
    'Ask what would help most right now, rather than guessing.',
  ],
};

const _messages = [
  'Thinking of you. Anything I can do today?',
  'I am here if you want company, and happy to give space if you want that instead.',
  'Want me to pick up something for dinner?',
  'No need to reply. Just sending a hug.',
];

class SupporterDashboard extends ConsumerWidget {
  const SupporterDashboard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).valueOrNull;
    if (profile == null) return const SizedBox.shrink();
    final partnerUid = ref.watch(partnerUidProvider).valueOrNull;
    final connected = partnerUid != null && partnerUid.isNotEmpty;

    return ListView(padding: const EdgeInsets.all(20), children: [
      Text(DateFormat.MMMMEEEEd().format(DateTime.now()), style: const TextStyle(fontSize: 13, color: Pc.mist)),
      Text('${greeting()}${profile.displayName.isEmpty ? '' : ', ${profile.displayName}'}',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 14),
      const HeroCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Care that is shared by choice', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.15)),
          SizedBox(height: 6),
          Text('You see only what she has chosen to share. Ask, listen, and help in ways she wants.', style: TextStyle(color: Colors.white70)),
        ]),
      ),
      const SizedBox(height: 14),
      if (profile.mode == 'solo' && !connected)
        const _SoloCard()
      else if (!connected)
        const SoftCard(
          color: Pc.blush,
          child: Text('You are not connected yet. Open the Connect tab to invite your partner or enter her code. '
              'Until then, nothing about her cycle is shown.'),
        )
      else
        const _PairedCards(),
      const SizedBox(height: 12),
      const DoodleCard(),
      const _TipsAndActions(),
      const Disclaimer('Suggestions are ideas, not assumptions. People experience their cycles differently. Ask what she wants.'),
    ]);
  }
}

class _PairedCards extends ConsumerWidget {
  const _PairedCards();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proj = ref.watch(partnerProjectionProvider).valueOrNull;
    if (proj == null) return const Center(child: CircularProgressIndicator());
    final f = proj.fields;
    Widget unavailable(String what) => SoftCard(
          child: Row(children: [
            const Icon(Icons.visibility_off_outlined, color: Pc.mist),
            const SizedBox(width: 12),
            Expanded(child: Text('$what: not shared. Only she can choose to share this.', style: const TextStyle(color: Pc.mist))),
          ]),
        );

    final cards = <Widget>[];
    if (proj.updatedAt == null) {
      cards.add(const SoftCard(
        color: Pc.blush,
        child: Text('Her app has not sent anything yet. After she turns a switch on, she needs to open the app once '
            '(Partner tab, then "Sync now"). Updates only arrive while her phone has the app running.'),
      ));
    }

    final next = f['nextPeriod'] as Map?;
    cards.add(next != null
        ? SoftCard(
            child: Row(children: [
              const Icon(Icons.event_outlined, color: Pc.rose),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Next period (prediction)', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(next['estimatedDate'] == null
                      ? 'Not enough data yet'
                      : '${DateFormat.MMMEd().format(parseDate(next['estimatedDate']))}'
                          ' · ${_daysText(next['estimatedDate'] as String)}'),
                ]),
              ),
              EstimateBadge(confidence: next['confidence'] as String?),
            ]),
          )
        : unavailable('Next period'));

    final phase = f['phase'] as Map?;
    cards.add(phase != null
        ? SoftCard(
            child: Row(children: [
              CircleAvatar(radius: 8, backgroundColor: Pc.phaseColor(phase['phase'] as String)),
              const SizedBox(width: 14),
              Expanded(child: Text('${Pc.phaseLabel(phase['phase'] as String)} phase · day ${phase['cycleDay']}', style: const TextStyle(fontWeight: FontWeight.w600))),
              const EstimateBadge(),
            ]),
          )
        : unavailable('Cycle phase'));

    final status = f['periodStatus'] as Map?;
    if (status != null) {
      cards.add(SoftCard(child: Text(status['onPeriod'] == true ? 'Her period has started.' : 'Her period has not started.')));
    }

    final symptoms = (f['symptoms'] as List?) ?? const [];
    if (f.containsKey('symptoms')) {
      cards.add(SoftCard(
        child: symptoms.isEmpty
            ? const Text('She has not shared any symptoms today.')
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Shared symptoms', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [for (final s in symptoms) Chip(label: Text('${s['type']} · ${s['intensity']}/10'))]),
              ]),
      ));
    }
    if (f['mood'] != null) {
      cards.add(SoftCard(child: Text('Mood she shared: ${(f['mood'] as Map)['mood']}')));
    }

    final prefs = f['preferences'] as Map?;
    if (prefs != null && prefs.isNotEmpty) {
      cards.add(SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('What helps her', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final e in prefs.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text('${kComfortFields[e.key] ?? e.key}: ${e.value}'),
            ),
        ]),
      ));
    }

    final fw = f['fertileWindow'] as Map?;
    if (fw != null) {
      cards.add(SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Estimated fertile window', style: TextStyle(fontWeight: FontWeight.w700)),
          Text('${DateFormat.MMMd().format(parseDate(fw['start']))} to ${DateFormat.MMMd().format(parseDate(fw['end']))}'),
          const Disclaimer('Estimate only. Not contraception.'),
        ]),
      ));
    }

    return Column(children: [
      for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
      Align(
        alignment: Alignment.centerLeft,
        child: Text(proj.updatedAt == null ? 'Nothing shared yet.' : 'Last updated ${DateFormat.MMMd().add_jm().format(proj.updatedAt!)}',
            style: const TextStyle(fontSize: 12, color: Pc.mist)),
      ),
      const SizedBox(height: 12),
    ]);
  }

  String _daysText(String date) {
    final d = diffDays(date, todayStr());
    if (d == 0) return 'estimated today';
    if (d < 0) return '${-d} day${d == -1 ? '' : 's'} past the estimate';
    return 'in $d day${d == 1 ? '' : 's'}';
  }
}

/// Solo mode: partner-entered, clearly labelled as manual.
class _SoloCard extends ConsumerWidget {
  const _SoloCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(soloCycleProvider).valueOrNull;
    final today = todayStr();
    final phase = s == null ? null : CycleEngine.phaseFor(today, s);
    final next = s == null ? null : CycleEngine.predictNext(s);
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Manually entered by you', style: TextStyle(fontWeight: FontWeight.w700))),
          const EstimateBadge(confidence: 'manual'),
        ]),
        const SizedBox(height: 8),
        if (s == null)
          const Text('Add the date her last period started and her usual cycle length to see estimates.')
        else ...[
          Text('Last start: ${DateFormat.MMMd().format(parseDate(s.lastStart!))} · cycle length ${s.avgCycle} days'),
          if (phase != null) Text('Estimated: ${Pc.phaseLabel(phase.phase)} phase, day ${phase.cycleDay}'),
          if (next != null) Text('Next period (estimate): ${DateFormat.MMMEd().format(parseDate(next))}'),
        ],
        const SizedBox(height: 8),
        const Text('This is not live or verified. It only reflects what you typed in.', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => _edit(context, s), child: Text(s == null ? 'Add her details' : 'Update')),
      ]),
    );
  }

  Future<void> _edit(BuildContext context, CycleStats? s) async {
    var start = s?.lastStart ?? todayStr();
    final len = TextEditingController(text: '${s?.avgCycle ?? 28}');
    await showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Her cycle details'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Last period started'),
              trailing: Text(DateFormat.MMMd().format(parseDate(start))),
              onTap: () async {
                final d = await showDatePicker(context: c, initialDate: parseDate(start), firstDate: DateTime(2020), lastDate: DateTime.now());
                if (d != null) set(() => start = fmtDate(d));
              },
            ),
            TextField(controller: len, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Typical cycle length (days)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final n = int.tryParse(len.text) ?? 28;
                Navigator.pop(c);
                runGuarded(context, () => Backend.instance.saveSoloCycle(start, n.clamp(15, 60)));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TipsAndActions extends ConsumerWidget {
  const _TipsAndActions();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proj = ref.watch(partnerProjectionProvider).valueOrNull;
    final solo = ref.watch(soloCycleProvider).valueOrNull;
    String phase = 'unknown';
    final shared = proj?.fields['phase'] as Map?;
    if (shared != null) {
      phase = shared['phase'] as String;
    } else if (solo != null) {
      phase = CycleEngine.phaseFor(todayStr(), solo)?.phase ?? 'unknown';
    }
    final coupleId = ref.watch(coupleIdProvider);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionTitle('Ideas for today'),
      for (final t in _tips[phase]!)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SoftCard(child: Row(children: [
            const Icon(Icons.lightbulb_outline, color: Pc.amber),
            const SizedBox(width: 12),
            Expanded(child: Text(t)),
          ])),
        ),
      const SectionTitle('Get her something'),
      SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            (proj?.fields['preferences'] as Map?)?.isNotEmpty == true
                ? 'Based on what she chose to share. You pay in the Blinkit or Zomato app.'
                : 'Ideas to start from. Ask her first. You pay in the Blinkit or Zomato app.',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 8),
          for (final item in _giftIdeas(proj))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [Expanded(child: Text(item)), OrderButtons(item)]),
            ),
        ]),
      ),
      const SectionTitle('Quick actions'),
      if (coupleId == null)
        const Text('Messages and shared reminders unlock once you are connected.')
      else
        Wrap(spacing: 8, runSpacing: 8, children: [
          ActionChip(avatar: const Icon(Icons.chat_bubble_outline, size: 18), label: const Text('Send a supportive message'), onPressed: () => _compose(context, coupleId)),
          ActionChip(avatar: const Icon(Icons.favorite, size: 18), label: const Text('Send a hug'), onPressed: () => runGuarded(context, () => Backend.instance.sendMessage(coupleId, '🤗 Sending you a hug'), ok: 'Sent')),
          ActionChip(avatar: const Icon(Icons.check_circle_outline, size: 18), label: const Text('Brought her chocolate'), onPressed: () => _gesture(context, coupleId, 'Brought her chocolate')),
          ActionChip(avatar: const Icon(Icons.shopping_basket_outlined, size: 18), label: const Text('Remind me to buy groceries'), onPressed: () => runGuarded(context, () => Backend.instance.addTask(coupleId, 'Buy groceries', Backend.instance.uid), ok: 'Added to checklist')),
          ActionChip(avatar: const Icon(Icons.shopping_bag_outlined, size: 18), label: const Text('Remind me to buy her products'), onPressed: () => runGuarded(context, () => Backend.instance.addTask(coupleId, 'Pick up her preferred period products (ask first)', Backend.instance.uid), ok: 'Added to checklist')),
        ]),
      const SectionTitle('Symptom and mood decoder'),
      const _Decoder(),
    ]);
  }

  List<String> _giftIdeas(Projection? proj) {
    final prefs = (proj?.fields['preferences'] as Map?) ?? const {};
    final out = <String>[
      for (final key in ['snacks', 'chocolates', 'drinks', 'products'])
        for (final part in (prefs[key] ?? '').toString().split(RegExp(r'[,;\n]')))
          if (part.trim().isNotEmpty) part.trim(),
    ];
    return out.isNotEmpty ? out.take(6).toList() : const ['dark chocolate', 'herbal tea', 'hot water bag'];
  }

  Future<void> _gesture(BuildContext c, String cid, String text) async {
    await runGuarded(c, () => Backend.instance.addTask(cid, text, Backend.instance.uid, done: true), ok: 'Recorded');
  }

  Future<void> _compose(BuildContext context, String cid) async {
    final ctl = TextEditingController(text: _messages.first);
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Edit before sending'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 6, children: [for (final m in _messages) ActionChip(label: Text(m.length > 22 ? '${m.substring(0, 22)}…' : m), onPressed: () => ctl.text = m)]),
          const SizedBox(height: 10),
          TextField(controller: ctl, maxLines: 3, maxLength: 500),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              Navigator.pop(c);
              runGuarded(context, () => Backend.instance.sendMessage(cid, ctl.text.trim()), ok: 'Sent');
            },
            child: const Text('Send'),
          ),
        ],
      ),
    );
  }
}

class _Decoder extends StatelessWidget {
  const _Decoder();
  static const items = [
    ('Cramps', 'Can range from mild to very painful. Not everyone gets them.', 'Offer a heating pad or tea if she wants one. Take tasks off her plate.', 'Saying "it is just cramps" or telling her to push through.'),
    ('Fatigue', 'Many people feel more tired around their period, though not everyone does.', 'Offer to handle dinner or errands. Let her rest.', 'Pressuring her to go out or assuming she is bored of you.'),
    ('Irritability or low mood', 'Mood can shift for some people around their cycle. Others notice nothing.', 'Listen, stay calm, ask what would help.', '"Is it that time of the month?" Dismissing how she feels as hormones.'),
    ('Bloating or nausea', 'Common and uncomfortable. It varies a lot between people.', 'Ask what foods feel okay. Keep water and snacks handy.', 'Comments about her body or what she eats.'),
  ];
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final i in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SoftCard(
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(i.$1, style: const TextStyle(fontWeight: FontWeight.w600)),
                children: [
                  Align(alignment: Alignment.centerLeft, child: Text(i.$2)),
                  const SizedBox(height: 6),
                  Align(alignment: Alignment.centerLeft, child: Text('Helpful: ${i.$3}')),
                  const SizedBox(height: 6),
                  Align(alignment: Alignment.centerLeft, child: Text('Better to avoid: ${i.$4}')),
                ],
              ),
            ),
          ),
        const Disclaimer('Symptoms differ between individuals. When in doubt, ask her.'),
      ]);
}
