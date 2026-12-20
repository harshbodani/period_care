import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/cycle_engine.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../widgets/common.dart';

const _moods = ['Happy', 'Calm', 'Irritable', 'Anxious', 'Sad', 'Stressed'];
const _appetiteOptions = ['Normal', 'Increased', 'Decreased', 'Cravings'];

class LogScreen extends ConsumerStatefulWidget {
  final String date;
  const LogScreen({super.key, required this.date});
  @override
  ConsumerState<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends ConsumerState<LogScreen> {
  DailyLog? _log;
  late List<SymptomEntry> _symptoms;
  String? _mood, _appetite, _flow;
  double _sleep = 7;
  int _quality = 3;
  bool _sleepSet = false;
  final _note = TextEditingController();
  final _journal = TextEditingController();
  bool _loaded = false;

  void _hydrate(DailyLog l) {
    if (_loaded) return;
    _loaded = true;
    _symptoms = [...l.symptoms];
    _mood = l.mood;
    _appetite = l.appetite;
    _flow = l.flow;
    if (l.sleepHours != null) {
      _sleep = l.sleepHours!;
      _quality = l.sleepQuality ?? 3;
      _sleepSet = true;
    }
    _note.text = l.note;
    _journal.text = l.journal;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(dailyLogProvider(widget.date));
    return Scaffold(
      appBar: AppBar(title: Text(DateFormat.MMMEd().format(parseDate(widget.date)))),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (l) {
          _hydrate(l);
          return ListView(padding: const EdgeInsets.all(20), children: [
            const Disclaimer('Only you can see this log. Your partner sees nothing unless you choose to share a category in Partner settings.'),
            const SectionTitle('Flow'),
            Wrap(spacing: 8, children: [
              for (final f in ['none', 'spotting', 'light', 'medium', 'heavy'])
                ChoiceChip(label: Text(f), selected: (_flow ?? 'none') == f, onSelected: (_) => setState(() => _flow = f == 'none' ? null : f)),
            ]),
            const SectionTitle('Symptoms'),
            for (final cat in kSymptomCatalog.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(cat.key[0].toUpperCase() + cat.key.substring(1), style: const TextStyle(fontWeight: FontWeight.w600, color: Pc.mist)),
              ),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final s in cat.value)
                  FilterChip(
                    label: Text(s),
                    selected: _symptoms.any((e) => e.type == s),
                    onSelected: (on) => setState(() {
                      if (on) {
                        _symptoms.add(SymptomEntry(cat.key, s, 5));
                      } else {
                        _symptoms.removeWhere((e) => e.type == s);
                      }
                    }),
                  ),
              ]),
            ],
            if (_symptoms.isNotEmpty) ...[
              const SectionTitle('Intensity (1 to 10)'),
              for (var i = 0; i < _symptoms.length; i++)
                Row(children: [
                  SizedBox(width: 120, child: Text(_symptoms[i].type)),
                  Expanded(
                    child: Slider(
                      min: 1, max: 10, divisions: 9, value: _symptoms[i].intensity.toDouble(), label: '${_symptoms[i].intensity}',
                      onChanged: (v) => setState(() => _symptoms[i] = SymptomEntry(_symptoms[i].category, _symptoms[i].type, v.round())),
                    ),
                  ),
                ]),
              if (_symptoms.any((s) => s.type == 'Cramps' && s.intensity >= 8))
                const SoftCard(
                  color: Pc.blush,
                  child: Text('Severe pain is worth discussing with a healthcare professional. If it is sudden, unbearable, or comes with fainting, '
                      'heavy bleeding or fever, seek urgent care.'),
                ),
            ],
            const SectionTitle('Mood'),
            Wrap(spacing: 8, children: [
              for (final m in _moods) ChoiceChip(label: Text(m), selected: _mood == m, onSelected: (on) => setState(() => _mood = on ? m : null)),
            ]),
            const SectionTitle('Sleep'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_sleepSet ? '${_sleep.toStringAsFixed(1)} hours' : 'Log sleep'),
              value: _sleepSet,
              onChanged: (v) => setState(() => _sleepSet = v),
            ),
            if (_sleepSet) ...[
              Slider(min: 0, max: 14, divisions: 28, value: _sleep, onChanged: (v) => setState(() => _sleep = v)),
              Wrap(spacing: 8, children: [
                for (var q = 1; q <= 5; q++) ChoiceChip(label: Text('Quality $q'), selected: _quality == q, onSelected: (_) => setState(() => _quality = q)),
              ]),
            ],
            const SectionTitle('Appetite'),
            Wrap(spacing: 8, children: [
              for (final a in _appetiteOptions) ChoiceChip(label: Text(a), selected: _appetite == a, onSelected: (on) => setState(() => _appetite = on ? a : null)),
            ]),
            const SectionTitle('Notes'),
            TextField(controller: _note, maxLines: 2, decoration: const InputDecoration(hintText: 'Daily note')),
            const SizedBox(height: 12),
            TextField(
              controller: _journal,
              maxLines: 5,
              decoration: const InputDecoration(hintText: 'Private mood journal. Never shared, never visible to your partner.', prefixIcon: Icon(Icons.lock_outline)),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                await runGuarded(
                  context,
                  () => Backend.instance.saveDailyLog(DailyLog(
                    date: widget.date,
                    symptoms: _symptoms,
                    mood: _mood,
                    sleepHours: _sleepSet ? _sleep : null,
                    sleepQuality: _sleepSet ? _quality : null,
                    appetite: _appetite,
                    flow: _flow,
                    note: _note.text.trim(),
                    journal: _journal.text.trim(),
                  )),
                  ok: 'Saved',
                );
                nav.pop();
              },
              child: const Text('Save'),
            ),
          ]);
        },
      ),
    );
  }
}
