import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/app_lock.dart';
import '../services/backend.dart';
import '../widgets/common.dart';

/// Wraps the app: asks for the PIN on start and after 30+ seconds in the background (only if a PIN is set).
class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool _locked = false;
  bool _ready = false;
  DateTime? _pausedAt;
  final _pin = TextEditingController();
  String? _err;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLock.hasPin().then((h) {
      if (mounted) setState(() {
        _locked = h;
        _ready = true;
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pin.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) async {
    if (s == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (s == AppLifecycleState.resumed && _pausedAt != null) {
      final away = DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      if (away.inSeconds >= 30 && await AppLock.hasPin() && mounted) setState(() => _locked = true);
    }
  }

  Future<void> _try() async {
    if (await AppLock.check(_pin.text)) {
      _pin.clear();
      setState(() {
        _locked = false;
        _err = null;
      });
    } else {
      setState(() => _err = 'Wrong PIN. Try again.');
      _pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const Scaffold(body: SizedBox.shrink());
    if (!_locked) return widget.child;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.lock_outline, size: 48, color: Pc.rose),
              const SizedBox(height: 16),
              Text('Enter your PIN', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 20),
              TextField(
                controller: _pin,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 6,
                style: const TextStyle(fontSize: 24, letterSpacing: 8),
                onSubmitted: (_) => _try(),
                decoration: const InputDecoration(counterText: ''),
              ),
              if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 16),
              FilledButton(onPressed: _try, child: const Text('Unlock')),
              TextButton(
                onPressed: () async {
                  await AppLock.clear();
                  await Backend.instance.signOut();
                  if (mounted) setState(() => _locked = false);
                },
                child: const Text('Forgot PIN? Sign out and remove the lock'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Settings dialog to set or remove the PIN.
Future<void> editAppLock(BuildContext context) async {
  final has = await AppLock.hasPin();
  if (!context.mounted) return;
  final ctl = TextEditingController();
  await showDialog(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(has ? 'App lock is on' : 'Set an app PIN'),
      content: TextField(
        controller: ctl,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 6,
        decoration: InputDecoration(hintText: has ? 'New PIN (4 to 6 digits)' : '4 to 6 digits'),
      ),
      actions: [
        if (has)
          TextButton(
            onPressed: () async {
              await AppLock.clear();
              if (c.mounted) Navigator.pop(c);
              if (context.mounted) toast(context, 'App lock removed');
            },
            child: const Text('Remove lock'),
          ),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          onPressed: () async {
            if (!RegExp(r'^\d{4,6}$').hasMatch(ctl.text)) return;
            await AppLock.setPin(ctl.text);
            if (c.mounted) Navigator.pop(c);
            if (context.mounted) toast(context, 'App lock saved');
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}
