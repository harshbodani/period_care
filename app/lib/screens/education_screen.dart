import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../widgets/common.dart';

/// Bundled starter articles (general education, not medical advice). Have a clinician review them
/// before relying on them.
const _articles = <({String title, String body})>[
  (
    title: 'The four phases of the cycle',
    body: 'The cycle is often described in four phases. Menstrual: bleeding. Follicular: the body prepares an egg. Ovulation: an egg is released. '
        'Luteal: the time before the next period. Length and timing differ between people and from cycle to cycle, so an app can only estimate.',
  ),
  (
    title: 'What is PMS?',
    body: 'Premenstrual syndrome (PMS) describes physical or emotional changes some people notice in the days before a period, such as tiredness, bloating, '
        'breast tenderness or mood changes. Many people have mild symptoms, some have none, and a few have symptoms that interfere with daily life. '
        'If symptoms are severe or disruptive, a healthcare professional can help.',
  ),
  (
    title: 'Cramps and comfort',
    body: 'Period cramps are common. Heat, rest and gentle movement help some people. Over-the-counter options exist, but what is suitable depends on the person, '
        'so ask a pharmacist or doctor. Seek care for pain that is severe, new, getting worse, or comes with fainting, fever or very heavy bleeding.',
  ),
  (
    title: 'Common myths',
    body: 'Myth: every cycle is 28 days. Reality: many healthy cycles are shorter or longer, and they vary. '
        'Myth: you cannot get pregnant during your period. Reality: it is less likely but not impossible, so cycle estimates are not contraception. '
        'Myth: everyone gets mood swings. Reality: experiences vary widely.',
  ),
  (
    title: 'How to support a partner',
    body: 'Ask what would help instead of guessing. Some people want company, some want practical help, some want space. Respect what she chooses to share, '
        'avoid assumptions about her mood, and follow through on small things you offer.',
  ),
  (
    title: 'When to see a doctor',
    body: 'Get medical advice for very heavy bleeding (soaking through a pad or tampon every hour or two), bleeding that lasts much longer than usual, '
        'severe or worsening pain, fainting, a missed period when you are not expecting it, or cycles that change suddenly. '
        'This app cannot diagnose anything.',
  ),
];

class EducationScreen extends StatelessWidget {
  const EducationScreen({super.key});

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
        Text('Learn', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SectionTitle('Articles'),
        for (final a in _articles)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SoftCard(
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                children: [
                  Align(alignment: Alignment.centerLeft, child: Text(a.body)),
                  const SizedBox(height: 8),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('General education, Dec 2026. Not reviewed by a clinician.', style: TextStyle(fontSize: 11, color: Pc.mist)),
                  ),
                ],
              ),
            ),
          ),
        const Disclaimer('Educational content is not a substitute for professional medical advice.'),
      ]);
}
