import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../core/theme.dart';
import '../services/providers.dart';

class SoftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;
  const SoftCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.color, this.onTap});
  @override
  Widget build(BuildContext context) => Card(
        color: color,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Every prediction carries this label. Predictions can be wrong.
class EstimateBadge extends StatelessWidget {
  final String? confidence;
  const EstimateBadge({super.key, this.confidence});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Estimates are based on recorded history and can be inaccurate, especially with irregular cycles.',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: Pc.blush, borderRadius: BorderRadius.circular(12)),
          child: Text(confidence == null ? 'Estimate' : 'Estimate · $confidence confidence',
              style: const TextStyle(fontSize: 11, color: Pc.roseDeep, fontWeight: FontWeight.w600)),
        ),
      );
}

class Disclaimer extends StatelessWidget {
  final String text;
  const Disclaimer(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(8),
        child: Text(text, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withOpacity(0.6))),
      );
}

const kCycleDisclaimer =
    'Cycle and fertile-window estimates are not contraception, a pregnancy test or a medical diagnosis. '
    'If something worries you, talk to a healthcare professional.';

void toast(BuildContext c, String msg) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));

Future<void> runGuarded(BuildContext c, Future<void> Function() fn, {String? ok}) async {
  try {
    await fn();
    if (ok != null && c.mounted) toast(c, ok);
  } catch (e) {
    if (c.mounted) toast(c, _friendly(e));
  }
}

String _friendly(Object e) {
  final s = e.toString();
  final m = RegExp(r'\] (.+)$').firstMatch(s);
  return m?.group(1) ?? 'Something went wrong. Please try again.';
}

/// Shows [child] to premium users, otherwise a gentle upgrade card.
/// Never wrap essentials (tracking, consent, disconnect, delete) in this.
class PremiumGate extends ConsumerWidget {
  final String feature;
  final Widget child;
  const PremiumGate({super.key, required this.feature, required this.child});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final premium = ref.watch(isPremiumProvider).valueOrNull ?? false;
    if (premium) return child;
    return SoftCard(
      color: Pc.blush,
      onTap: () => showPaywall(context),
      child: Row(children: [
        const Icon(Icons.lock_outline, color: Pc.roseDeep),
        const SizedBox(width: 12),
        Expanded(
          child: Text('${Entitlements.gated[feature] ?? 'This feature'} is part of Premium. Tap to see plans.',
              style: const TextStyle(color: Pc.plum)),
        ),
      ]),
    );
  }
}

Future<void> showPaywall(BuildContext context) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _Paywall(),
  );
}

class _Paywall extends StatefulWidget {
  const _Paywall();
  @override
  State<_Paywall> createState() => _PaywallState();
}

class _PaywallState extends State<_Paywall> {
  Offerings? _offerings;
  String? _error;
  @override
  void initState() {
    super.initState();
    Purchases.getOfferings().then((o) => setState(() => _offerings = o)).catchError((_) => setState(() => _error = 'Plans are unavailable right now.'));
  }

  @override
  Widget build(BuildContext context) {
    final pkgs = _offerings?.current?.availablePackages ?? const <Package>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Period Care Premium', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Advanced trends, detailed reports, extended history, extra reminders, widgets and more AI help.'),
        const SizedBox(height: 8),
        const Text('Essential tracking, privacy and consent controls, disconnecting and deleting your data are always free.',
            style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        if (_error != null) Text(_error!),
        if (_offerings == null && _error == null) const Center(child: CircularProgressIndicator()),
        for (final p in pkgs)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FilledButton(
              onPressed: () async {
                try {
                  await Purchases.purchasePackage(p);
                  if (context.mounted) Navigator.pop(context);
                } catch (_) {}
              },
              child: Text('${p.storeProduct.title} · ${p.storeProduct.priceString}'),
            ),
          ),
        TextButton(
          onPressed: () async {
            try {
              await Purchases.restorePurchases();
            } catch (_) {}
          },
          child: const Text('Restore purchases'),
        ),
      ]),
    );
  }
}
