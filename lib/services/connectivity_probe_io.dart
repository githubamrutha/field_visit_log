import 'dart:async';
import 'dart:io';

/// Verifies actual upstream internet reachability on mobile and desktop platforms.
Future<bool> probeInternetReachability({
  Duration timeout = const Duration(seconds: 3),
}) async {
  // Primary check: Android's lightweight 204 endpoint over HTTPS.
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client
        .getUrl(Uri.parse('https://clients3.google.com/generate_204'))
        .timeout(timeout);
    final response = await request.close().timeout(timeout);
    await response.drain<void>();
    if (response.statusCode >= 200 && response.statusCode < 400) {
      return true;
    }
  } catch (_) {
    // Fall through to TCP fallback in case Google endpoints are blocked.
  } finally {
    client.close(force: true);
  }

  // Fallback check: direct TCP handshake to Cloudflare DNS (1.1.1.1:53).
  Socket? socket;
  try {
    socket = await Socket.connect('1.1.1.1', 53, timeout: timeout);
    return true;
  } catch (_) {
    return false;
  } finally {
    socket?.destroy();
  }
}
