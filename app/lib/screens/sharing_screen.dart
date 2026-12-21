import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../widgets/common.dart';

/// Connection + consent. Tracker: choose exactly what is shared. Supporter: manage the connection.
class SharingScreen extends ConsumerWidget {
  const SharingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).valueOrNull;
    if (profile == null) return const SizedBox.shrink();
    final coupleId = ref.watch(coupleIdProvider);
    final connected = coupleId != null;
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text(profile.isTracker ? 'Partner and sharing' : 'Connection',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      if (!connected) const _ConnectCard() else ...[
        const SoftCard(
          color: Pc.blush,
          child: Row(children: [
            Icon(Icons.link, color: Pc.roseDeep),
            SizedBox(width: 12),
            Expanded(child: Text('Connected. Nothing is shared until its owner turns it on.')),
          ]),
        ),
        if (profile.isTracker) ...[
          const SizedBox(height: 8),
          SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ref.watch(syncStatusProvider) ?? 'Partner view: not updated yet in this session.', style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => ref.read(syncRequestProvider.notifier).state++,
                icon: const Icon(Icons.sync),
                label: const Text('Sync now'),
              ),
            ]),
          ),
          _ConsentEditor(coupleId: coupleId),
        ],
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => _confirmDisconnect(context),
          icon: const Icon(Icons.link_off),
          label: const Text('Disconnect'),
        ),
        const Disclaimer('Disconnecting immediately removes everything your partner could see and cancels shared reminders on both devices.'),
      ],
    ]);
  }

  Future<void> _confirmDisconnect(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Disconnect from your partner?'),
        content: const Text('Shared data, checklists and messages will be removed and shared reminders cancelled. Your own logs stay with you.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Disconnect')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await runGuarded(context, Backend.instance.disconnect, ok: 'Disconnected');
    }
  }
}

class _ConnectCard extends StatefulWidget {
  const _ConnectCard();
  @override
  State<_ConnectCard> createState() => _ConnectCardState();
}

class _ConnectCardState extends State<_ConnectCard> {
  Map<String, dynamic>? _invite;
  final _code = TextEditingController();
  bool _scan = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Invite your partner', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            const Text('Create a one-time code. It expires in 15 minutes and your partner must accept it.'),
            const SizedBox(height: 12),
            if (_invite == null)
              FilledButton(
                onPressed: () => runGuarded(context, () async {
                  final r = await Backend.instance.createInvite();
                  setState(() => _invite = r);
                }),
                child: const Text('Create invitation'),
              )
            else ...[
              Center(child: Text(_invite!['code'] as String, style: const TextStyle(fontSize: 40, letterSpacing: 8, fontWeight: FontWeight.w700))),
              const SizedBox(height: 8),
              Center(child: QrImageView(data: _invite!['link'] as String, size: 160)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Share.share('Join me on Period Care: ${_invite!['link']} (code ${_invite!['code']}, expires in 15 minutes)'),
                icon: const Icon(Icons.ios_share),
                label: const Text('Share invitation link'),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('I have a code', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            TextField(controller: _code, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(hintText: '6-digit code', counterText: '')),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () => runGuarded(context, () => Backend.instance.acceptInvite(_code.text.trim()), ok: 'Connected'),
              child: const Text('Connect'),
            ),
            TextButton.icon(onPressed: () => setState(() => _scan = !_scan), icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan QR code')),
            if (_scan)
              SizedBox(
                height: 220,
                child: MobileScanner(onDetect: (cap) {
                  final raw = cap.barcodes.firstOrNull?.rawValue;
                  final code = raw == null ? null : Uri.tryParse(raw)?.queryParameters['code'];
                  if (code != null) {
                    setState(() => _scan = false);
                    runGuarded(context, () => Backend.instance.acceptInvite(code), ok: 'Connected');
                  }
                }),
              ),
          ]),
        ),
      ]);
}

class _ConsentEditor extends ConsumerWidget {
  final String coupleId;
  const _ConsentEditor({required this.coupleId});

  Future<void> _save(BuildContext c, Consent n) => runGuarded(c, () => Backend.instance.saveConsent(coupleId, n));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(myConsentProvider).valueOrNull ?? const Consent();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionTitle('What your partner can see'),
      SoftCard(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        child: Column(children: [
          for (final e in Consent.flagKeys.entries)
            SwitchListTile(
              title: Text(e.value, style: const TextStyle(fontSize: 14)),
              value: c.on(e.key),
              onChanged: (v) => _save(context, c.copyWith(flags: {...c.flags, e.key: v})),
            ),
        ]),
      ),
      if (c.on('shareSymptoms')) ...[
        const SectionTitle('Which symptom categories?'),
        Wrap(spacing: 8, children: [
          for (final cat in [...kSymptomCatalog.keys])
            FilterChip(
              label: Text(cat),
              selected: c.symptomCategories.contains(cat),
              onSelected: (on) => _save(
                  context,
                  c.copyWith(
                      symptomCategories: on ? [...c.symptomCategories, cat] : c.symptomCategories.where((x) => x != cat).toList())),
            ),
        ]),
      ],
      if (c.on('sharePreferences')) ...[
        const SectionTitle('Which preferences?'),
        Wrap(spacing: 8, children: [
          for (final f in kComfortFields.keys)
            FilterChip(
              label: Text(kComfortFields[f]!),
              selected: c.preferenceFields.contains(f),
              onSelected: (on) => _save(
                  context, c.copyWith(preferenceFields: on ? [...c.preferenceFields, f] : c.preferenceFields.where((x) => x != f).toList())),
            ),
        ]),
      ],
      const SectionTitle('Preview'),
      const Disclaimer('Your partner only ever receives the fields switched on above, labelled as estimates where relevant. '
          'Journal entries and anything you leave off are never shared. Turn a switch off and it disappears from their view and their reminders right away.'),
    ]);
  }
}

/// Comfort profile fields (also used by the comfort editor and dashboard).
const kComfortFields = <String, String>{
  'snacks': 'Favourite snacks',
  'chocolates': 'Chocolates',
  'drinks': 'Drinks',
  'heating': 'Heating pad / comfort approach',
  'products': 'Preferred products and brands',
  'movie': 'Comfort movie or show',
  'support': 'Support style',
  'dislikes': 'Things I dislike',
  'checkin': 'Check-in preference',
  'note': 'Note for my partner',
};
