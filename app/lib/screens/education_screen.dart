import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/backend.dart';
import '../widgets/common.dart';

/// Bundled starter content. Production content should be medically reviewed and managed from the
/// admin panel (Firestore `educational_content`); anything published there is shown first.
const _bundled = <({String id, String title, String body})>[
  (
    id: 'phases',
    title: 'The four phases of the cycle',
    body: 'The cycle is often described in four phases. Menstrual: bleeding. Follicular: the body prepares an egg. Ovulation: an egg is released. '
        'Luteal: the time before the next period. Length and timing differ between people and from cycle to cycle, so an app can only estimate.',
  ),
  (
    id: 'pms',
    title: 'What is PMS?',
    body: 'Premenstrual syndrome (PMS) describes physical or emotional changes some people notice in the days before a period, such as tiredness, bloating, '
        'breast tenderness or mood changes. Many people have mild symptoms, some have none, and a few have symptoms that interfere with daily life. '
        'If symptoms are severe or disruptive, a healthcare professional can help.',
  ),
  (
    id: 'cramps',
    title: 'Cramps and comfort',
    body: 'Period cramps are common. Heat, rest and gentle movement help some people. Over-the-counter options exist, but what is suitable depends on the person, '
        'so ask a pharmacist or doctor. Seek care for pain that is severe, new, getting worse, or comes with fainting, fever or very heavy bleeding.',
  ),
  (
    id: 'myths',
    title: 'Common myths',
    body: 'Myth: every cycle is 28 days. Reality: many healthy cycles are shorter or longer, and they vary. '
        'Myth: you cannot get pregnant during your period. Reality: it is less likely but not impossible, so cycle estimates are not contraception. '
        'Myth: everyone gets mood swings. Reality: experiences vary widely.',
  ),
  (
    id: 'support',
    title: 'How to support a partner',
    body: 'Ask what would help instead of guessing. Some people want company, some want practical help, some want space. Respect what she chooses to share, '
        'avoid assumptions about her mood, and follow through on small things you offer.',
  ),
];

class EducationScreen extends StatefulWidget {
  const EducationScreen({super.key});
  @override
  State<EducationScreen> createState() => _EducationScreenState();
}

class _EducationScreenState extends State<EducationScreen> {
  final _q = TextEditingController();
  final _chat = <({bool user, String text, bool escalated})>[];
  bool _busy = false;

  Future<void> _ask() async {
    final q = _q.text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _chat.add((user: true, text: q, escalated: false));
      _busy = true;
      _q.clear();
    });
    try {
      final r = await Backend.instance.askAssistant(q);
      setState(() => _chat.add((user: false, text: r['answer'] as String, escalated: r['escalated'] == true)));
    } catch (e) {
      final m = RegExp(r'\] (.+)$').firstMatch(e.toString())?.group(1) ?? 'The assistant is unavailable right now.';
      setState(() => _chat.add((user: false, text: m, escalated: false)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
        Text('Learn', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SectionTitle('Ask the assistant'),
        const Disclaimer('General education only. It does not see anyone\'s logs, cannot diagnose, and will point you to professional care for concerning symptoms.'),
        for (final m in _chat)
          Align(
            alignment: m.user ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.all(12),
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
              decoration: BoxDecoration(
                color: m.user ? Pc.rose : (m.escalated ? const Color(0xFFFFE3E3) : Pc.blush),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(m.text, style: TextStyle(color: m.user ? Colors.white : Pc.plum)),
            ),
          ),
        Row(children: [
          Expanded(child: TextField(controller: _q, onSubmitted: (_) => _ask(), decoration: const InputDecoration(hintText: 'e.g. What is PMS?'))),
          const SizedBox(width: 8),
          IconButton.filled(onPressed: _busy ? null : _ask, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
        ]),
        const SectionTitle('Articles'),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('educational_content').orderBy('title').snapshots(),
          builder: (c, snap) {
            final remote = snap.data?.docs.map((d) => (id: d.id, title: d.data()['title'] as String, body: d.data()['body'] as String, reviewed: d.data()['reviewedOn'] as String?)).toList() ?? const [];
            final items = [
              ...remote,
              ..._bundled.map((b) => (id: b.id, title: b.title, body: b.body, reviewed: 'Dec 2026 · starter content')),
            ];
            return Column(children: [
              for (final a in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      children: [
                        Align(alignment: Alignment.centerLeft, child: Text(a.body)),
                        const SizedBox(height: 8),
                        Align(alignment: Alignment.centerLeft, child: Text('Last reviewed: ${a.reviewed ?? 'not recorded'}', style: const TextStyle(fontSize: 11, color: Pc.mist))),
                      ],
                    ),
                  ),
                ),
            ]);
          },
        ),
        const Disclaimer('Educational content is not a substitute for professional medical advice.'),
      ]);
}
