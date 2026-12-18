import 'package:flutter_test/flutter_test.dart';

import 'package:field_visit_log/models/visit.dart';
import 'package:field_visit_log/services/sync_endpoint.dart';
import 'package:field_visit_log/services/visit_storage.dart';
import 'package:field_visit_log/services/visit_sync_controller.dart';

void main() {
  group('VisitSyncController offline persistence & retry', () {
    test('persists visit locally when offline and survives simulated restart',
        () async {
      final storage = InMemoryVisitStorage();
      final offlineEndpoint = StubSyncEndpoint(
        initialCondition: NetworkCondition.offline,
        latency: Duration.zero,
      );

      final firstSession = VisitSyncController(
        storage: storage,
        endpoint: offlineEndpoint,
        baseRetryDelay: const Duration(seconds: 10),
      );
      await firstSession.initialize();

      await firstSession.addVisit(
        shopName: 'Anand Kirana',
        outcome: VisitOutcome.orderPlaced,
        note: '2 boxes tea powder',
      );
      // Allow unawaited syncPending() attempt to complete and record failure.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(firstSession.todayVisits.length, 1);
      expect(firstSession.todayVisits.first.syncStatus, SyncStatus.failed);
      expect(firstSession.todayVisits.first.retryCount, 1);
      firstSession.dispose();

      // Simulate cold app restart with a fresh controller reading the same storage.
      final secondSession = VisitSyncController(
        storage: storage,
        endpoint: StubSyncEndpoint(
          initialCondition: NetworkCondition.offline,
          latency: Duration.zero,
        ),
        baseRetryDelay: const Duration(seconds: 10),
      );
      await secondSession.initialize();

      expect(secondSession.todayVisits.length, 1);
      final restored = secondSession.todayVisits.first;
      expect(restored.shopName, 'Anand Kirana');
      expect(restored.outcome, VisitOutcome.orderPlaced);
      expect(restored.note, '2 boxes tea powder');
      expect(restored.syncStatus, SyncStatus.failed);
      expect(restored.retryCount, 1);
      secondSession.dispose();
    });

    test('retries with exponential backoff and succeeds when signal returns',
        () async {
      final storage = InMemoryVisitStorage();
      final endpoint = StubSyncEndpoint(
        initialCondition: NetworkCondition.offline,
        latency: Duration.zero,
      );
      final now = DateTime(2026, 12, 18, 10, 0);

      final controller = VisitSyncController(
        storage: storage,
        endpoint: endpoint,
        baseRetryDelay: const Duration(milliseconds: 40),
        maxRetryDelay: const Duration(milliseconds: 200),
        clock: () => now,
      );
      await controller.initialize();

      expect(controller.computeBackoff(1), const Duration(milliseconds: 40));
      expect(controller.computeBackoff(2), const Duration(milliseconds: 80));
      expect(controller.computeBackoff(3), const Duration(milliseconds: 160));
      expect(controller.computeBackoff(4), const Duration(milliseconds: 200));

      final created = await controller.addVisit(
        shopName: 'Sunrise Bakery',
        outcome: VisitOutcome.followUp,
        note: 'Check bread shelf tomorrow',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.todayVisits.first.syncStatus, SyncStatus.failed);
      expect(controller.todayVisits.first.lastError, 'No cellular signal');
      expect(endpoint.serverReceivedIds, isEmpty);

      // Signal comes back online -> automatically triggers retryAllNow().
      controller.setNetworkCondition(NetworkCondition.online);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(controller.todayVisits.first.syncStatus, SyncStatus.synced);
      expect(controller.todayVisits.first.syncedAt, isNotNull);
      expect(endpoint.serverReceivedIds, contains(created.id));
      controller.dispose();
    });

    test('recovers visits left in syncing state after an interrupted restart',
        () async {
      final stuckVisit = Visit(
        id: 'stuck-1',
        shopName: 'Corner Hardware',
        outcome: VisitOutcome.noOrder,
        note: 'Still well stocked',
        createdAt: DateTime.now(),
        syncStatus: SyncStatus.syncing,
      );
      final storage = InMemoryVisitStorage(<Visit>[stuckVisit]);
      final endpoint = StubSyncEndpoint(
        initialCondition: NetworkCondition.online,
        latency: Duration.zero,
      );

      final controller = VisitSyncController(
        storage: storage,
        endpoint: endpoint,
      );
      await controller.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.todayVisits.single.syncStatus, SyncStatus.synced);
      expect(endpoint.serverReceivedIds, contains('stuck-1'));
      controller.dispose();
    });

    test('filters todayVisits to today while keeping older visits in storage',
        () async {
      final now = DateTime(2026, 12, 18, 14, 0);
      final yesterdayVisit = Visit(
        id: 'old-1',
        shopName: 'Yesterday Shop',
        outcome: VisitOutcome.shopClosed,
        note: 'Closed for festival',
        createdAt: DateTime(2026, 12, 17, 16, 0),
        syncStatus: SyncStatus.synced,
      );
      final todayVisit = Visit(
        id: 'new-1',
        shopName: 'Today Shop',
        outcome: VisitOutcome.orderPlaced,
        note: 'Ordered 3 cases',
        createdAt: DateTime(2026, 12, 18, 9, 30),
        syncStatus: SyncStatus.synced,
      );

      final storage =
          InMemoryVisitStorage(<Visit>[yesterdayVisit, todayVisit]);
      final controller = VisitSyncController(
        storage: storage,
        endpoint: StubSyncEndpoint(
          initialCondition: NetworkCondition.online,
          latency: Duration.zero,
        ),
        clock: () => now,
      );
      await controller.initialize();

      expect(controller.allVisits.length, 2);
      expect(controller.todayVisits.length, 1);
      expect(controller.todayVisits.single.shopName, 'Today Shop');
      controller.dispose();
    });
  });
}
