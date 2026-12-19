import 'package:flutter/material.dart';

import 'data/sync_client.dart';
import 'data/visit_repository.dart';
import 'screens/today_visits_screen.dart';
import 'state/visit_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final repository = await SharedPreferencesVisitRepository.create();
  final syncClient = StubSyncClient();
  final controller = VisitController(
    repository: repository,
    syncClient: syncClient,
  );
  await controller.load();

  runApp(FieldVisitsApp(controller: controller));
}

class FieldVisitsApp extends StatelessWidget {
  const FieldVisitsApp({
    super.key,
    required this.controller,
  });

  final VisitController controller;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F6B66),
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: 'Field Visits',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF6F8F8),
        appBarTheme: AppBarTheme(
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          elevation: 0,
          scrolledUnderElevation: 1,
        ),
      ),
      home: TodayVisitsScreen(controller: controller),
    );
  }
}
