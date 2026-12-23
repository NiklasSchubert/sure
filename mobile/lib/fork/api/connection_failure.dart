import 'dart:io';

import 'package:http/http.dart' as http;

/// How long to wait for a connection, TLS included. Shorter than a request may
/// take, so that a server out of reach is told from one that does not answer.
const connectTimeout = Duration(seconds: 15);

/// Refused, or host or network down or unreachable.
const _unconnectedOnApple = {50, 51, 61, 64, 65};
const _unconnectedOnLinux = {100, 101, 111, 112, 113};

/// Beginnings of what `dart:io` says only while it connects.
const _connectingMessages = [
  'Failed host lookup',
  'Connection failed',
  'HTTP connection timed out',
];

/// What it says once a request was on its way, whatever the code.
const _connectedMessages = ['Write failed', 'Read failed'];

/// Whether a request failed with [error] before there was a connection to send
/// it on. False when in doubt, as for a reset connection.
bool isNeverSent(Object error) {
  // Later TLS failures are no HandshakeException
  if (error is HandshakeException) return true;
  // The http package's own exceptions implement it, too
  if (error is! SocketException) return false;
  if (_connectingMessages.any(error.message.startsWith)) return true;

  final isApple = Platform.isIOS || Platform.isMacOS;
  final unconnected = isApple ? _unconnectedOnApple : _unconnectedOnLinux;
  return unconnected.contains(error.osError?.errorCode) &&
      !_connectedMessages.any(error.message.startsWith);
}

/// The default client, with the [connectTimeout].
http.Client openHttpClient() =>
    HttpOverrides.runWithHttpOverrides(http.Client.new, _ConnectTimeout(HttpOverrides.current));

class _ConnectTimeout extends HttpOverrides {
  final HttpOverrides? _outer;

  _ConnectTimeout(this._outer);

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = _outer?.createHttpClient(context) ?? super.createHttpClient(context);
    return client..connectionTimeout = connectTimeout;
  }
}
