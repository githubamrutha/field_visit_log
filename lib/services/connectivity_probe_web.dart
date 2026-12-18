// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:html' as html;

/// Checks browser online status when running on Flutter Web.
Future<bool> probeInternetReachability() async {
  return html.window.navigator.onLine ?? true;
}
