import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:sure_mobile/fork/api/connection_failure.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/pending_duplicate_sheet.dart';
import 'package:sure_mobile/fork/strings/bills_strings.dart';
import 'package:sure_mobile/fork/strings/category_management_strings.dart';
import 'package:sure_mobile/fork/strings/family_export_strings.dart';
import 'package:sure_mobile/fork/strings/merchant_strings.dart';
import 'package:sure_mobile/fork/strings/pending_duplicate_strings.dart';
import 'package:sure_mobile/fork/strings/quick_categorize_strings.dart';
import 'package:sure_mobile/fork/strings/tag_strings.dart';
import 'package:sure_mobile/fork/strings/trade_strings.dart';
import 'package:sure_mobile/fork/strings/transaction_edit_strings.dart';
import 'package:sure_mobile/fork/strings/transfer_strings.dart';
import 'package:sure_mobile/fork/transfer_failure.dart';
import 'package:sure_mobile/services/api_config.dart';

import '../../support/refused_connection.dart';

class _RecordingHttp extends HttpOverrides {
  final clients = <HttpClient>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    clients.add(client);
    return client;
  }
}

void main() {
  Future<Object> errorOf(Future<Object?> Function() request) async {
    try {
      await request();
    } catch (error) {
      return error;
    }
    fail('The request should have failed');
  }

  /// Accepts connections and does [onData] with the first bytes on each.
  Future<int> listen(void Function(Socket socket) onData) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) => socket.listen((_) => onData(socket), onError: (_) {}));
    return server.port;
  }

  Future<Object> post(String scheme, int port, {http.Client? client}) => errorOf(
        () => (client ?? http.Client())
            .post(Uri.parse('$scheme://127.0.0.1:$port/'), body: 'x')
            .timeout(const Duration(seconds: 5)),
      );

  group('a real request was never sent when', () {
    test('the connection is refused', () async {
      expect(isNeverSent(await post('http', await closedPort())), isTrue);
    });

    test('the host is unknown', () async {
      final error = await errorOf(() => http.post(Uri.parse('http://nowhere.invalid/')));
      expect(isNeverSent(error), isTrue);
    });

    test('there is no TLS', () async {
      final port = await listen((socket) => socket..write('HTTP/1.1 400 Bad\r\n\r\n')..close());
      expect(isNeverSent(await post('https', port)), isTrue);
    });

    test('connecting takes too long', () async {
      final port = await listen((_) {});
      final hasty = IOClient(HttpClient()..connectionTimeout = const Duration(milliseconds: 100));
      expect(isNeverSent(await post('https', port, client: hasty)), isTrue);
    });
  });

  test('a connection that is closed instead of an answer proves nothing', () async {
    final port = await listen((socket) => socket.destroy());
    expect(isNeverSent(await post('http', port)), isFalse);
  });

  for (final (message, code, isUnsent) in [
    ('Connection failed', 101, true),
    ('No route to host', 113, true),
    ('Network is unreachable', 101, true),
    ('Write failed', 113, false),
    ('Read failed', 113, false),
    ('Write failed', 32, false),
    ('Connection reset by peer', 104, false),
    ('Connection timed out', 110, false),
  ]) {
    test('"$message" with code $code ${isUnsent ? 'was never sent' : 'proves nothing'}', () {
      final error = SocketException(message, osError: OSError('', code));
      expect(isNeverSent(error), isUnsent);
    }, testOn: 'linux');
  }

  test('a TLS failure after the handshake and a timeout prove nothing', () {
    expect(isNeverSent(const TlsException('bad record')), isFalse);
    expect(isNeverSent(TimeoutException('')), isFalse);
  });

  test('the client gives up connecting before the request times out', () {
    final overrides = _RecordingHttp();
    HttpOverrides.runWithHttpOverrides(ForkApiClient.new, overrides);
    expect(overrides.clients.single.connectionTimeout, connectTimeout);
  });

  group('the API client', () {
    late String baseUrl;

    setUp(() async {
      baseUrl = ApiConfig.baseUrl;
      ApiConfig.setBaseUrl('http://127.0.0.1:${await closedPort()}');
    });
    tearDown(() => ApiConfig.setBaseUrl(baseUrl));

    test('tells an unsent write from an unsent load', () async {
      final api = ForkApiClient();
      final write = await errorOf(() => api.post('/x', accessToken: 't')) as ForkApiException;
      final load = await errorOf(() => api.get('/x', accessToken: 't')) as ForkApiException;

      for (final error in [write, load]) {
        expect(error.isNetworkError, isTrue);
        expect(error.wasNeverSent, isTrue);
        expect(error.mayHaveSucceeded, isFalse);
      }
      expect(write.isUnsentWrite, isTrue);
      expect(load.isUnsentWrite, isFalse);
    });

    test('knows that an upload was never sent', () async {
      final file = File('${Directory.systemTemp.createTempSync().path}/a.csv')..writeAsStringSync('a');
      addTearDown(() => file.parent.deleteSync(recursive: true));
      final error = await errorOf(
        () => ForkApiClient().upload('/x', accessToken: 't', file: file, filename: 'a.csv'),
      ) as ForkApiException;
      expect(error.isUnsentWrite, isTrue);
    });

    test('takes a lost answer for one that may have arrived', () async {
      ApiConfig.setBaseUrl('http://127.0.0.1:${await listen((socket) => socket.destroy())}');
      final error =
          await errorOf(() => ForkApiClient().post('/x', accessToken: 't')) as ForkApiException;
      expect(error.isNetworkError, isTrue);
      expect(error.mayHaveSucceeded, isTrue);
    });
  });

  test('every feature says that nothing was saved', () {
    const german = Locale('de');
    const unsent = ForkApiException.neverSent(isWrite: true);
    const load = ForkApiException.neverSent(isWrite: false);
    final failures = <String Function(ForkApiException)>[
      const TagStrings(german).failure,
      const CategoryManagementStrings(german).failure,
      const MerchantStrings(german).failure,
      const TransactionEditStrings(german).failure,
      const TradeStrings(german).failure,
      const FamilyExportStrings(german).failure,
      (e) => const QuickCategorizeStrings(german).failure(e, fallback: ''),
      (e) => transferFailure(e, const TransferStrings(german), fallback: ''),
      (e) => pendingDuplicateFailure(e, const PendingDuplicateStrings(german), fallback: ''),
    ];
    for (final failure in failures) {
      expect(
        failure(unsent),
        'Sure ist gerade nicht erreichbar. Es wurde nichts gespeichert. Versuch es noch einmal.',
      );
      expect(failure(load), isNot(contains('nichts gespeichert')));
    }
    expect(const BillsStrings(german).neverSent, failures.first(unsent));
  });
}
