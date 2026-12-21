import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/cycle_engine.dart';
import '../models/doodle.dart';
import '../models/models.dart';
import 'reminders.dart';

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

/// Own cycle stats from own logs (tracker), computed on the device.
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

/// The active couple this account belongs to (found by membership; no coupleId is stored on profiles).
final coupleProvider = StreamProvider<CoupleInfo?>((ref) {
  final uid = ref.watch(_uid);
  if (uid == null) return Stream.value(null);
  return _db.collection('couples').where('members', arrayContains: uid).snapshots().map((s) {
    for (final d in s.docs) {
      final m = d.data();
      if (m['status'] == 'active') {
        final members = List<String>.from(m['members']);
        return CoupleInfo(d.id, members.firstWhere((x) => x != uid, orElse: () => ''));
      }
    }
    return null;
  });
});

final coupleIdProvider = Provider<String?>((ref) => ref.watch(coupleProvider).valueOrNull?.id);

final partnerUidProvider = Provider<AsyncValue<String?>>((ref) => ref.watch(coupleProvider).whenData((c) => c?.partnerUid));

/// MY consent (what I share). Only the owner edits this.
final myConsentProvider = StreamProvider<Consent>((ref) {
  final cid = ref.watch(coupleIdProvider);
  final me = ref.watch(_uid);
  if (cid == null || me == null) return Stream.value(const Consent());
  return _db.doc('couples/$cid/consent/$me').snapshots().map((d) => Consent.fromMap(d.data()));
});

/// What my partner allows me (read-only): used to decide whether I may get reminders about her cycle.
final partnerConsentProvider = StreamProvider<Consent>((ref) {
  final cid = ref.watch(coupleIdProvider);
  final partner = ref.watch(coupleProvider).valueOrNull?.partnerUid;
  if (cid == null || partner == null || partner.isEmpty) return Stream.value(const Consent());
  return _db.doc('couples/$cid/consent/$partner').snapshots().map((d) => Consent.fromMap(d.data()));
});

/// What my PARTNER has chosen to share with me.
final partnerProjectionProvider = StreamProvider<Projection?>((ref) {
  final cid = ref.watch(coupleIdProvider);
  final partner = ref.watch(coupleProvider).valueOrNull?.partnerUid;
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

/// Reminders currently scheduled on this phone (set by the sync runner in the shell).
final plannedRemindersProvider = StateProvider<List<PlannedReminder>>((ref) => const []);

/// Personal build: every feature is available. Kept as a provider so the UI code stays simple.
final isPremiumProvider = Provider<AsyncValue<bool>>((ref) => const AsyncValue.data(true));

class Entitlements {
  static const freeHistoryCycles = 6;
  static const gated = {
    'advanced_trends': 'Advanced trends and correlations',
    'detailed_reports': 'Detailed exportable reports',
    'extended_history': 'Extended history',
    'advanced_notifications': 'Extra reminder schedules',
    'home_widget': 'Home-screen widget',
    'gift_ideas': 'Gift and date ideas',
  };
}

/// Last result of updating the partner's view (shown on the Partner tab so failures are not silent).
final syncStatusProvider = StateProvider<String?>((ref) => null);
final syncRequestProvider = StateProvider<int>((ref) => 0);

/// The latest drawing my PARTNER sent me.
final partnerDoodleProvider = StreamProvider<Doodle?>((ref) {
  final cid = ref.watch(coupleIdProvider);
  final partner = ref.watch(coupleProvider).valueOrNull?.partnerUid;
  if (cid == null || partner == null || partner.isEmpty) return Stream.value(null);
  return _db.doc('couples/$cid/doodles/$partner').snapshots().map((d) => d.exists ? Doodle.fromMap(d.data()!) : null);
});
