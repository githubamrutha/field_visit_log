import 'dart:convert';

/// Outcome recorded by the field agent for a shop visit.
enum VisitOutcome {
  orderPlaced('Order Placed'),
  noOrder('Visited - No Order'),
  shopClosed('Shop Closed'),
  followUp('Needs Follow-Up');

  const VisitOutcome(this.label);
  final String label;

  static VisitOutcome fromName(String? name) {
    return VisitOutcome.values.firstWhere(
      (e) => e.name == name,
      orElse: () => VisitOutcome.followUp,
    );
  }
}

/// Sync lifecycle state for a locally persisted visit.
enum SyncStatus {
  pending('Pending Sync'),
  syncing('Syncing...'),
  synced('Synced'),
  failed('Sync Failed');

  const SyncStatus(this.label);
  final String label;

  static SyncStatus fromName(String? name) {
    return SyncStatus.values.firstWhere(
      (e) => e.name == name,
      orElse: () => SyncStatus.pending,
    );
  }
}

/// Immutable record of a single shop visit stored locally and synced asynchronously.
class Visit {
  const Visit({
    required this.id,
    required this.shopName,
    required this.outcome,
    required this.note,
    required this.createdAt,
    this.photoBase64,
    this.syncStatus = SyncStatus.pending,
    this.retryCount = 0,
    this.lastError,
    this.nextRetryAt,
    this.syncedAt,
  });

  final String id;
  final String shopName;
  final VisitOutcome outcome;
  final String note;
  final DateTime createdAt;
  final String? photoBase64;
  final SyncStatus syncStatus;
  final int retryCount;
  final String? lastError;
  final DateTime? nextRetryAt;
  final DateTime? syncedAt;

  bool get needsSync =>
      syncStatus == SyncStatus.pending || syncStatus == SyncStatus.failed;

  Visit copyWith({
    String? id,
    String? shopName,
    VisitOutcome? outcome,
    String? note,
    DateTime? createdAt,
    String? photoBase64,
    bool clearPhoto = false,
    SyncStatus? syncStatus,
    int? retryCount,
    String? lastError,
    bool clearLastError = false,
    DateTime? nextRetryAt,
    bool clearNextRetryAt = false,
    DateTime? syncedAt,
  }) {
    return Visit(
      id: id ?? this.id,
      shopName: shopName ?? this.shopName,
      outcome: outcome ?? this.outcome,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      photoBase64: clearPhoto ? null : (photoBase64 ?? this.photoBase64),
      syncStatus: syncStatus ?? this.syncStatus,
      retryCount: retryCount ?? this.retryCount,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      nextRetryAt: clearNextRetryAt ? null : (nextRetryAt ?? this.nextRetryAt),
      syncedAt: syncedAt ?? this.syncedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'shopName': shopName,
      'outcome': outcome.name,
      'note': note,
      'createdAt': createdAt.toIso8601String(),
      'photoBase64': photoBase64,
      'syncStatus': syncStatus.name,
      'retryCount': retryCount,
      'lastError': lastError,
      'nextRetryAt': nextRetryAt?.toIso8601String(),
      'syncedAt': syncedAt?.toIso8601String(),
    };
  }

  factory Visit.fromJson(Map<String, dynamic> json) {
    return Visit(
      id: json['id'] as String? ?? '',
      shopName: json['shopName'] as String? ?? '',
      outcome: VisitOutcome.fromName(json['outcome'] as String?),
      note: json['note'] as String? ?? '',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      photoBase64: json['photoBase64'] as String?,
      syncStatus: SyncStatus.fromName(json['syncStatus'] as String?),
      retryCount: json['retryCount'] as int? ?? 0,
      lastError: json['lastError'] as String?,
      nextRetryAt: json['nextRetryAt'] != null
          ? DateTime.tryParse(json['nextRetryAt'] as String)
          : null,
      syncedAt: json['syncedAt'] != null
          ? DateTime.tryParse(json['syncedAt'] as String)
          : null,
    );
  }

  static String encodeList(List<Visit> visits) {
    return jsonEncode(visits.map((v) => v.toJson()).toList());
  }

  static List<Visit> decodeList(String raw) {
    if (raw.trim().isEmpty) return <Visit>[];
    final dynamic decoded = jsonDecode(raw);
    if (decoded is! List) return <Visit>[];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(Visit.fromJson)
        .toList();
  }
}
