import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_visit_log/main.dart';
import 'package:field_visit_log/services/connectivity_service.dart';
import 'package:field_visit_log/services/sync_endpoint.dart';
import 'package:field_visit_log/services/visit_storage.dart';
import 'package:field_visit_log/services/visit_sync_controller.dart';

void main() {
  testWidgets('logs a visit offline, stays pending, and syncs when online',
      (WidgetTester tester) async {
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

    await tester.pumpWidget(FieldVisitApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Offline • No internet connection'), findsOneWidget);
    expect(find.text('No visits logged today'), findsOneWidget);

    // Open the Log Visit screen.
    await tester.tap(find.text('Log First Visit'));
    await tester.pumpAndSettle();

    // Fill out shop name, outcome, and note.
    await tester.enterText(
      find.byKey(const Key('shop_name_field')),
      'Balaji Mini Mart',
    );
    await tester.tap(find.byKey(const Key('outcome_shopClosed')));
    await tester.enterText(
      find.byKey(const Key('note_field')),
      'Shutter down for lunch, revisit at 3 PM',
    );
    await tester.ensureVisible(find.byKey(const Key('sample_photo_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sample_photo_button')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('save_visit_button')));
    await tester.tap(find.byKey(const Key('save_visit_button')));
    await tester.pumpAndSettle();

    // Returned to Today's Visits; visit stays queued offline (never marked Synced).
    expect(find.text('Balaji Mini Mart'), findsOneWidget);
    expect(find.text('Shop Closed'), findsOneWidget);
    expect(find.text('Pending sync'), findsOneWidget);
    expect(find.text('Saved locally • Waiting for internet'), findsOneWidget);
    expect(find.text('0/1 synced'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(endpoint.serverReceivedIds, isEmpty);

    // Restore real internet connectivity and watch automatic sync succeed.
    connectivity.setOnline(true);
    await tester.pumpAndSettle();

    expect(find.text('Online • Connected'), findsOneWidget);
    expect(find.text('Synced'), findsOneWidget);
    expect(find.text('1/1 synced'), findsOneWidget);
    expect(endpoint.serverReceivedIds.length, 1);

    controller.dispose();
    connectivity.dispose();
  });
}
