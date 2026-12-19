import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:works_without_signal/data/sync_client.dart';
import 'package:works_without_signal/data/visit_repository.dart';
import 'package:works_without_signal/main.dart';
import 'package:works_without_signal/state/visit_controller.dart';

Future<VisitController> _createController() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final controller = VisitController(
    repository: SharedPreferencesVisitRepository(prefs),
    syncClient: StubSyncClient(latency: Duration.zero),
  );
  await controller.load();
  return controller;
}

void main() {
  testWidgets('logs a visit online and shows synced badge', (tester) async {
    final controller = await _createController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(FieldVisitsApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('No visits logged yet today'), findsOneWidget);

    await tester.tap(find.text('Log visit'));
    await tester.pumpAndSettle();

    // Validation catches empty shop name.
    await tester.tap(find.text('Save visit'));
    await tester.pump();
    expect(find.text('Enter the shop name.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Shop name'),
      'Green Leaf Grocer',
    );
    await tester.tap(find.text('Follow-up needed'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Note'),
      'Ask manager about seasonal bundle',
    );

    await tester.tap(find.text('Save visit'));
    await tester.pumpAndSettle();

    expect(find.text('Green Leaf Grocer'), findsOneWidget);
    expect(find.textContaining('Follow-up needed'), findsOneWidget);
    expect(find.text('Ask manager about seasonal bundle'), findsOneWidget);
    expect(find.text('Synced'), findsOneWidget);
  });

  testWidgets('saves visit offline and auto-syncs when back online', (
    tester,
  ) async {
    final controller = await _createController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(FieldVisitsApp(controller: controller));
    await tester.pumpAndSettle();

    // Switch simulated network to Offline.
    await tester.tap(find.text('Offline'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Log visit'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Offline mode:'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Shop name'),
      'Blue Anchor Bakery',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Note'),
      'No signal inside basement shop',
    );

    await tester.tap(find.text('Save visit'));
    await tester.pumpAndSettle();

    expect(find.text('Blue Anchor Bakery'), findsOneWidget);
    expect(find.text('Not synced'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    // Signal returns -> automatically syncs queued visit.
    await tester.tap(find.text('Online'));
    await tester.pumpAndSettle();

    expect(find.text('Synced'), findsOneWidget);
    expect(find.text('All visits backed up'), findsOneWidget);
  });
}
