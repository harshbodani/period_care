import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/backend.dart';
import '../widgets/common.dart';

/// Picks the account's experience. Roles are about whose data it is, not gender:
/// the "tracker" owns cycle data; the "supporter" sees only what the tracker shares.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _name = TextEditingController();
  String _role = 'tracker';
  String _mode = 'paired';
  bool _busy = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Welcome')),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          TextField(controller: _name, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Your name')),
          const SectionTitle('I want to…'),
          _choice('tracker', 'Track my own cycle', 'You own your health data and choose what to share.', Icons.favorite_outline),
          const SizedBox(height: 10),
          _choice('supporter', 'Support my partner', 'See only what your partner chooses to share with you.', Icons.volunteer_activism_outlined),
          if (_role == 'supporter') ...[
            const SectionTitle('How will you connect?'),
            RadioListTile<String>(
              value: 'paired',
              groupValue: _mode,
              onChanged: (v) => setState(() => _mode = v!),
              title: const Text('Paired: my partner also uses the app'),
              subtitle: const Text('Live, consent-based updates.'),
            ),
            RadioListTile<String>(
              value: 'solo',
              groupValue: _mode,
              onChanged: (v) => setState(() => _mode = v!),
              title: const Text('Solo: she does not use the app'),
              subtitle: const Text('You enter her last period date and typical cycle length yourself. This is shown as manually entered, not live or verified.'),
            ),
          ],
          const SizedBox(height: 28),
          FilledButton(
            onPressed: _busy || _name.text.trim().isEmpty
                ? null
                : () async {
                    setState(() => _busy = true);
                    await runGuarded(context, () => Backend.instance.createProfile(name: _name.text.trim(), role: _role, mode: _role == 'tracker' ? 'paired' : _mode));
                    if (mounted) setState(() => _busy = false);
                  },
            child: const Text('Continue'),
          ),
        ]),
      );

  Widget _choice(String value, String title, String sub, IconData icon) {
    final sel = _role == value;
    return SoftCard(
      color: sel ? Pc.blush : null,
      onTap: () => setState(() => _role = value),
      child: Row(children: [
        Icon(icon, color: sel ? Pc.roseDeep : Pc.mist),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(fontSize: 13)),
        ])),
        if (sel) const Icon(Icons.check_circle, color: Pc.rose),
      ]),
    );
  }
}
