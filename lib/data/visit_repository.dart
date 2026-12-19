import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/visit.dart';

/// Persistence contract for locally stored visits and sync preferences.
abstract class VisitRepository {
  Future<List<Visit>> loadVisits();
  Future<void> saveVisits(List<Visit> visits);

  /// Optional persisted simulated network mode name (e.g. `online`, `offline`).
  Future<String?> loadNetworkMode();
  Future<void> saveNetworkMode(String mode);
}

/// Simple JSON-backed store using [SharedPreferences].
///
/// Works on Android, iOS, desktop, and web with zero native database setup,
/// and survives app restarts reliably. For thousands of visits or rich
/// querying, swap this implementation for SQLite / Drift.
class SharedPreferencesVisitRepository implements VisitRepository {
  SharedPreferencesVisitRepository(this._prefs);

  static const String visitsKey = 'field_visits_v1';
  static const String networkModeKey = 'simulated_network_mode_v1';

  final SharedPreferences _prefs;

  static Future<SharedPreferencesVisitRepository> create() async {
    final prefs = await SharedPreferences.getInstance();
    return SharedPreferencesVisitRepository(prefs);
  }

  @override
  Future<List<Visit>> loadVisits() async {
    final raw = _prefs.getString(visitsKey);
    if (raw == null || raw.isEmpty) {
      return [];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return [];
      }
      final visits = <Visit>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          visits.add(Visit.fromJson(item));
        } else if (item is Map) {
          visits.add(Visit.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      return visits;
    } on FormatException {
      // Never crash on startup if stored JSON is corrupted; callers keep going.
      return [];
    }
  }

  @override
  Future<void> saveVisits(List<Visit> visits) async {
    final payload = jsonEncode(visits.map((v) => v.toJson()).toList());
    final saved = await _prefs.setString(visitsKey, payload);
    if (!saved) {
      throw StateError('Failed to persist visits to local storage.');
    }
  }

  @override
  Future<String?> loadNetworkMode() async {
    return _prefs.getString(networkModeKey);
  }

  @override
  Future<void> saveNetworkMode(String mode) async {
    await _prefs.setString(networkModeKey, mode);
  }
}
