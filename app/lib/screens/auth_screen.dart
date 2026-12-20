import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/backend.dart';
import '../widgets/common.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _signUp = false;
  bool _busy = false;
  bool _ageOk = false;
  bool _show = false;
  String? _error;

  Future<void> _submit() async {
    if (_signUp && !_ageOk) {
      toast(context, 'Please confirm you meet the age requirement.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_signUp) {
        await Backend.instance.signUp(_email.text.trim(), _pass.text);
      } else {
        await Backend.instance.signIn(_email.text.trim(), _pass.text);
      }
    } on FirebaseAuthException catch (e) {
      _error = switch (e.code) {
        'invalid-credential' || 'wrong-password' || 'user-not-found' =>
          'Email or password not recognised. Check for typos (tap the eye to see the password). If you never finished creating this account, tap "Create an account". [${e.code}]',
        'email-already-in-use' => 'That email already has an account. Use Sign in instead. [${e.code}]',
        'network-request-failed' => 'No internet connection. [${e.code}]',
        'operation-not-allowed' => 'Email/Password sign-in is not turned on in the Firebase console. [${e.code}]',
        _ => '${e.message ?? 'Sign-in failed'} [${e.code}]',
      };
    } catch (e) {
      _error = 'Something went wrong: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(28), children: [
            const SizedBox(height: 40),
            ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Image.asset('assets/logo_emblem.png', width: 96, height: 96, fit: BoxFit.cover),
            ),
            const SizedBox(height: 16),
            Text('Period Care', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('Care that is shared by choice. You control what your partner sees.'),
            const SizedBox(height: 32),
            TextField(controller: _email, keyboardType: TextInputType.emailAddress, autocorrect: false, enableSuggestions: false, textCapitalization: TextCapitalization.none, decoration: const InputDecoration(hintText: 'Email')),
            const SizedBox(height: 12),
            TextField(
              controller: _pass,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                hintText: 'Password (8+ characters)',
                suffixIcon: IconButton(icon: Icon(_show ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _show = !_show)),
              ),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: SelectableText(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            if (_signUp)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _ageOk,
                onChanged: (v) => setState(() => _ageOk = v ?? false),
                title: const Text('I am 18 or older (or the age of majority where I live) and agree to the Terms and Privacy Policy.',
                    style: TextStyle(fontSize: 13)),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_signUp ? 'Create account' : 'Sign in')),
            TextButton(
              onPressed: () => setState(() => _signUp = !_signUp),
              child: Text(_signUp ? 'I already have an account' : 'New here? Create an account'),
            ),
            if (!_signUp)
              TextButton(
                onPressed: () => runGuarded(context, () => Backend.instance.resetPassword(_email.text.trim()), ok: 'If that email exists, a reset link is on its way.'),
                child: const Text('Forgot password?'),
              ),
          ]),
        ),
      );
}
