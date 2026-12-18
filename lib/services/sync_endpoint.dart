import '../models/visit.dart';

/// Exception thrown when uploading a visit to the remote endpoint fails.
class SyncException implements Exception {
  const SyncException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Remote endpoint contract for uploading a locally saved [Visit].
abstract class VisitSyncEndpoint {
  Future<void> uploadVisit(Visit visit);
}

/// Local stub representing a remote backend with idempotent visit ID tracking.
///
/// Only called once [VisitSyncController] confirms real internet connectivity.
class StubSyncEndpoint implements VisitSyncEndpoint {
  StubSyncEndpoint({
    this.latency = const Duration(milliseconds: 450),
    this.onUpload,
  });

  final Duration latency;

  /// Optional callback for tests to inject transient upload failures.
  final Future<void> Function(Visit visit)? onUpload;

  final Set<String> _serverReceivedIds = <String>{};

  /// Exposed for diagnostics/tests to verify idempotent server receipts.
  Set<String> get serverReceivedIds =>
      Set<String>.unmodifiable(_serverReceivedIds);

  @override
  Future<void> uploadVisit(Visit visit) async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }

    if (onUpload != null) {
      await onUpload!(visit);
    }

    // Idempotent insert by client-generated visit ID.
    _serverReceivedIds.add(visit.id);
  }
}
