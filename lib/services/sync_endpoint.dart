import 'dart:math';

import '../models/visit.dart';

/// Simulated field connectivity states so reviewers and agents can test
/// offline queueing, flaky uploads, and automatic recovery.
enum NetworkCondition {
  online('Online', 'All syncs succeed'),
  flaky('Flaky (50%)', 'Drops ~50% of requests'),
  offline('No Signal', 'Saved locally, queued to sync');

  const NetworkCondition(this.label, this.description);
  final String label;
  final String description;
}

/// Exception thrown when uploading a visit to the remote stub fails.
class SyncException implements Exception {
  const SyncException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Remote endpoint contract for uploading a locally saved [Visit].
abstract class VisitSyncEndpoint {
  NetworkCondition get condition;
  set condition(NetworkCondition value);

  Future<void> uploadVisit(Visit visit);
}

/// Local stub simulating a flaky field API with idempotent visit ID tracking.
class StubSyncEndpoint implements VisitSyncEndpoint {
  StubSyncEndpoint({
    NetworkCondition initialCondition = NetworkCondition.online,
    this.latency = const Duration(milliseconds: 450),
    Random? random,
  })  : _condition = initialCondition,
        _random = random ?? Random();

  final Duration latency;
  final Random _random;
  final Set<String> _serverReceivedIds = <String>{};

  NetworkCondition _condition;

  @override
  NetworkCondition get condition => _condition;

  @override
  set condition(NetworkCondition value) {
    _condition = value;
  }

  /// Exposed for diagnostics/tests to verify idempotent server receipts.
  Set<String> get serverReceivedIds => Set<String>.unmodifiable(_serverReceivedIds);

  @override
  Future<void> uploadVisit(Visit visit) async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }

    switch (_condition) {
      case NetworkCondition.offline:
        throw const SyncException('No cellular signal');
      case NetworkCondition.flaky:
        if (_random.nextBool()) {
          throw const SyncException('Connection dropped (503)');
        }
        break;
      case NetworkCondition.online:
        break;
    }

    // Idempotent insert by client-generated visit ID.
    _serverReceivedIds.add(visit.id);
  }
}
