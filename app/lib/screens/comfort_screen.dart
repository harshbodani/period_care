import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/backend.dart';
import '../services/providers.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'sharing_screen.dart' show kComfortFields;

/// Tracker's comfort profile. Each field has its own share switch (field-level sharing).
class ComfortScreen extends ConsumerStatefulWidget {
  const ComfortScreen({super.key});
  @override
  ConsumerState<ComfortScreen> createState() => _ComfortScreenState();
}

class _ComfortScreenState extends ConsumerState<ComfortScreen> {
  final _ctl = <String, TextEditingController>{};
  bool _hydrated = false;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(comfortProvider).valueOrNull;
    final cid = ref.watch(coupleIdProvider);
    final consent = ref.watch(myConsentProvider).valueOrNull ?? const Consent();
    if (data != null && !_hydrated) {
      _hydrated = true;
      for (final k in kComfortFields.keys) {
        _ctl[k] = TextEditingController(text: (data[k] ?? '') as String);
      }
    }
    for (final k in kComfortFields.keys) {
      _ctl.putIfAbsent(k, () => TextEditingController());
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Comfort profile')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Disclaimer('Tell your partner what helps, in your words. Each item has its own switch, and nothing is shared unless it is on. '
            'This is not medical advice.'),
        for (final e in kComfortFields.entries) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text(e.value, style: const TextStyle(fontWeight: FontWeight.w600))),
            if (cid != null && consent.on('sharePreferences'))
              Switch(
                value: consent.preferenceFields.contains(e.key),
                onChanged: (on) => runGuarded(
                  context,
                  () => Backend.instance.saveConsent(
                    cid,
                    consent.copyWith(preferenceFields: on ? [...consent.preferenceFields, e.key] : consent.preferenceFields.where((x) => x != e.key).toList()),
                  ),
                ),
              ),
          ]),
          TextField(controller: _ctl[e.key], maxLines: e.key == 'note' ? 3 : 1),
        ],
        if (cid != null && !consent.on('sharePreferences'))
          const Disclaimer('Turn on "My comfort preferences" in Partner settings to choose which of these your partner can see.'),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => runGuarded(
            context,
            () => Backend.instance.saveComfort({for (final e in _ctl.entries) if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim()}),
            ok: 'Saved',
          ),
          child: const Text('Save'),
        ),
      ]),
    );
  }
}
