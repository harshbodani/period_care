import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/cycle_engine.dart';
import '../models/models.dart';

final _db = FirebaseFirestore.instance;

final authProvider = StreamProvider<User?>((ref) => FirebaseAuth.instance.authStateChanges());

final profileProvider = StreamProvider<UserProfile?>((ref) {
  final u = ref.watch(authProvider).valueOrNull;
  if (u == null) return Stream.value(null);
  return _db.doc('users/${u.uid}').snapshots().map((d) => d.exists ? UserProfile.fromDoc(d) : null);
});

final _uid = Provider<String?>((ref) => ref.watch(authProvider).valueOrNull?.uid);

final periodsProvider = StreamProvider<List<PeriodEntry>>((ref) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(const []);
  return _db
      .collection('users/$uid/periods')
      .orderBy('start', descending: true)
      .limit(60)
      .snapshots()
      .map((s) => s.docs.map(PeriodEntry.fromDoc).toList());
});

/// Own cycle stats from own logs (tracker) — computed on device.
final ownStatsProvider = Provider<CycleStats>((ref) {
  final p = ref.watch(periodsProvider).valueOrNull ?? const [];
  return CycleEngine.analyze(p.map((e) => PeriodSpan(e.start, e.end)).toList());
});

final dailyLogProvider = StreamProvider.family<DailyLog, String>((ref, date) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(DailyLog.empty(date));
  return _db.doc('users/$uid/dailyLogs/$date').snapshots().map((d) => d.exists ? DailyLog.fromDoc(d) : DailyLog.empty(date));
});

final recentLogsProvider = StreamProvider<List<DailyLog>>((ref) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(const []);
  return _db
      .collection('users/$uid/dailyLogs')
      .orderBy(FieldPath.documentId, descending: true)
      .limit(400)
      .snapshots()
      .map((s) => s.docs.map((d) => DailyLog.fromDoc(d)).toList());
});

final comfortProvider = StreamProvider<Map<String, dynamic>>((ref) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(const {});
  return _db.doc('users/$uid/comfort/profile').snapshots().map((d) => Map<String, dynamic>.from(d.data()?['fields'] ?? {}));
});

final notifPrefsProvider = StreamProvider<NotificationPrefs>((ref) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(const NotificationPrefs());
  return _db.doc('users/$uid/settings/notifications').snapshots().map((d) => NotificationPrefs.fromMap(d.data()));
});

final soloCycleProvider = StreamProvider<CycleStats?>((ref) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(null);
  return _db.doc('users/$uid/soloCycle/current').snapshots().map((d) {
    final m = d.data();
    if (m == null) return null;
    return CycleEngine.manual(m['lastStart'] as String, (m['avgCycle'] as num).toInt());
  });
});

// -------------------------------------------------------------- couple

final coupleIdProvider = Provider<String?>((ref) => ref.watch(profileProvider).valueOrNull?.coupleId);

final partnerUidProvider = StreamProvider<String?>((ref) {
  final cid = ref.watch(coupleIdProvider);
  final me = ref.watch(_uid);
  if (cid == null || me == null) return Stream.value(null);
  return _db.doc('couples/$cid').snapshots().map((d) {
    final m = d.data();
    if (m == null || m['status'] != 'active') return null;
    return (List<String>.from(m['members'])).firstWhere((x) => x != me, orElse: () => '');
  });
});

/// MY consent (what I share). Only the owner edits this.
final myConsentProvider = StreamProvider<Consent>((ref) {
  final cid = ref.watch(coupleIdProvider);
  final me = ref.watch(_uid);
  if (cid == null || me == null) return Stream.value(const Consent());
  return _db.doc('couples/$cid/consent/$me').snapshots().map((d) => Consent.fromMap(d.data()));
});

/// What my PARTNER has chosen to share with me, as built by the server.
final partnerProjectionProvider = StreamProvider<Projection?>((ref) {
  final cid = ref.watch(coupleIdProvider);
  final partner = ref.watch(partnerUidProvider).valueOrNull;
  if (cid == null || partner == null || partner.isEmpty) return Stream.value(null);
  return _db.doc('couples/$cid/projections/$partner').snapshots().map((d) => d.exists ? Projection.fromDoc(d) : const Projection());
});

final tasksProvider = StreamProvider<List<CareTask>>((ref) {
  final cid = ref.watch(coupleIdProvider);
  if (cid == null) return Stream.value(const []);
  return _db.collection('couples/$cid/tasks').orderBy('at', descending: true).snapshots().map((s) => s.docs.map(CareTask.fromDoc).toList());
});

final shoppingProvider = StreamProvider<List<ShopItem>>((ref) {
  final cid = ref.watch(coupleIdProvider);
  if (cid == null) return Stream.value(const []);
  return _db.collection('couples/$cid/shopping').orderBy('at', descending: true).snapshots().map((s) => s.docs.map(ShopItem.fromDoc).toList());
});

final messagesProvider = StreamProvider<List<CoupleMessage>>((ref) {
  final cid = ref.watch(coupleIdProvider);
  if (cid == null) return Stream.value(const []);
  return _db.collection('couples/$cid/messages').orderBy('at', descending: true).limit(50).snapshots().map((s) => s.docs.map(CoupleMessage.fromDoc).toList());
});

final alertsProvider = StreamProvider<List<AlertItem>>((ref) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(const []);
  return _db
      .collection('alerts')
      .where('recipientUid', isEqualTo: uid)
      .orderBy('scheduledAt', descending: true)
      .limit(50)
      .snapshots()
      .map((s) => s.docs.map(AlertItem.fromDoc).where((a) => a.at != null && a.at!.isBefore(DateTime.now())).toList());
});

// ------------------------------------------------------------- premium

final isPremiumProvider = StreamProvider<bool>((ref) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(false);
  return _db.doc('subscriptions/$uid').snapshots().map((d) => d.data()?['active'] == true);
});

/// Free vs premium. Essential tracking, consent controls, disconnection and deletion are NEVER gated.
class Entitlements {
  static const freeHistoryCycles = 6;
  static const gated = {
    'advanced_trends': 'Advanced trends and correlations',
    'detailed_reports': 'Detailed exportable reports',
    'extended_history': 'Extended history',
    'advanced_notifications': 'Extra reminder schedules',
    'home_widget': 'Home-screen widget',
    'gift_ideas': 'AI gift and date ideas',
  };
}
