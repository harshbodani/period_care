import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import 'core/theme.dart';
import 'screens/auth_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/shell.dart';
import 'services/backend.dart';
import 'services/providers.dart';

// Set at build time:  flutter run --dart-define=RC_ANDROID_KEY=... --dart-define=RC_IOS_KEY=...
const _rcAndroid = String.fromEnvironment('RC_ANDROID_KEY');
const _rcIos = String.fromEnvironment('RC_IOS_KEY');

@pragma('vm:entry-point')
Future<void> _bgHandler(RemoteMessage m) async {
  await Firebase.initializeApp(); // notification payloads are already discreet; nothing to process
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(); // uses google-services.json / GoogleService-Info.plist (see README)
  FirebaseMessaging.onBackgroundMessage(_bgHandler);
  runApp(const ProviderScope(child: PeriodCareApp()));
}

class PeriodCareApp extends StatelessWidget {
  const PeriodCareApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Period Care',
        debugShowCheckedModeBanner: false,
        theme: Pc.light(),
        darkTheme: Pc.dark(),
        home: const _Gate(),
      );
}

class _Gate extends ConsumerStatefulWidget {
  const _Gate();
  @override
  ConsumerState<_Gate> createState() => _GateState();
}

class _GateState extends ConsumerState<_Gate> {
  String? _rcUser;

  Future<void> _configureBilling(String uid) async {
    if (_rcUser == uid) return;
    final key = Theme.of(context).platform == TargetPlatform.iOS ? _rcIos : _rcAndroid;
    if (key.isEmpty) return;
    try {
      if (_rcUser == null) await Purchases.configure(PurchasesConfiguration(key)..appUserID = uid);
      else await Purchases.logIn(uid);
      _rcUser = uid;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    return auth.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Could not start: $e'))),
      data: (user) {
        if (user == null) return const AuthScreen();
        _configureBilling(user.uid);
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
