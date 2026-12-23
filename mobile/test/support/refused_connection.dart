import 'dart:io';

import 'package:http/http.dart' as http;

/// Widget tests answer every real request themselves.
class RealHttp extends HttpOverrides {}

/// A port of this machine nobody listens on.
Future<int> closedPort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

/// What the http package throws while the server is off. For `setUpAll`, as it
/// takes a real request.
Future<Object> refusedConnection() => HttpOverrides.runWithHttpOverrides(() async {
      final url = Uri.parse('http://127.0.0.1:${await closedPort()}/');
      try {
        await http.post(url, body: 'x');
      } catch (error) {
        return error;
      }
      throw StateError('Something listens on $url');
    }, RealHttp());
