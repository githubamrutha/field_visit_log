/// Fallback connectivity probe when neither `dart:io` nor `dart:html` applies.
Future<bool> probeInternetReachability() async => false;
