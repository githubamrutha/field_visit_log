import 'package:shared_preferences/shared_preferences.dart';

import '../models/visit.dart';

/// Persistence contract for locally stored shop visits.
abstract class VisitStorage {
  Future<List<Visit>> loadVisits();
  Future<void> saveVisits(List<Visit> visits);
}

/// Persists visits as JSON in [SharedPreferences] so records survive restarts
/// across Android, iOS, Desktop, and Web (`localStorage`).
class SharedPreferencesVisitStorage implements VisitStorage {
  SharedPreferencesVisitStorage({
    SharedPreferences? preferences,
    this.storageKey = defaultStorageKey,
  }) : _preferences = preferences;

  static const String defaultStorageKey = 'field_visit_log.visits.v1';

  final String storageKey;
  SharedPreferences? _preferences;

  Future<SharedPreferences> get _prefs async {
    return _preferences ??= await SharedPreferences.getInstance();
  }

  @override
  Future<List<Visit>> loadVisits() async {
    final prefs = await _prefs;
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return <Visit>[];
    }
    return Visit.decodeList(raw);
  }

  @override
  Future<void> saveVisits(List<Visit> visits) async {
    final prefs = await _prefs;
    await prefs.setString(storageKey, Visit.encodeList(visits));
  }
}

/// Lightweight in-memory storage implementation for unit and widget tests.
class InMemoryVisitStorage implements VisitStorage {
  InMemoryVisitStorage([List<Visit>? initialVisits])
      : _raw = Visit.encodeList(initialVisits ?? <Visit>[]);

  String _raw;

  @override
  Future<List<Visit>> loadVisits() async => Visit.decodeList(_raw);

  @override
  Future<void> saveVisits(List<Visit> visits) async {
    _raw = Visit.encodeList(visits);
  }
}
