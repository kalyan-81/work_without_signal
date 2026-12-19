import 'dart:async';
import 'dart:math';

import '../models/visit.dart';

/// Simulated network condition used by the local sync stub so reviewers can
/// test offline saving, partial failures, and automatic recovery without
/// toggling device airplane mode.
enum SimulatedNetworkMode {
  online('Online', 'All syncs succeed'),
  flaky('Flaky', 'Drops ~50% of syncs'),
  offline('Offline', 'No signal');

  const SimulatedNetworkMode(this.label, this.description);

  final String label;
  final String description;

  static SimulatedNetworkMode fromName(String? name) {
    return SimulatedNetworkMode.values.firstWhere(
      (mode) => mode.name == name,
      orElse: () => SimulatedNetworkMode.online,
    );
  }
}

/// Exception thrown when a visit upload fails.
class SyncException implements Exception {
  const SyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Contract for uploading a single visit to a remote API or local stub.
abstract class VisitSyncClient {
  Future<void> uploadVisit(Visit visit);
}

/// Local stub endpoint that simulates field connectivity.
///
/// Tracks uploaded visit IDs in a set so retried uploads are idempotent.
class StubSyncClient implements VisitSyncClient {
  StubSyncClient({
    this.mode = SimulatedNetworkMode.online,
    this.latency = const Duration(milliseconds: 550),
    this.failureRate = 0.5,
    Random? random,
  }) : _random = random ?? Random();

  SimulatedNetworkMode mode;
  final Duration latency;
  final double failureRate;
  final Random _random;

  final Set<String> _serverAcceptedIds = <String>{};

  /// Number of unique visits accepted by the stub server in this session.
  int get acceptedCount => _serverAcceptedIds.length;

  @override
  Future<void> uploadVisit(Visit visit) async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }

    switch (mode) {
      case SimulatedNetworkMode.offline:
        throw const SyncException('No signal — saved on device.');
      case SimulatedNetworkMode.flaky:
        if (_random.nextDouble() < failureRate) {
          throw const SyncException('Connection dropped during upload.');
        }
      case SimulatedNetworkMode.online:
        break;
    }

    // Idempotent upsert keyed by client-generated visit ID.
    _serverAcceptedIds.add(visit.id);
  }
}
