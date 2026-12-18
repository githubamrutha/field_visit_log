import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/visit.dart';
import 'sync_endpoint.dart';
import 'visit_storage.dart';

/// Offline-first state and sync coordinator.
///
/// Writes every visit to [VisitStorage] before attempting network sync, tracks
/// per-visit sync status, and retries failed uploads with exponential backoff.
class VisitSyncController extends ChangeNotifier {
  VisitSyncController({
    required VisitStorage storage,
    required VisitSyncEndpoint endpoint,
    this.baseRetryDelay = const Duration(seconds: 2),
    this.maxRetryDelay = const Duration(seconds: 30),
    DateTime Function()? clock,
  })  : _storage = storage,
        _endpoint = endpoint,
        _clock = clock ?? DateTime.now;

  final VisitStorage _storage;
  final VisitSyncEndpoint _endpoint;
  final Duration baseRetryDelay;
  final Duration maxRetryDelay;
  final DateTime Function() _clock;

  List<Visit> _visits = <Visit>[];
  bool _initialized = false;
  bool _isSyncing = false;
  bool _syncRequestedDuringRun = false;
  bool _disposed = false;
  Timer? _retryTimer;
  int _idSequence = 0;

  bool get isInitialized => _initialized;
  bool get isSyncing => _isSyncing;
  NetworkCondition get networkCondition => _endpoint.condition;

  /// All stored visits sorted newest first.
  List<Visit> get allVisits => List<Visit>.unmodifiable(_visits);

  /// Visits recorded on the current local calendar day, newest first.
  List<Visit> get todayVisits {
    final now = _clock();
    return List<Visit>.unmodifiable(
      _visits.where((v) => _isSameLocalDay(v.createdAt, now)),
    );
  }

  int get syncedTodayCount =>
      todayVisits.where((v) => v.syncStatus == SyncStatus.synced).length;

  int get pendingTodayCount => todayVisits.where((v) => v.needsSync).length;

  int get failedTodayCount =>
      todayVisits.where((v) => v.syncStatus == SyncStatus.failed).length;

  /// Loads saved visits from disk and recovers any in-flight sync left over
  /// from an interrupted app restart.
  Future<void> initialize() async {
    final loaded = await _storage.loadVisits();
    var recoveredAny = false;
    _visits = loaded.map((visit) {
      if (visit.syncStatus == SyncStatus.syncing) {
        recoveredAny = true;
        return visit.copyWith(syncStatus: SyncStatus.pending);
      }
      return visit;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    if (recoveredAny) {
      await _persist();
    }

    _initialized = true;
    _safeNotify();

    if (_visits.any((v) => v.needsSync)) {
      _scheduleNextRetryIfNeeded();
      if (_endpoint.condition != NetworkCondition.offline) {
        unawaited(syncPending());
      }
    }
  }

  /// Changes the simulated network state and triggers immediate sync when
  /// signal returns.
  void setNetworkCondition(NetworkCondition condition) {
    if (_endpoint.condition == condition) return;
    _endpoint.condition = condition;
    _safeNotify();

    if (condition != NetworkCondition.offline) {
      unawaited(retryAllNow());
    }
  }

  /// Persists a new visit locally first, then attempts background sync.
  Future<Visit> addVisit({
    required String shopName,
    required VisitOutcome outcome,
    required String note,
    String? photoBase64,
  }) async {
    final now = _clock();
    _idSequence += 1;
    final visit = Visit(
      id: '${now.microsecondsSinceEpoch}-$_idSequence',
      shopName: shopName.trim(),
      outcome: outcome,
      note: note.trim(),
      photoBase64: photoBase64,
      createdAt: now,
      syncStatus: SyncStatus.pending,
    );

    _visits = <Visit>[visit, ..._visits];
    await _persist();
    _safeNotify();

    // Kick off sync without blocking local save confirmation.
    unawaited(syncPending());
    return visit;
  }

  /// Retries every pending or failed visit immediately, bypassing backoff wait.
  Future<void> retryAllNow() async {
    _retryTimer?.cancel();
    var changed = false;
    _visits = _visits.map((v) {
      if (v.syncStatus == SyncStatus.failed) {
        changed = true;
        return v.copyWith(clearNextRetryAt: true);
      }
      return v;
    }).toList();

    if (changed) {
      await _persist();
      _safeNotify();
    }
    await syncPending();
  }

  /// Retries a single failed visit immediately.
  Future<void> retryVisit(String id) async {
    final index = _visits.indexWhere((v) => v.id == id);
    if (index == -1) return;
    _visits[index] = _visits[index].copyWith(
      syncStatus: SyncStatus.pending,
      clearNextRetryAt: true,
    );
    await _persist();
    _safeNotify();
    await syncPending();
  }

  /// Syncs all pending visits and any failed visits whose backoff has elapsed.
  Future<void> syncPending() async {
    if (_disposed) return;
    if (_isSyncing) {
      _syncRequestedDuringRun = true;
      return;
    }

    _isSyncing = true;
    _syncRequestedDuringRun = false;
    _safeNotify();

    try {
      while (!_disposed) {
        final now = _clock();
        final candidateIds = _visits
            .where((v) =>
                v.syncStatus == SyncStatus.pending ||
                (v.syncStatus == SyncStatus.failed &&
                    (v.nextRetryAt == null || !v.nextRetryAt!.isAfter(now))))
            .map((v) => v.id)
            .toList()
            .reversed // Upload oldest queued visits first (FIFO).
            .toList();

        if (candidateIds.isEmpty) {
          break;
        }

        for (final id in candidateIds) {
          if (_disposed) break;
          await _syncSingleVisit(id);
        }

        if (!_syncRequestedDuringRun) {
          break;
        }
        _syncRequestedDuringRun = false;
      }
    } finally {
      _isSyncing = false;
      _scheduleNextRetryIfNeeded();
      _safeNotify();
    }
  }

  Future<void> _syncSingleVisit(String id) async {
    final startIndex = _visits.indexWhere((v) => v.id == id);
    if (startIndex == -1) return;

    final target = _visits[startIndex];
    if (!target.needsSync) return;

    _visits[startIndex] = target.copyWith(
      syncStatus: SyncStatus.syncing,
      clearLastError: true,
    );
    await _persist();
    _safeNotify();

    try {
      await _endpoint.uploadVisit(target);
      if (_disposed) return;

      final doneIndex = _visits.indexWhere((v) => v.id == id);
      if (doneIndex == -1) return;
      _visits[doneIndex] = _visits[doneIndex].copyWith(
        syncStatus: SyncStatus.synced,
        syncedAt: _clock(),
        clearLastError: true,
        clearNextRetryAt: true,
      );
      await _persist();
      _safeNotify();
    } catch (error) {
      if (_disposed) return;

      final failIndex = _visits.indexWhere((v) => v.id == id);
      if (failIndex == -1) return;

      final failedVisit = _visits[failIndex];
      final nextAttempt = failedVisit.retryCount + 1;
      final backoff = computeBackoff(nextAttempt);
      _visits[failIndex] = failedVisit.copyWith(
        syncStatus: SyncStatus.failed,
        retryCount: nextAttempt,
        lastError: error.toString(),
        nextRetryAt: _clock().add(backoff),
      );
      await _persist();
      _safeNotify();
    }
  }

  /// Computes capped exponential backoff: base * 2^(attempt - 1).
  Duration computeBackoff(int attempt) {
    final clampedExponent = (attempt - 1).clamp(0, 10);
    final multiplier = 1 << clampedExponent;
    final rawMillis = baseRetryDelay.inMilliseconds * multiplier;
    final cappedMillis = rawMillis > maxRetryDelay.inMilliseconds
        ? maxRetryDelay.inMilliseconds
        : rawMillis;
    return Duration(milliseconds: cappedMillis);
  }

  void _scheduleNextRetryIfNeeded() {
    _retryTimer?.cancel();
    if (_disposed) return;

    DateTime? earliestRetry;
    for (final visit in _visits) {
      if (visit.syncStatus == SyncStatus.failed && visit.nextRetryAt != null) {
        if (earliestRetry == null ||
            visit.nextRetryAt!.isBefore(earliestRetry)) {
          earliestRetry = visit.nextRetryAt;
        }
      }
    }

    if (earliestRetry == null) return;

    final delay = earliestRetry.difference(_clock());
    final wait = delay.isNegative ? Duration.zero : delay;
    _retryTimer = Timer(wait, () {
      if (!_disposed) {
        unawaited(syncPending());
      }
    });
  }

  Future<void> _persist() async {
    await _storage.saveVisits(_visits);
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  static bool _isSameLocalDay(DateTime a, DateTime b) {
    final localA = a.toLocal();
    final localB = b.toLocal();
    return localA.year == localB.year &&
        localA.month == localB.month &&
        localA.day == localB.day;
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    super.dispose();
  }
}
