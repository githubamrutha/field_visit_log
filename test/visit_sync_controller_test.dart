import 'package:flutter_test/flutter_test.dart';

import 'package:field_visit_log/models/visit.dart';
import 'package:field_visit_log/services/connectivity_service.dart';
import 'package:field_visit_log/services/sync_endpoint.dart';
import 'package:field_visit_log/services/visit_storage.dart';
import 'package:field_visit_log/services/visit_sync_controller.dart';

void main() {
  group('VisitSyncController offline persistence & retry', () {
    test('persists visit locally when offline and survives simulated restart',
        () async {
      final storage = InMemoryVisitStorage();
      final endpoint = StubSyncEndpoint(latency: Duration.zero);
      final connectivity = FakeConnectivityMonitor(initialOnline: false);

      final firstSession = VisitSyncController(
        storage: storage,
        endpoint: endpoint,
        connectivity: connectivity,
        offlineRecheckInterval: Duration.zero,
      );
      await firstSession.initialize();

      await firstSession.addVisit(
        shopName: 'Anand Kirana',
        outcome: VisitOutcome.orderPlaced,
        note: '2 boxes tea powder',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(firstSession.isOnline, isFalse);
      expect(firstSession.todayVisits.length, 1);
      expect(firstSession.todayVisits.first.syncStatus, SyncStatus.pending);
      expect(endpoint.serverReceivedIds, isEmpty);
      firstSession.dispose();

      // Simulate cold app restart while still offline.
      final secondSession = VisitSyncController(
        storage: storage,
        endpoint: endpoint,
        connectivity: FakeConnectivityMonitor(initialOnline: false),
        offlineRecheckInterval: Duration.zero,
      );
      await secondSession.initialize();

      expect(secondSession.isOnline, isFalse);
      expect(secondSession.todayVisits.length, 1);
      final restored = secondSession.todayVisits.first;
      expect(restored.shopName, 'Anand Kirana');
      expect(restored.outcome, VisitOutcome.orderPlaced);
      expect(restored.note, '2 boxes tea powder');
      expect(restored.syncStatus, SyncStatus.pending);
      expect(endpoint.serverReceivedIds, isEmpty);
      secondSession.dispose();
      connectivity.dispose();
    });

    test('auto-syncs queued offline visits when internet returns', () async {
      final storage = InMemoryVisitStorage();
      final endpoint = StubSyncEndpoint(latency: Duration.zero);
      final connectivity = FakeConnectivityMonitor(initialOnline: false);

      final controller = VisitSyncController(
        storage: storage,
        endpoint: endpoint,
        connectivity: connectivity,
        offlineRecheckInterval: Duration.zero,
      );
      await controller.initialize();

      final created = await controller.addVisit(
        shopName: 'Sunrise Bakery',
        outcome: VisitOutcome.followUp,
        note: 'Check bread shelf tomorrow',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.todayVisits.first.syncStatus, SyncStatus.pending);
      expect(endpoint.serverReceivedIds, isEmpty);

      // Device regains internet -> automatically triggers sync.
      connectivity.setOnline(true);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(controller.isOnline, isTrue);
      expect(controller.todayVisits.first.syncStatus, SyncStatus.synced);
      expect(controller.todayVisits.first.syncedAt, isNotNull);
      expect(endpoint.serverReceivedIds, contains(created.id));
      controller.dispose();
      connectivity.dispose();
    });

    test('retries transient server errors with exponential backoff', () async {
      final storage = InMemoryVisitStorage();
      var failNextUpload = true;
      final endpoint = StubSyncEndpoint(
        latency: Duration.zero,
        onUpload: (_) async {
          if (failNextUpload) {
            failNextUpload = false;
            throw const SyncException('Server busy (503)');
          }
        },
      );
      final connectivity = FakeConnectivityMonitor(initialOnline: true);

      final controller = VisitSyncController(
        storage: storage,
        endpoint: endpoint,
        connectivity: connectivity,
        baseRetryDelay: const Duration(milliseconds: 40),
        maxRetryDelay: const Duration(milliseconds: 200),
      );
      await controller.initialize();

      expect(controller.computeBackoff(1), const Duration(milliseconds: 40));
      expect(controller.computeBackoff(2), const Duration(milliseconds: 80));
      expect(controller.computeBackoff(3), const Duration(milliseconds: 160));
      expect(controller.computeBackoff(4), const Duration(milliseconds: 200));

      final created = await controller.addVisit(
        shopName: 'Metro Mart',
        outcome: VisitOutcome.orderPlaced,
        note: 'Ordered 5 packs',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.todayVisits.first.syncStatus, SyncStatus.failed);
      expect(controller.todayVisits.first.lastError, 'Server busy (503)');

      await Future<void>.delayed(const Duration(milliseconds: 70));

      expect(controller.todayVisits.first.syncStatus, SyncStatus.synced);
      expect(endpoint.serverReceivedIds, contains(created.id));
      controller.dispose();
      connectivity.dispose();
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
      final endpoint = StubSyncEndpoint(latency: Duration.zero);
      final connectivity = FakeConnectivityMonitor(initialOnline: true);

      final controller = VisitSyncController(
        storage: storage,
        endpoint: endpoint,
        connectivity: connectivity,
      );
      await controller.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.todayVisits.single.syncStatus, SyncStatus.synced);
      expect(endpoint.serverReceivedIds, contains('stuck-1'));
      controller.dispose();
      connectivity.dispose();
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
      final connectivity = FakeConnectivityMonitor(initialOnline: true);
      final controller = VisitSyncController(
        storage: storage,
        endpoint: StubSyncEndpoint(latency: Duration.zero),
        connectivity: connectivity,
        clock: () => now,
      );
      await controller.initialize();

      expect(controller.allVisits.length, 2);
      expect(controller.todayVisits.length, 1);
      expect(controller.todayVisits.single.shopName, 'Today Shop');
      controller.dispose();
      connectivity.dispose();
    });
  });
}
