import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../core/cycle_engine.dart';
import '../models/models.dart';

/// All Firebase access in one place. Private data only ever goes to users/{uid}/**.
/// Partner-visible data is read from the server-built projection, never from her logs.
class Backend {
  Backend._();
  static final instance = Backend._();

  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;
  final _fn = FirebaseFunctions.instanceFor(region: 'asia-south1');

  String get uid => _auth.currentUser!.uid;
  DocumentReference<Map<String, dynamic>> get _me => _db.doc('users/$uid');

  // ------------------------------------------------------------- auth
  Future<void> signUp(String email, String password) =>
      _auth.createUserWithEmailAndPassword(email: email, password: password);
  Future<void> signIn(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email, password: password);
  Future<void> resetPassword(String email) => _auth.sendPasswordResetEmail(email: email);

  Future<void> signInWithGoogle() async {
    final g = await GoogleSignIn().signIn();
    if (g == null) return;
    final a = await g.authentication;
    await _auth.signInWithCredential(GoogleAuthProvider.credential(accessToken: a.accessToken, idToken: a.idToken));
  }

  Future<void> signInWithApple() async {
    final c = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName]);
    final o = OAuthProvider('apple.com').credential(idToken: c.identityToken, accessToken: c.authorizationCode);
    await _auth.signInWithCredential(o);
  }

  Future<void> signOut() async {
    await _removeThisDevice();
    await _auth.signOut();
  }

  // ---------------------------------------------------------- profile
  Future<void> createProfile({required String name, required String role, required String mode}) async {
    final tz = await FlutterTimezone.getLocalTimezone();
    await _me.set({
      'displayName': name,
      'role': role,
      'mode': mode,
      'tz': tz,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await registerDevice();
  }

  Future<void> updateProfile(Map<String, dynamic> data) => _me.update(data);

  /// Keep the stored time zone current (travel / DST region changes) so reminders stay correct.
  Future<void> syncTimeZone() async {
    final tz = await FlutterTimezone.getLocalTimezone();
    await _me.update({'tz': tz});
  }

  // ----------------------------------------------------------- devices
  Future<void> registerDevice() async {
    final m = FirebaseMessaging.instance;
    await m.requestPermission();
    final t = await m.getToken();
    if (t != null) await _saveToken(t);
    m.onTokenRefresh.listen(_saveToken);
  }

  Future<void> _saveToken(String t) => _me.collection('devices').doc(t).set({
        'platform': Platform.isIOS ? 'ios' : 'android',
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> _removeThisDevice() async {
    try {
      final t = await FirebaseMessaging.instance.getToken();
      if (t != null) await _me.collection('devices').doc(t).delete();
    } catch (_) {}
  }

  // ------------------------------------------------------- period logs
  CollectionReference<Map<String, dynamic>> get _periods => _me.collection('periods');

  Future<void> startPeriod(String date, {String flow = 'medium'}) =>
      _periods.add(PeriodEntry(id: '', start: date, flow: flow).toMap());
  Future<void> endPeriod(String id, String date) => _periods.doc(id).update({'end': date, 'updatedAt': FieldValue.serverTimestamp()});
  Future<void> savePeriod(PeriodEntry p) =>
      p.id.isEmpty ? _periods.add(p.toMap()) : _periods.doc(p.id).set(p.toMap());
  Future<void> deletePeriod(String id) => _periods.doc(id).delete();

  /// "Started earlier / later": the owner confirms the corrected date; server recalculates alerts.
  Future<void> adjustPeriodStart(PeriodEntry p, int delta) =>
      _periods.doc(p.id).update({'start': CycleEngine.adjustStart(p.start, delta), 'updatedAt': FieldValue.serverTimestamp()});

  Future<void> saveDailyLog(DailyLog l) => _me.collection('dailyLogs').doc(l.date).set(l.toMap());

  // ---------------------------------------------------------- comfort
  Future<void> saveComfort(Map<String, dynamic> fields) =>
      _me.collection('comfort').doc('profile').set({'fields': fields, 'updatedAt': FieldValue.serverTimestamp()});

  // ------------------------------------------------ solo (manual) mode
  Future<void> saveSoloCycle(String lastStart, int avgCycle) => _me.collection('soloCycle').doc('current').set({
        'lastStart': lastStart,
        'avgCycle': avgCycle,
        'source': 'manual_by_partner',
        'updatedAt': FieldValue.serverTimestamp(),
      });

  // ------------------------------------------------------ settings
  Future<void> saveNotificationPrefs(NotificationPrefs p, String tz) =>
      _me.collection('settings').doc('notifications').set(p.toMap(tz));

  // ----------------------------------------------------------- couple
  Future<Map<String, dynamic>> createInvite() async =>
      Map<String, dynamic>.from((await _fn.httpsCallable('createInvite').call()).data as Map);
  Future<void> acceptInvite(String code) => _fn.httpsCallable('acceptInvite').call({'code': code});
  Future<void> disconnect() => _fn.httpsCallable('disconnect').call();

  Future<void> saveConsent(String coupleId, Consent c) => _db.doc('couples/$coupleId/consent/$uid').set(c.toMap());

  Future<void> addTask(String coupleId, String title, String owner, {bool done = false}) =>
      _db.collection('couples/$coupleId/tasks').add({
        'title': title, 'owner': owner, 'done': done, 'createdBy': uid, 'at': FieldValue.serverTimestamp(),
      });
  Future<void> toggleTask(String coupleId, String id, bool done) =>
      _db.doc('couples/$coupleId/tasks/$id').update({'done': done});
  Future<void> deleteTask(String coupleId, String id) => _db.doc('couples/$coupleId/tasks/$id').delete();

  Future<void> addShopItem(String coupleId, String name, {String? brand, bool approved = true}) =>
      _db.collection('couples/$coupleId/shopping').add({
        'name': name, 'brand': brand, 'status': 'needed', 'approved': approved,
        'createdBy': uid, 'at': FieldValue.serverTimestamp(),
      });
  Future<void> setShopStatus(String coupleId, String id, String status) =>
      _db.doc('couples/$coupleId/shopping/$id').update({'status': status});
  Future<void> approveShopItem(String coupleId, String id, bool ok) =>
      ok ? _db.doc('couples/$coupleId/shopping/$id').update({'approved': true}) : _db.doc('couples/$coupleId/shopping/$id').delete();

  Future<void> sendMessage(String coupleId, String text) => _db.collection('couples/$coupleId/messages').add({
        'from': uid, 'text': text, 'at': FieldValue.serverTimestamp(),
      });

  Future<void> markAlertRead(String id) => _db.doc('alerts/$id').update({'readAt': FieldValue.serverTimestamp()});

  // -------------------------------------------------- account / data
  Future<Map<String, dynamic>> exportMyData() async =>
      Map<String, dynamic>.from((await _fn.httpsCallable('exportMyData').call()).data as Map);
  Future<void> deleteAccount() => _fn.httpsCallable('deleteMyAccount').call();

  Future<Map<String, dynamic>> askAssistant(String q) async =>
      Map<String, dynamic>.from((await _fn.httpsCallable('askAssistant').call({'question': q})).data as Map);
}
