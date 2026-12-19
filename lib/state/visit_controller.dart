import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/sync_client.dart';
import '../data/visit_repository.dart';
import '../models/visit.dart';

typedef RetryScheduler = void Function(Duration delay, void Function() callback);
typedef Clock = DateTime Function();

/// Coordinates local-first persistence, sync queueing, and retry backoff.
///
/// Key guarantees:
/// 1. Every new visit is written to [VisitRepository] before any sync attempt.
/// 2. Visits stuck in `syncing` after an abrupt app kill are reset to `pending`
///    on startup so nothing is orphaned.
/// 3. Failed uploads retry automatically with exponential backoff up to
///    [maxRetries] attempts, then stay visibly `failed` until manually retried
///    or connectivity returns.
/// 4. At most one sync loop runs at a time; concurrent triggers coalesce cleanly.
class VisitController extends ChangeNotifier {
  VisitController({
    required this._repository,
    required this._syncClient,
    this.maxRetries = 3,
    this.baseBackoff = const Duration(seconds: 2),
    this._retryScheduler,
    Clock? clock,
  }) : _clock = clock ?? DateTime.now;

  final VisitRepository _repository;
  final VisitSyncClient _syncClient;
  final int maxRetries;
  final Duration baseBackoff;
  final RetryScheduler? _retryScheduler;
  final Clock _clock;

  final List<Visit> _visits = <Visit>[];
  final Set<Timer> _activeTimers = <Timer>{};

  bool _isLoading = false;
  bool _isSyncing = false;
  bool _syncRequestedWhileRunning = false;
  bool _disposed = false;
  String? _storageError;
  SimulatedNetworkMode _networkMode = SimulatedNetworkMode.online;

  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  String? get storageError => _storageError;
  SimulatedNetworkMode get networkMode => _networkMode;

  /// All visits stored on device, newest first.
  List<Visit> get allVisits => List.unmodifiable(_visits);

  /// Visits recorded on the current local calendar day, newest first.
  List<Visit> get todayVisits {
    final now = _clock();
    return List.unmodifiable(
      _visits.where((visit) => isSameLocalDay(visit.createdAt, now)),
    );
  }

  /// Count of unsynced visits from earlier days so older records stay visible.
  int get earlierUnsyncedCount {
    final now = _clock();
    return _visits
        .where(
          (visit) => !isSameLocalDay(visit.createdAt, now) && !visit.isSynced,
        )
        .length;
  }

  int get pendingCount => _visits.where((v) => v.syncStatus == SyncStatus.pending).length;
  int get failedCount => _visits.where((v) => v.syncStatus == SyncStatus.failed).length;
  int get syncedTodayCount => todayVisits.where((v) => v.isSynced).length;
  int get unsyncedCount => _visits.where((v) => !v.isSynced).length;

  /// Loads persisted visits and simulated network state, recovering any visits
  /// left in `syncing` by an earlier crash or force-quit.
  Future<void> load() async {
    _isLoading = true;
    _storageError = null;
    _safeNotify();

    try {
      final savedMode = await _repository.loadNetworkMode();
      _networkMode = SimulatedNetworkMode.fromName(savedMode);
      _applyNetworkModeToStub();

      final loaded = await _repository.loadVisits();
      var recoveredAny = false;
      final normalized = loaded.map((visit) {
        if (visit.syncStatus == SyncStatus.syncing) {
          recoveredAny = true;
          return visit.copyWith(syncStatus: SyncStatus.pending);
        }
        return visit;
      }).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      _visits
        ..clear()
        ..addAll(normalized);

      if (recoveredAny) {
        await _persist();
      }
    } catch (error) {
      _storageError = 'Could not load saved visits: $error';
    } finally {
      _isLoading = false;
      _safeNotify();
    }

    // Attempt to flush any queued visits on launch if online/flaky.
    if (_networkMode != SimulatedNetworkMode.offline &&
        _visits.any((v) => v.syncStatus == SyncStatus.pending)) {
      unawaited(syncPending());
    }
  }

  /// Saves a new visit locally first, then kicks off a background sync attempt.
  Future<Visit> logVisit({
    required String shopName,
    required VisitOutcome outcome,
    required String note,
    String? photoPath,
  }) async {
    final now = _clock();
    final visit = Visit(
      id: Visit.generateId(now: now),
      shopName: shopName.trim(),
      outcome: outcome,
      note: note.trim(),
      createdAt: now,
      photoPath: photoPath,
      syncStatus: SyncStatus.pending,
    );

    _visits.insert(0, visit);
    _storageError = null;
    _safeNotify();

    try {
      await _persist();
    } catch (error) {
      _visits.removeWhere((v) => v.id == visit.id);
      _storageError = 'Could not save visit locally: $error';
      _safeNotify();
      rethrow;
    }

    // Always return promptly to the UI; syncing happens asynchronously.
    unawaited(syncPending());
    return visit;
  }

  /// Switches the simulated network mode used by [StubSyncClient].
  ///
  /// Moving from `offline` to `online` or `flaky` immediately re-queues
  /// previously failed visits before notifying listeners so the UI never
  /// flashes a stale "need retry" state while recovery begins.
  Future<void> setNetworkMode(SimulatedNetworkMode mode) async {
    final wasOffline = _networkMode == SimulatedNetworkMode.offline;
    _networkMode = mode;
    _applyNetworkModeToStub();

    final shouldAutoRetry = wasOffline && mode != SimulatedNetworkMode.offline;
    if (shouldAutoRetry && _requeueFailedVisits()) {
      await _persist();
    }
    _safeNotify();

    await _repository.saveNetworkMode(mode.name);

    if (shouldAutoRetry) {
      await syncPending();
    }
  }

  /// Resets all failed visits back to `pending` and triggers a sync pass.
  Future<void> retryAll() async {
    if (_requeueFailedVisits()) {
      await _persist();
      _safeNotify();
    }
    await syncPending();
  }

  bool _requeueFailedVisits() {
    var changed = false;
    for (var i = 0; i < _visits.length; i++) {
      final visit = _visits[i];
      if (visit.syncStatus == SyncStatus.failed) {
        _visits[i] = visit.copyWith(
          syncStatus: SyncStatus.pending,
          syncAttempts: 0,
          clearLastError: true,
        );
        changed = true;
      }
    }
    return changed;
  }

  /// Manually retries a single failed or pending visit.
  Future<void> retryVisit(String visitId) async {
    final index = _visits.indexWhere((v) => v.id == visitId);
    if (index == -1) return;

    final visit = _visits[index];
    if (visit.isSynced) return;

    _visits[index] = visit.copyWith(
      syncStatus: SyncStatus.pending,
      syncAttempts: 0,
      clearLastError: true,
    );
    await _persist();
    _safeNotify();

    await syncPending();
  }

  /// Syncs all currently pending visits in oldest-first order (FIFO queue).
  Future<void> syncPending() async {
    if (_disposed) return;

    if (_isSyncing) {
      _syncRequestedWhileRunning = true;
      return;
    }

    _isSyncing = true;
    _safeNotify();

    try {
      do {
        _syncRequestedWhileRunning = false;

        final queueIds = _visits
            .where((v) => v.syncStatus == SyncStatus.pending)
            .toList()
            .reversed
            .map((v) => v.id)
            .toList();

        for (final id in queueIds) {
          if (_disposed) break;
          await _syncOne(id);
        }
      } while (_syncRequestedWhileRunning && !_disposed);
    } finally {
      _isSyncing = false;
      _safeNotify();
    }
  }

  Future<void> _syncOne(String visitId) async {
    final index = _visits.indexWhere((v) => v.id == visitId);
    if (index == -1) return;

    final current = _visits[index];
    if (current.syncStatus != SyncStatus.pending) return;

    final attempt = current.syncAttempts + 1;
    final syncingVisit = current.copyWith(
      syncStatus: SyncStatus.syncing,
      syncAttempts: attempt,
      clearLastError: true,
    );
    _visits[index] = syncingVisit;
    await _persist();
    _safeNotify();

    try {
      await _syncClient.uploadVisit(syncingVisit);
      _updateVisit(
        visitId,
        (visit) => visit.copyWith(
          syncStatus: SyncStatus.synced,
          syncedAt: _clock(),
          clearLastError: true,
        ),
      );
      await _persist();
      _safeNotify();
    } catch (error) {
      final message = _friendlyError(error);
      final canAutoRetry =
          _networkMode != SimulatedNetworkMode.offline && attempt < maxRetries;

      _updateVisit(
        visitId,
        (visit) => visit.copyWith(
          syncStatus: canAutoRetry ? SyncStatus.pending : SyncStatus.failed,
          lastError: message,
        ),
      );
      await _persist();
      _safeNotify();

      if (canAutoRetry && !_disposed) {
        final delay = backoffDelayForAttempt(attempt);
        _scheduleRetry(delay, () {
          if (!_disposed && _networkMode != SimulatedNetworkMode.offline) {
            unawaited(syncPending());
          }
        });
      }
    }
  }

  /// Calculates exponential backoff delay for a 1-indexed failed [attempt].
  Duration backoffDelayForAttempt(int attempt) {
    final exponent = (attempt - 1).clamp(0, 6);
    return baseBackoff * (1 << exponent);
  }

  void _scheduleRetry(Duration delay, void Function() callback) {
    if (_retryScheduler != null) {
      _retryScheduler(delay, callback);
      return;
    }

    late final Timer timer;
    timer = Timer(delay, () {
      _activeTimers.remove(timer);
      callback();
    });
    _activeTimers.add(timer);
  }

  void _updateVisit(String visitId, Visit Function(Visit) transform) {
    final index = _visits.indexWhere((v) => v.id == visitId);
    if (index != -1) {
      _visits[index] = transform(_visits[index]);
    }
  }

  void _applyNetworkModeToStub() {
    final client = _syncClient;
    if (client is StubSyncClient) {
      client.mode = _networkMode;
    }
  }

  String _friendlyError(Object error) {
    if (error is SyncException) {
      return error.message;
    }
    return 'Sync failed. Will retry when signal returns.';
  }

  Future<void> _persist() => _repository.saveVisits(_visits);

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _activeTimers) {
      timer.cancel();
    }
    _activeTimers.clear();
    super.dispose();
  }
}
