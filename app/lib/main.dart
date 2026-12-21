import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'screens/auth_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/shell.dart';
import 'services/backend.dart';
import 'services/notification_service.dart';
import 'services/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(); // reads google-services.json (see README)
  } catch (e) {
    runApp(_StartupError('Firebase could not start.\n\n$e'));
    return;
  }
  try {
    await NotificationService.init();
  } catch (_) {
    // Reminders are optional: the app still works without them.
  }
  runApp(const ProviderScope(child: PeriodCareApp()));
}

class _StartupError extends StatelessWidget {
  final String message;
  const _StartupError(this.message);
  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(body: SafeArea(child: Padding(padding: const EdgeInsets.all(20), child: SelectableText(message)))),
      );
}

class PeriodCareApp extends StatelessWidget {
  const PeriodCareApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Period Care',
        debugShowCheckedModeBanner: false,
        theme: Pc.light(),
        darkTheme: Pc.dark(),
        home: const LockGate(child: _Gate()),
      );
}

class _Gate extends ConsumerWidget {
  const _Gate();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    return auth.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Could not start: $e'))),
      data: (user) {
        if (user == null) return const AuthScreen();
        final profile = ref.watch(profileProvider);
        return profile.when(
          loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => Scaffold(body: Center(child: Text('Could not load profile: $e'))),
          data: (p) {
            if (p == null) return const OnboardingScreen();
            Backend.instance.syncTimeZone().catchError((_) {});
            return Shell(profile: p);
          },
        );
      },
    );
  }
}
