import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import '../core/cycle_engine.dart';
import '../models/doodle.dart';
import '../models/models.dart';

/// User-facing error. toString matches the "[...] message" shape that runGuarded() shows to the user.
class AppError implements Exception {
  final String message;
  AppError(this.message);
  @override
  String toString() => '[app] $message';
}

/// All Firebase access (free Spark plan: Auth + Firestore only, no Cloud Functions).
/// Private data only ever goes to users/{uid}/**. The partner reads a projection that this app writes
/// and that Firestore rules restrict to the fields the owner has consented to.
class Backend {
  Backend._();
  static final instance = Backend._();

  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  String get uid => _auth.currentUser!.uid;
  DocumentReference<Map<String, dynamic>> get _me => _db.doc('users/$uid');

  // ------------------------------------------------------------- auth
  Future<void> signUp(String email, String password) =>
      _auth.createUserWithEmailAndPassword(email: email, password: password);
  Future<void> signIn(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email, password: password);
  Future<void> resetPassword(String email) => _auth.sendPasswordResetEmail(email: email);
  Future<void> signOut() => _auth.signOut();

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
  }

  /// Keep the stored time zone current (travel / DST region changes).
  Future<void> syncTimeZone() async {
    final tz = await FlutterTimezone.getLocalTimezone();
    await _me.update({'tz': tz});
  }

  // ------------------------------------------------------- period logs
  CollectionReference<Map<String, dynamic>> get _periods => _me.collection('periods');

  Future<void> startPeriod(String date, {String flow = 'medium'}) =>
      _periods.add(PeriodEntry(id: '', start: date, flow: flow).toMap());
  Future<void> endPeriod(String id, String date) =>
      _periods.doc(id).update({'end': date, 'updatedAt': FieldValue.serverTimestamp()});
  Future<void> savePeriod(PeriodEntry p) => p.id.isEmpty ? _periods.add(p.toMap()) : _periods.doc(p.id).set(p.toMap());
  Future<void> deletePeriod(String id) => _periods.doc(id).delete();

  /// "Started earlier / later": the owner confirms the corrected date; estimates and reminders re-plan.
  Future<void> adjustPeriodStart(PeriodEntry p, int delta) => _periods
      .doc(p.id)
      .update({'start': CycleEngine.adjustStart(p.start, delta), 'updatedAt': FieldValue.serverTimestamp()});

  Future<void> saveDailyLog(DailyLog l) => _me.collection('dailyLogs').doc(l.date).set(l.toMap());

  Future<void> saveComfort(Map<String, dynamic> fields) =>
      _me.collection('comfort').doc('profile').set({'fields': fields, 'updatedAt': FieldValue.serverTimestamp()});

  /// Solo mode: partner-entered estimate, always shown as manual.
  Future<void> saveSoloCycle(String lastStart, int avgCycle) => _me.collection('soloCycle').doc('current').set({
        'lastStart': lastStart,
        'avgCycle': avgCycle,
        'source': 'manual_by_partner',
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> saveNotificationPrefs(NotificationPrefs p, String tz) =>
      _me.collection('settings').doc('notifications').set(p.toMap(tz));

  // ----------------------------------------------------------- couple
  Future<CoupleInfo?> activeCouple() async {
    final s = await _db.collection('couples').where('members', arrayContains: uid).get();
    for (final d in s.docs) {
      if (d.data()['status'] == 'active') {
        final m = List<String>.from(d.data()['members']);
        return CoupleInfo(d.id, m.firstWhere((x) => x != uid, orElse: () => ''));
      }
    }
    return null;
  }

  static String _hash(String code) => sha256.convert(utf8.encode(code)).toString();

  /// One-time 6-digit code, valid 15 minutes. Stored as a hash; the other person must accept it.
  Future<Map<String, dynamic>> createInvite() async {
    if (await activeCouple() != null) throw AppError('You are already connected. Disconnect first.');
    final slot = _me.collection('settings').doc('invite');
    final old = (await slot.get()).data()?['hash'] as String?;
    if (old != null) {
      try {
        await _db.doc('invitations/$old').update({'status': 'revoked'});
      } catch (_) {}
    }
    final rnd = Random.secure();
    for (var i = 0; i < 20; i++) {
      final code = rnd.nextInt(1000000).toString().padLeft(6, '0');
      final h = _hash(code);
      final ref = _db.doc('invitations/$h');
      if ((await ref.get()).exists) continue;
      final expires = DateTime.now().add(const Duration(minutes: 15));
      await ref.set({
        'inviterUid': uid,
        'status': 'pending',
        'expiresAt': Timestamp.fromDate(expires),
        'createdAt': FieldValue.serverTimestamp(),
      });
      await slot.set({'hash': h});
      return {'code': code, 'link': 'periodcare://pair?code=$code', 'expiresAtMs': expires.millisecondsSinceEpoch};
    }
    throw AppError('Could not create a code. Try again.');
  }

  /// Accepting = creating the couple and marking the invitation accepted in ONE batch; rules verify both.
  Future<void> acceptInvite(String code) async {
    code = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) throw AppError('Invalid or expired code.');
    if (await activeCouple() != null) throw AppError('You are already connected.');
    final ref = _db.doc('invitations/${_hash(code)}');
    final snap = await ref.get();
    final d = snap.data();
    if (d == null ||
        d['status'] != 'pending' ||
        (d['expiresAt'] as Timestamp).toDate().isBefore(DateTime.now()) ||
        d['inviterUid'] == uid) {
      throw AppError('Invalid or expired code.');
    }
    final couple = _db.collection('couples').doc();
    final b = _db.batch();
    b.set(couple, {
      'members': [d['inviterUid'], uid],
      'status': 'active',
      'createdAt': FieldValue.serverTimestamp(),
      'inviteCode': ref.id,
    });
    b.update(ref, {'status': 'accepted', 'acceptedBy': uid, 'coupleId': couple.id});
    try {
      await b.commit();
    } on FirebaseException {
      throw AppError('Invalid or expired code.');
    }
  }

  Future<void> _deleteAll(Query<Map<String, dynamic>> q) async {
    while (true) {
      final s = await q.limit(400).get();
      if (s.docs.isEmpty) return;
      final b = _db.batch();
      for (final d in s.docs) {
        b.delete(d.reference);
      }
      await b.commit();
    }
  }

  /// Removes shared content and MY projection/consent immediately, then ends the couple.
  Future<void> disconnect() async {
    final c = await activeCouple();
    if (c == null) return;
    final base = 'couples/${c.id}';
    for (final sub in ['tasks', 'shopping', 'messages']) {
      await _deleteAll(_db.collection('$base/$sub'));
    }
    await _db.doc('$base/projections/$uid').delete();
    await _db.doc('$base/doodles/$uid').delete();
    await _db.doc('$base/consent/$uid').delete();
    await _db.doc(base).update({'status': 'ended', 'endedBy': uid, 'endedAt': FieldValue.serverTimestamp()});
  }

  /// Her consent doc must exist before a projection can be written (rules read it).
  Future<void> ensureConsent(String coupleId) async {
    final ref = _db.doc('couples/$coupleId/consent/$uid');
    if (!(await ref.get()).exists) await ref.set(const Consent().toMap());
  }

  Future<void> saveConsent(String coupleId, Consent c) => _db.doc('couples/$coupleId/consent/$uid').set(c.toMap());

  /// Your latest drawing for your partner (replaces the previous one).
  Future<void> sendDoodle(String coupleId, List<Stroke> strokes) => _db.doc('couples/$coupleId/doodles/$uid').set({
        'from': uid,
        'strokes': [for (final s in strokes) s.toMap()],
        'at': FieldValue.serverTimestamp(),
      });

  String? _lastProjection;
  void forgetProjectionCache() => _lastProjection = null;

  /// Writes the partner-visible view. Skips the write when nothing changed.
  Future<void> writeProjection(String coupleId, Map<String, dynamic> built) async {
    final sig = '$coupleId|${jsonEncode(built)}';
    if (sig == _lastProjection) return;
    await _db.doc('couples/$coupleId/projections/$uid').set({
      'fields': built['fields'],
      'unavailable': built['unavailable'],
      'ownerUid': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _lastProjection = sig;
  }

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
  Future<void> approveShopItem(String coupleId, String id, bool ok) => ok
      ? _db.doc('couples/$coupleId/shopping/$id').update({'approved': true})
      : _db.doc('couples/$coupleId/shopping/$id').delete();

  Future<void> sendMessage(String coupleId, String text) => _db.collection('couples/$coupleId/messages').add({
        'from': uid, 'text': text, 'at': FieldValue.serverTimestamp(),
      });

  // -------------------------------------------------- account / data
  static const _owned = ['periods', 'dailyLogs', 'comfort', 'settings', 'soloCycle'];

  dynamic _jsonSafe(dynamic v) {
    if (v is Timestamp) return v.toDate().toIso8601String();
    if (v is Map) return v.map((k, x) => MapEntry('$k', _jsonSafe(x)));
    if (v is List) return v.map(_jsonSafe).toList();
    return v;
  }

  /// Everything you stored, as JSON-friendly data (includes the private journal: it is YOUR export).
  Future<Map<String, dynamic>> exportMyData() async {
    final out = <String, dynamic>{
      'exportedAt': DateTime.now().toIso8601String(),
      'profile': _jsonSafe((await _me.get()).data()),
    };
    for (final c in _owned) {
      final s = await _me.collection(c).get();
      out[c] = s.docs.map((d) => {'id': d.id, ..._jsonSafe(d.data()) as Map<String, dynamic>}).toList();
    }
    return out;
  }

  /// Deletes the connection, all of your data and your account. Needs your password for security.
  Future<void> deleteAccount(String password) async {
    final user = _auth.currentUser!;
    try {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email!, password: password));
    } on FirebaseAuthException {
      throw AppError('That password is not correct.');
    }
    await disconnect();
    for (final c in [..._owned, 'notes', 'journal']) {
      await _deleteAll(_me.collection(c));
    }
    await _me.delete();
    await user.delete();
  }
}
