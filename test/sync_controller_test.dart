import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:works_without_signal/data/sync_client.dart';
import 'package:works_without_signal/data/visit_repository.dart';
import 'package:works_without_signal/models/visit.dart';
import 'package:works_without_signal/state/visit_controller.dart';

class _FakeSyncClient implements VisitSyncClient {
  _FakeSyncClient({this.failuresBeforeSuccess = 0});

  int failuresBeforeSuccess;
  int calls = 0;
  final List<String> receivedIds = <String>[];

  @override
  Future<void> uploadVisit(Visit visit) async {
    calls++;
    receivedIds.add(visit.id);
    if (failuresBeforeSuccess > 0) {
      failuresBeforeSuccess--;
      throw const SyncException('Simulated network drop');
    }
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('saves visit locally and keeps it after simulated app restart', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = SharedPreferencesVisitRepository(prefs);
    final now = DateTime(2026, 12, 19, 10, 30);

    // First session: offline so visit stays unsynced on disk.
    final firstController = VisitController(
      repository: repo,
      syncClient: StubSyncClient(latency: Duration.zero),
      clock: () => now,
    );
    await firstController.load();
    await firstController.setNetworkMode(SimulatedNetworkMode.offline);
    await firstController.logVisit(
      shopName: 'Sunrise Grocery',
      outcome: VisitOutcome.orderPlaced,
      note: 'Needs 2 cases of oil',
    );
    await Future<void>.delayed(Duration.zero);

    expect(firstController.todayVisits.length, 1);
    expect(firstController.todayVisits.first.syncStatus, SyncStatus.failed);
    firstController.dispose();

    // Second session: brand-new controller simulates restarting the app.
    final restartedRepo = SharedPreferencesVisitRepository(prefs);
    final restartedController = VisitController(
      repository: restartedRepo,
      syncClient: StubSyncClient(latency: Duration.zero),
      clock: () => now,
    );
    await restartedController.load();

    expect(restartedController.networkMode, SimulatedNetworkMode.offline);
    expect(restartedController.todayVisits.length, 1);
    expect(restartedController.todayVisits.first.shopName, 'Sunrise Grocery');
    expect(restartedController.todayVisits.first.note, 'Needs 2 cases of oil');
    expect(restartedController.todayVisits.first.syncStatus, SyncStatus.failed);

    // Returning online immediately re-queues failed visits before notifying,
    // avoiding a stale "need retry" flash while auto-sync starts.
    final seenFailedCountsAfterOnline = <int>[];
    void listener() {
      if (restartedController.networkMode == SimulatedNetworkMode.online) {
        seenFailedCountsAfterOnline.add(restartedController.failedCount);
      }
    }

    restartedController.addListener(listener);
    await restartedController.setNetworkMode(SimulatedNetworkMode.online);
    await Future<void>.delayed(Duration.zero);
    restartedController.removeListener(listener);

    expect(seenFailedCountsAfterOnline, isNotEmpty);
    expect(seenFailedCountsAfterOnline.every((count) => count == 0), isTrue);
    expect(restartedController.todayVisits.first.syncStatus, SyncStatus.synced);
    restartedController.dispose();
  });

  test('retries transient failures with exponential backoff until synced', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = SharedPreferencesVisitRepository(prefs);
    final client = _FakeSyncClient(failuresBeforeSuccess: 2);
    final scheduledDelays = <Duration>[];
    final scheduledCallbacks = <void Function()>[];

    final controller = VisitController(
      repository: repo,
      syncClient: client,
      maxRetries: 3,
      baseBackoff: const Duration(seconds: 2),
      retryScheduler: (delay, callback) {
        scheduledDelays.add(delay);
        scheduledCallbacks.add(callback);
      },
    );
    await controller.load();

    await controller.logVisit(
      shopName: 'Metro Bakery',
      outcome: VisitOutcome.followUp,
      note: 'Check display stand next week',
    );
    await Future<void>.delayed(Duration.zero);

    // First attempt failed -> scheduled retry after 2s.
    expect(client.calls, 1);
    expect(scheduledDelays, [const Duration(seconds: 2)]);
    expect(controller.todayVisits.first.syncStatus, SyncStatus.pending);
    expect(controller.todayVisits.first.syncAttempts, 1);

    // Run first scheduled retry -> fails again -> scheduled retry after 4s.
    scheduledCallbacks.removeAt(0)();
    await Future<void>.delayed(Duration.zero);

    expect(client.calls, 2);
    expect(scheduledDelays, [
      const Duration(seconds: 2),
      const Duration(seconds: 4),
    ]);
    expect(controller.todayVisits.first.syncStatus, SyncStatus.pending);
    expect(controller.todayVisits.first.syncAttempts, 2);

    // Run second scheduled retry -> succeeds on attempt 3 with same visit ID.
    scheduledCallbacks.removeAt(0)();
    await Future<void>.delayed(Duration.zero);

    expect(client.calls, 3);
    expect(client.receivedIds.toSet().length, 1);
    expect(controller.todayVisits.first.syncStatus, SyncStatus.synced);
    controller.dispose();
  });

  test('marks visit failed after max retries and recovers on manual retry', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = SharedPreferencesVisitRepository(prefs);
    final client = _FakeSyncClient(failuresBeforeSuccess: 5);
    final pendingCallbacks = <void Function()>[];

    final controller = VisitController(
      repository: repo,
      syncClient: client,
      maxRetries: 2,
      retryScheduler: (_, callback) => pendingCallbacks.add(callback),
    );
    await controller.load();

    final visit = await controller.logVisit(
      shopName: 'Hillside Pharmacy',
      outcome: VisitOutcome.noOrder,
      note: 'Owner asked to return Monday',
    );
    await Future<void>.delayed(Duration.zero);

    // Attempt 1 failed, retry scheduled.
    expect(controller.todayVisits.first.syncStatus, SyncStatus.pending);
    pendingCallbacks.removeAt(0)();
    await Future<void>.delayed(Duration.zero);

    // Attempt 2 hit maxRetries -> failed, no more automatic retries queued.
    expect(client.calls, 2);
    expect(pendingCallbacks, isEmpty);
    expect(controller.todayVisits.first.syncStatus, SyncStatus.failed);
    expect(controller.failedCount, 1);

    // Network recovers; manual retry clears error and syncs cleanly.
    client.failuresBeforeSuccess = 0;
    await controller.retryVisit(visit.id);

    expect(controller.todayVisits.first.syncStatus, SyncStatus.synced);
    expect(controller.todayVisits.first.lastError, isNull);
    expect(controller.failedCount, 0);
    controller.dispose();
  });

  test('recovers visits left in syncing state after a crash', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = SharedPreferencesVisitRepository(prefs);
    final now = DateTime(2026, 12, 19, 14, 0);

    await repo.saveVisits([
      Visit(
        id: 'v_crashed',
        shopName: 'Canal Hardware',
        outcome: VisitOutcome.newLead,
        note: 'Left mid-upload',
        createdAt: now,
        syncStatus: SyncStatus.syncing,
        syncAttempts: 1,
      ),
    ]);

    final controller = VisitController(
      repository: repo,
      syncClient: StubSyncClient(latency: Duration.zero),
      clock: () => now,
    );
    await controller.load();
    await Future<void>.delayed(Duration.zero);

    expect(controller.todayVisits.length, 1);
    expect(controller.todayVisits.first.syncStatus, SyncStatus.synced);
    controller.dispose();
  });

  test('filters todayVisits by local day while counting earlier unsynced', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = SharedPreferencesVisitRepository(prefs);
    final now = DateTime(2026, 12, 19, 16, 0);

    await repo.saveNetworkMode(SimulatedNetworkMode.offline.name);
    await repo.saveVisits([
      Visit(
        id: 'v_yesterday',
        shopName: 'Old Market',
        outcome: VisitOutcome.shopClosed,
        note: 'Closed early',
        createdAt: DateTime(2026, 12, 18, 17, 0),
        syncStatus: SyncStatus.failed,
      ),
      Visit(
        id: 'v_today',
        shopName: 'New Corner Shop',
        outcome: VisitOutcome.orderPlaced,
        note: 'Confirmed delivery',
        createdAt: DateTime(2026, 12, 19, 9, 15),
        syncStatus: SyncStatus.pending,
      ),
    ]);

    final controller = VisitController(
      repository: repo,
      syncClient: StubSyncClient(latency: Duration.zero),
      clock: () => now,
    );
    await controller.load();

    expect(controller.todayVisits.map((v) => v.id), ['v_today']);
    expect(controller.earlierUnsyncedCount, 1);
    controller.dispose();
  });

  test('StubSyncClient deduplicates repeated uploads by visit ID', () async {
    final stub = StubSyncClient(latency: Duration.zero);
    final visit = Visit(
      id: 'v_same',
      shopName: 'Corner Tea Stall',
      outcome: VisitOutcome.orderPlaced,
      note: 'Repeat upload test',
      createdAt: DateTime(2026, 12, 19, 11, 0),
    );

    await stub.uploadVisit(visit);
    await stub.uploadVisit(visit);

    expect(stub.acceptedCount, 1);
  });
}
