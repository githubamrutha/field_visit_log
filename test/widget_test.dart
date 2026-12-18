import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_visit_log/main.dart';
import 'package:field_visit_log/services/sync_endpoint.dart';
import 'package:field_visit_log/services/visit_storage.dart';
import 'package:field_visit_log/services/visit_sync_controller.dart';

void main() {
  testWidgets('logs a visit offline, shows failed sync, and retries to synced',
      (WidgetTester tester) async {
    final storage = InMemoryVisitStorage();
    final endpoint = StubSyncEndpoint(
      initialCondition: NetworkCondition.offline,
      latency: Duration.zero,
    );
    final controller = VisitSyncController(
      storage: storage,
      endpoint: endpoint,
      baseRetryDelay: const Duration(seconds: 30),
    );
    await controller.initialize();

    await tester.pumpWidget(FieldVisitApp(controller: controller));
    await tester.pumpAndSettle();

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

    // Returned to Today's Visits; visit is saved and shows Sync failed offline.
    expect(find.text('Balaji Mini Mart'), findsOneWidget);
    expect(find.text('Shop Closed'), findsOneWidget);
    expect(find.textContaining('Sync failed'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    // Restore signal via the Online chip and watch automatic sync succeed.
    await tester.tap(find.byKey(const Key('network_online')));
    await tester.pumpAndSettle();

    expect(find.text('Synced'), findsOneWidget);
    expect(find.text('1/1 synced'), findsOneWidget);

    controller.dispose();
  });
}
