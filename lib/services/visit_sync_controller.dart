import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/visit.dart';
import 'connectivity_service.dart';
import 'sync_endpoint.dart';
import 'visit_storage.dart';

/// Offline-first state and sync coordinator.
///
/// Writes every visit to [VisitStorage] before checking internet connectivity.
/// When offline, visits stay queued locally and sync automatically once
/// [ConnectivityMonitor] reports that internet access has returned.
class VisitSyncController extends ChangeNotifier {
  VisitSyncController({
    required VisitStorage storage,
    required VisitSyncEndpoint endpoint,
    ConnectivityMonitor? connectivity,
    this.baseRetryDelay = const Duration(seconds: 2),
    this.maxRetryDelay = const Duration(seconds: 30),
    this.offlineRecheckInterval = const Duration(seconds: 4),
    DateTime Function()? clock,
  })  : _storage = storage,
        _endpoint = endpoint,
        _connectivity = connectivity ?? DeviceConnectivityMonitor(),
        _ownsConnectivity = connectivity == null,
        _clock = clock ?? DateTime.now;

  final VisitStorage _storage;
  final VisitSyncEndpoint _endpoint;
  final ConnectivityMonitor _connectivity;
  final bool _ownsConnectivity;
  final Duration baseRetryDelay;
  final Duration maxRetryDelay;
  final Duration offlineRecheckInterval;
  final DateTime Function() _clock;

  List<Visit> _visits = <Visit>[];
  bool _initialized = false;
  bool _isSyncing = false;
  bool _isOnline = true;
  bool _syncRequestedDuringRun = false;
  bool _disposed = false;
  Timer? _retryTimer;
  Timer? _offlineRecheckTimer;
  StreamSubscription<bool>? _connectivitySub;
  int _idSequence = 0;

  bool get isInitialized => _initialized;
  bool get isSyncing => _isSyncing;
  bool get isOnline => _isOnline;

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

  /// Loads saved visits from disk, recovers interrupted in-flight syncs,
  /// checks real internet connectivity, and listens for network recovery.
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

    _isOnline = await _connectivity.hasInternetConnection();

    await _connectivitySub?.cancel();
    _connectivitySub = _connectivity.onConnectivityChanged.listen(
      _handleConnectivityChange,
      onError: (_) {},
    );

    _initialized = true;
    _safeNotify();

    if (_visits.any((v) => v.needsSync)) {
      if (_isOnline) {
        unawaited(syncPending());
      } else {
        _scheduleTimersIfNeeded();
      }
    } else if (!_isOnline) {
      _scheduleTimersIfNeeded();
    }
  }

  void _handleConnectivityChange(bool online) {
    if (_disposed) return;
    final changed = _isOnline != online;
    _isOnline = online;
    if (changed) {
      _safeNotify();
    }

    if (online && _visits.any((v) => v.needsSync)) {
      unawaited(retryAllNow());
    } else {
      _scheduleTimersIfNeeded();
    }
  }

  /// Re-checks device internet connectivity and updates [isOnline].
  Future<bool> refreshConnectivity() async {
    final online = await _connectivity.hasInternetConnection();
    if (_disposed) return online;
    if (_isOnline != online) {
      _isOnline = online;
      _safeNotify();
    }
    if (online && _visits.any((v) => v.needsSync)) {
      unawaited(retryAllNow());
    } else {
      _scheduleTimersIfNeeded();
    }
    return online;
  }

  /// Persists a new visit locally first, then attempts sync only if connected.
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

    // Kick off connectivity check & upload without blocking local save.
    unawaited(syncPending());
    return visit;
  }

  /// Retries every pending or failed visit immediately, bypassing backoff wait.
  /// Returns `true` if connected (or nothing to sync), `false` if offline.
  Future<bool> retryAllNow() async {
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
    return syncPending();
  }

  /// Retries a single failed visit immediately.
  Future<bool> retryVisit(String id) async {
    final index = _visits.indexWhere((v) => v.id == id);
    if (index == -1) return _isOnline;
    _visits[index] = _visits[index].copyWith(
      syncStatus: SyncStatus.pending,
      clearNextRetryAt: true,
    );
    await _persist();
    _safeNotify();
    return syncPending();
  }

  /// Checks internet connectivity and uploads queued visits when online.
  /// Returns `false` if the device is offline and stays in the offline flow.
  Future<bool> syncPending() async {
    if (_disposed) return false;
    if (_isSyncing) {
      _syncRequestedDuringRun = true;
      return _isOnline;
    }

    _isSyncing = true;
    _syncRequestedDuringRun = false;
    _safeNotify();

    try {
      while (!_disposed) {
        final online = await _connectivity.hasInternetConnection();
        if (_disposed) return false;

        if (_isOnline != online) {
          _isOnline = online;
          _safeNotify();
        }

        if (!online) {
          return false;
        }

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
          final keptOnline = await _syncSingleVisit(id);
          if (!keptOnline) {
            return false;
          }
        }

        if (!_syncRequestedDuringRun) {
          break;
        }
        _syncRequestedDuringRun = false;
      }
      return _isOnline;
    } finally {
      _isSyncing = false;
      _scheduleTimersIfNeeded();
      _safeNotify();
    }
  }

  /// Uploads one visit. Returns `false` if connectivity was lost mid-upload.
  Future<bool> _syncSingleVisit(String id) async {
    final startIndex = _visits.indexWhere((v) => v.id == id);
    if (startIndex == -1) return true;

    final target = _visits[startIndex];
    if (!target.needsSync) return true;

    _visits[startIndex] = target.copyWith(
      syncStatus: SyncStatus.syncing,
      clearLastError: true,
    );
    await _persist();
    _safeNotify();

    try {
      await _endpoint.uploadVisit(target);
      if (_disposed) return false;

      final doneIndex = _visits.indexWhere((v) => v.id == id);
      if (doneIndex == -1) return true;
      _visits[doneIndex] = _visits[doneIndex].copyWith(
        syncStatus: SyncStatus.synced,
        syncedAt: _clock(),
        clearLastError: true,
        clearNextRetryAt: true,
      );
      await _persist();
      _safeNotify();
      return true;
    } catch (error) {
      if (_disposed) return false;

      final stillOnline = await _connectivity.hasInternetConnection();
      if (_disposed) return false;

      final failIndex = _visits.indexWhere((v) => v.id == id);
      if (failIndex == -1) return stillOnline;

      if (!stillOnline) {
        _isOnline = false;
        // Connection dropped mid-upload: return to pending offline queue.
        _visits[failIndex] = _visits[failIndex].copyWith(
          syncStatus: SyncStatus.pending,
          clearLastError: true,
          clearNextRetryAt: true,
        );
        await _persist();
        _safeNotify();
        return false;
      }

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
      return true;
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

  void _scheduleTimersIfNeeded() {
    _retryTimer?.cancel();
    _offlineRecheckTimer?.cancel();
    if (_disposed) return;

    // While offline (or waiting for mobile data IP routing), re-check periodically
    // in case upstream internet returns without an OS link event.
    if (!_isOnline && offlineRecheckInterval > Duration.zero) {
      _offlineRecheckTimer = Timer(offlineRecheckInterval, () {
        if (!_disposed) {
          unawaited(refreshConnectivity());
        }
      });
      return;
    }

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
    _offlineRecheckTimer?.cancel();
    _connectivitySub?.cancel();
    if (_ownsConnectivity) {
      _connectivity.dispose();
    }
    super.dispose();
  }
}
