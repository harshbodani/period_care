import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens Blinkit / Zomato (their app if installed, otherwise the website) so you can check out and pay there.
/// There is no public ordering or payment API for personal apps, so the app never places or pays for an order itself.
Future<void> openStore(BuildContext context, String store, String query) async {
  final uri = store == 'blinkit'
      ? Uri.https('blinkit.com', '/s/', {'q': query})
      : Uri.https('www.zomato.com', '/');
  if (store != 'blinkit') {
    // Zomato cannot be pre-searched from outside, so put the item on the clipboard to paste into its search box.
    await Clipboard.setData(ClipboardData(text: query));
  }
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the app or website.')));
  } else if (store != 'blinkit' && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Copied "$query". Paste it into Zomato search.')));
  }
}

class OrderButtons extends StatelessWidget {
  final String query;
  const OrderButtons(this.query, {super.key});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: [
        ActionChip(
          avatar: const Icon(Icons.bolt, size: 16),
          label: const Text('Blinkit'),
          visualDensity: VisualDensity.compact,
          onPressed: () => openStore(context, 'blinkit', query),
        ),
        ActionChip(
          avatar: const Icon(Icons.restaurant, size: 16),
          label: const Text('Zomato'),
          visualDensity: VisualDensity.compact,
          onPressed: () => openStore(context, 'zomato', query),
        ),
      ]);
}
