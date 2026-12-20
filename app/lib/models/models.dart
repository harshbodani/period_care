import 'package:cloud_firestore/cloud_firestore.dart';

class UserProfile {
  final String uid;
  final String displayName;
  final String role; // tracker | supporter
  final String mode; // paired | solo
  final String tz;
  final String? coupleId;
  const UserProfile({
    required this.uid,
    required this.displayName,
    required this.role,
    required this.mode,
    required this.tz,
    this.coupleId,
  });
  bool get isTracker => role == 'tracker';
  factory UserProfile.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return UserProfile(
      uid: d.id,
      displayName: (m['displayName'] ?? '') as String,
      role: (m['role'] ?? 'tracker') as String,
      mode: (m['mode'] ?? 'paired') as String,
      tz: (m['tz'] ?? 'UTC') as String,
      coupleId: m['coupleId'] as String?,
    );
  }
}

class PeriodEntry {
  final String id;
  final String start;
  final String? end;
  final String flow; // light | medium | heavy
  final bool spotting;
  const PeriodEntry({required this.id, required this.start, this.end, this.flow = 'medium', this.spotting = false});
  factory PeriodEntry.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return PeriodEntry(
      id: d.id,
      start: m['start'] as String,
      end: m['end'] as String?,
      flow: (m['flow'] ?? 'medium') as String,
      spotting: (m['spotting'] ?? false) as bool,
    );
  }
  Map<String, dynamic> toMap() => {
        'start': start,
        if (end != null) 'end': end,
        'flow': flow,
        'spotting': spotting,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}

class SymptomEntry {
  final String category; // physical | digestive | energy | skin | emotional | sleep | appetite
  final String type;
  final int intensity; // 1..10
  const SymptomEntry(this.category, this.type, this.intensity);
  Map<String, dynamic> toMap() => {'category': category, 'type': type, 'intensity': intensity};
  factory SymptomEntry.fromMap(Map<String, dynamic> m) =>
      SymptomEntry(m['category'] as String, m['type'] as String, (m['intensity'] as num).toInt());
}

const kSymptomCatalog = <String, List<String>>{
  'physical': ['Cramps', 'Headache', 'Back pain', 'Breast tenderness', 'General discomfort'],
  'digestive': ['Bloating', 'Nausea', 'Constipation', 'Appetite change'],
  'energy': ['Fatigue', 'Low energy', 'Weakness'],
  'skin': ['Acne', 'Skin changes'],
  'emotional': ['Irritability', 'Anxiety', 'Sadness', 'Happiness', 'Calmness', 'Stress'],
};

class DailyLog {
  final String date;
  final List<SymptomEntry> symptoms;
  final String? mood;
  final double? sleepHours;
  final int? sleepQuality; // 1..5
  final String? appetite;
  final String? flow;
  final String note;
  final String journal; // private, never projected
  const DailyLog({
    required this.date,
    this.symptoms = const [],
    this.mood,
    this.sleepHours,
    this.sleepQuality,
    this.appetite,
    this.flow,
    this.note = '',
    this.journal = '',
  });
  factory DailyLog.empty(String date) => DailyLog(date: date);
  factory DailyLog.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return DailyLog(
      date: d.id,
      symptoms: ((m['symptoms'] ?? []) as List).map((e) => SymptomEntry.fromMap(Map<String, dynamic>.from(e))).toList(),
      mood: (m['mood'] as Map?)?['mood'] as String?,
      sleepHours: (m['sleep'] as Map?)?['hours']?.toDouble(),
      sleepQuality: (m['sleep'] as Map?)?['quality'] as int?,
      appetite: m['appetite'] as String?,
      flow: m['flow'] as String?,
      note: (m['note'] ?? '') as String,
      journal: (m['journal'] ?? '') as String,
    );
  }
  Map<String, dynamic> toMap() => {
        'symptoms': symptoms.map((s) => s.toMap()).toList(),
        'mood': mood == null ? null : {'mood': mood},
        'sleep': sleepHours == null ? null : {'hours': sleepHours, 'quality': sleepQuality},
        'appetite': appetite,
        'flow': flow,
        'note': note,
        'journal': journal,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}

/// What the data owner chooses to share. Everything defaults to OFF.
class Consent {
  final Map<String, bool> flags;
  final List<String> symptomCategories;
  final List<String> preferenceFields;
  const Consent({this.flags = const {}, this.symptomCategories = const [], this.preferenceFields = const []});

  static const flagKeys = <String, String>{
    'shareNextPeriod': 'Estimated next period date',
    'sharePhase': 'Current cycle phase',
    'sharePeriodStatus': 'Whether my period has started',
    'shareFertileWindow': 'Estimated fertile window (not contraception)',
    'shareSymptoms': 'Selected symptoms',
    'shareMood': 'Mood updates',
    'sharePreferences': 'My comfort preferences',
    'shareReports': 'Monthly summaries',
    'notifyPeriodExpected': 'Notify partner: period expected soon',
    'notifyPeriodStarted': 'Notify partner: period started',
    'notifyPhaseChanges': 'Notify partner: phase changes',
  };

  bool on(String k) => flags[k] == true;
  factory Consent.fromMap(Map<String, dynamic>? m) {
    m ??= {};
    return Consent(
      flags: {for (final k in flagKeys.keys) k: m[k] == true},
      symptomCategories: List<String>.from(m['symptomCategories'] ?? const []),
      preferenceFields: List<String>.from(m['preferenceFields'] ?? const []),
    );
  }
  Map<String, dynamic> toMap() => {
        ...flags,
        'symptomCategories': symptomCategories,
        'preferenceFields': preferenceFields,
        'updatedAt': FieldValue.serverTimestamp(),
      };
  Consent copyWith({Map<String, bool>? flags, List<String>? symptomCategories, List<String>? preferenceFields}) =>
      Consent(
        flags: flags ?? this.flags,
        symptomCategories: symptomCategories ?? this.symptomCategories,
        preferenceFields: preferenceFields ?? this.preferenceFields,
      );
}

/// Server-built, consent-filtered view of the partner's data.
class Projection {
  final Map<String, dynamic> fields;
  final List<String> unavailable;
  final DateTime? updatedAt;
  const Projection({this.fields = const {}, this.unavailable = const [], this.updatedAt});
  factory Projection.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Projection(
      fields: Map<String, dynamic>.from(m['fields'] ?? {}),
      unavailable: List<String>.from(m['unavailable'] ?? const []),
      updatedAt: (m['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}

class CareTask {
  final String id;
  final String title;
  final String owner; // uid or 'both'
  final bool done;
  final String createdBy;
  const CareTask({required this.id, required this.title, required this.owner, required this.done, required this.createdBy});
  factory CareTask.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return CareTask(
      id: d.id,
      title: m['title'] as String,
      owner: (m['owner'] ?? 'both') as String,
      done: (m['done'] ?? false) as bool,
      createdBy: (m['createdBy'] ?? '') as String,
    );
  }
}

class ShopItem {
  final String id;
  final String name;
  final String status; // needed | purchased | not_required
  final String? brand;
  final bool approved; // she approves suggested items
  const ShopItem({required this.id, required this.name, required this.status, this.brand, this.approved = true});
  factory ShopItem.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return ShopItem(
      id: d.id,
      name: m['name'] as String,
      status: (m['status'] ?? 'needed') as String,
      brand: m['brand'] as String?,
      approved: (m['approved'] ?? true) as bool,
    );
  }
}

class CoupleMessage {
  final String id, from, text;
  final DateTime? at;
  const CoupleMessage(this.id, this.from, this.text, this.at);
  factory CoupleMessage.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return CoupleMessage(d.id, m['from'] as String, m['text'] as String, (m['at'] as Timestamp?)?.toDate());
  }
}

class AlertItem {
  final String id, body, type;
  final DateTime? at;
  final bool read;
  const AlertItem(this.id, this.body, this.type, this.at, this.read);
  factory AlertItem.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return AlertItem(d.id, (m['body'] ?? '') as String, (m['type'] ?? '') as String,
        (m['scheduledAt'] as Timestamp?)?.toDate(), m['readAt'] != null);
  }
}

class NotificationPrefs {
  final bool preHeadsUp, luteal, ovulation, periodEnd, periodLogging, symptomLogging, discreet;
  final String time; // HH:MM local
  final String quietStart, quietEnd;
  final int snoozeMinutes;
  const NotificationPrefs({
    this.preHeadsUp = true,
    this.luteal = false,
    this.ovulation = false,
    this.periodEnd = false,
    this.periodLogging = true,
    this.symptomLogging = false,
    this.discreet = true,
    this.time = '09:00',
    this.quietStart = '22:00',
    this.quietEnd = '07:00',
    this.snoozeMinutes = 30,
  });
  factory NotificationPrefs.fromMap(Map<String, dynamic>? m) {
    if (m == null) return const NotificationPrefs();
    final e = Map<String, dynamic>.from(m['enabled'] ?? {});
    final q = Map<String, dynamic>.from(m['quiet'] ?? {});
    return NotificationPrefs(
      preHeadsUp: e['preHeadsUp'] ?? true,
      luteal: e['luteal'] ?? false,
      ovulation: e['ovulation'] ?? false,
      periodEnd: e['periodEnd'] ?? false,
      periodLogging: e['periodLogging'] ?? true,
      symptomLogging: e['symptomLogging'] ?? false,
      discreet: m['discreet'] ?? true,
      time: m['time'] ?? '09:00',
      quietStart: q['start'] ?? '22:00',
      quietEnd: q['end'] ?? '07:00',
      snoozeMinutes: m['snoozeMinutes'] ?? 30,
    );
  }
  Map<String, dynamic> toMap(String tz) => {
        'enabled': {
          'preHeadsUp': preHeadsUp,
          'luteal': luteal,
          'ovulation': ovulation,
          'periodEnd': periodEnd,
          'periodLogging': periodLogging,
          'symptomLogging': symptomLogging,
        },
        'discreet': discreet,
        'time': time,
        'quiet': {'start': quietStart, 'end': quietEnd},
        'snoozeMinutes': snoozeMinutes,
        'tz': tz,
      };
  NotificationPrefs copyWith({
    bool? preHeadsUp, bool? luteal, bool? ovulation, bool? periodEnd, bool? periodLogging,
    bool? symptomLogging, bool? discreet, String? time, String? quietStart, String? quietEnd, int? snoozeMinutes,
  }) =>
      NotificationPrefs(
        preHeadsUp: preHeadsUp ?? this.preHeadsUp,
        luteal: luteal ?? this.luteal,
        ovulation: ovulation ?? this.ovulation,
        periodEnd: periodEnd ?? this.periodEnd,
        periodLogging: periodLogging ?? this.periodLogging,
        symptomLogging: symptomLogging ?? this.symptomLogging,
        discreet: discreet ?? this.discreet,
        time: time ?? this.time,
        quietStart: quietStart ?? this.quietStart,
        quietEnd: quietEnd ?? this.quietEnd,
        snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
      );
}
