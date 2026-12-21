import 'package:flutter/material.dart';

import '../core/theme.dart';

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
          child: Padding(
            padding: padding,
            // A custom (light) card colour needs dark text, also in dark mode.
            child: color == null ? child : DefaultTextStyle.merge(style: const TextStyle(color: Color(0xFF3A2A2A)), child: child),
          ),
        ),
      );
}

/// Gradient summary card used at the top of the main screens.
class HeroCard extends StatelessWidget {
  final Widget child;
  const HeroCard({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark ? const [Color(0xFF8A3E5C), Color(0xFF4A2338)] : const [Color(0xFFE5809A), Color(0xFFF2AE92)],
        ),
        boxShadow: [BoxShadow(color: Pc.rose.withOpacity(0.28), blurRadius: 26, offset: const Offset(0, 12))],
      ),
      child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: child),
    );
  }
}

String greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good morning' : h < 17 ? 'Good afternoon' : 'Good evening';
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
  if (m != null) return m.group(1)!;
  final t = s.length > 140 ? s.substring(0, 140) : s;
  return 'Something went wrong: $t';
}

/// Personal build: every feature is unlocked, so this simply shows [child].
/// (Kept so the screens do not need to change if you ever add tiers.)
class PremiumGate extends StatelessWidget {
  final String feature;
  final Widget child;
  const PremiumGate({super.key, required this.feature, required this.child});
  @override
  Widget build(BuildContext context) => child;
}
