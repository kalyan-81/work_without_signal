import 'dart:math';

/// Outcome recorded by the field agent for a shop visit.
enum VisitOutcome {
  orderPlaced('Order placed'),
  noOrder('No order'),
  followUp('Follow-up needed'),
  shopClosed('Shop closed'),
  newLead('New lead');

  const VisitOutcome(this.label);

  final String label;

  static VisitOutcome fromName(String name) {
    return VisitOutcome.values.firstWhere(
      (outcome) => outcome.name == name,
      orElse: () => VisitOutcome.followUp,
    );
  }
}

/// Sync state for a locally saved visit.
enum SyncStatus {
  pending('Pending'),
  syncing('Syncing'),
  synced('Synced'),
  failed('Failed');

  const SyncStatus(this.label);

  final String label;

  static SyncStatus fromName(String name) {
    return SyncStatus.values.firstWhere(
      (status) => status.name == name,
      orElse: () => SyncStatus.pending,
    );
  }
}

/// A single shop visit logged in the field.
///
/// Visits are always saved locally first with a client-generated [id] so
/// repeated sync attempts are idempotent on the server.
class Visit {
  const Visit({
    required this.id,
    required this.shopName,
    required this.outcome,
    required this.note,
    required this.createdAt,
    this.photoPath,
    this.syncStatus = SyncStatus.pending,
    this.syncAttempts = 0,
    this.lastError,
    this.syncedAt,
  });

  final String id;
  final String shopName;
  final VisitOutcome outcome;
  final String note;
  final DateTime createdAt;

  /// Local path to the persisted shop-front photo, if attached.
  final String? photoPath;

  final SyncStatus syncStatus;
  final int syncAttempts;
  final String? lastError;
  final DateTime? syncedAt;

  bool get isSynced => syncStatus == SyncStatus.synced;
  bool get needsSync =>
      syncStatus == SyncStatus.pending || syncStatus == SyncStatus.failed;

  static final Random _random = Random.secure();

  /// Generates a collision-resistant local identifier without extra packages.
  static String generateId({DateTime? now}) {
    final micros = (now ?? DateTime.now()).microsecondsSinceEpoch.toRadixString(
      16,
    );
    final entropy = List.generate(
      4,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'v_${micros}_$entropy';
  }

  Visit copyWith({
    String? id,
    String? shopName,
    VisitOutcome? outcome,
    String? note,
    DateTime? createdAt,
    String? photoPath,
    bool clearPhotoPath = false,
    SyncStatus? syncStatus,
    int? syncAttempts,
    String? lastError,
    bool clearLastError = false,
    DateTime? syncedAt,
    bool clearSyncedAt = false,
  }) {
    return Visit(
      id: id ?? this.id,
      shopName: shopName ?? this.shopName,
      outcome: outcome ?? this.outcome,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
      syncStatus: syncStatus ?? this.syncStatus,
      syncAttempts: syncAttempts ?? this.syncAttempts,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      syncedAt: clearSyncedAt ? null : (syncedAt ?? this.syncedAt),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'shopName': shopName,
    'outcome': outcome.name,
    'note': note,
    'createdAt': createdAt.toIso8601String(),
    'photoPath': photoPath,
    'syncStatus': syncStatus.name,
    'syncAttempts': syncAttempts,
    'lastError': lastError,
    'syncedAt': syncedAt?.toIso8601String(),
  };

  factory Visit.fromJson(Map<String, dynamic> json) {
    final createdAtRaw = json['createdAt'] as String?;
    final syncedAtRaw = json['syncedAt'] as String?;
    return Visit(
      id: json['id'] as String,
      shopName: json['shopName'] as String? ?? '',
      outcome: VisitOutcome.fromName(json['outcome'] as String? ?? ''),
      note: json['note'] as String? ?? '',
      createdAt: createdAtRaw != null
          ? DateTime.parse(createdAtRaw)
          : DateTime.now(),
      photoPath: json['photoPath'] as String?,
      syncStatus: SyncStatus.fromName(json['syncStatus'] as String? ?? ''),
      syncAttempts: (json['syncAttempts'] as num?)?.toInt() ?? 0,
      lastError: json['lastError'] as String?,
      syncedAt: syncedAtRaw != null ? DateTime.parse(syncedAtRaw) : null,
    );
  }
}

/// Returns true when [a] and [b] fall on the same local calendar date.
bool isSameLocalDay(DateTime a, DateTime b) {
  final localA = a.toLocal();
  final localB = b.toLocal();
  return localA.year == localB.year &&
      localA.month == localB.month &&
      localA.day == localB.day;
}
