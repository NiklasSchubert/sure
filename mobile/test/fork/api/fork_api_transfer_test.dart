import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/app_language.dart';

typedef StreamedAnswer = Future<http.StreamedResponse> Function(
  http.BaseRequest request,
  http.ByteStream body,
);

void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('fork_api_transfer'));
  tearDown(() => directory.deleteSync(recursive: true));

  ForkApiClient answering(StreamedAnswer answer) =>
      ForkApiClient(client: MockClient.streaming(answer));

  http.StreamedResponse json(Object body, int status) =>
      http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(body))), status);

  group('upload', () {
    late File file;

    setUp(() => file = File('${directory.path}/copy')..writeAsStringSync('date,amount\n'));

    Future<Object?> upload(
      ForkApiClient api, {
      TransferProgress? onProgress,
      TransferCancellation? cancellation,
    }) =>
        api.upload(
          '/api/v1/things',
          accessToken: 't',
          file: file,
          filename: 'März.csv',
          contentType: http.MediaType('text', 'csv'),
          fields: {'account_id': 'a'},
          onProgress: onProgress,
          cancellation: cancellation,
        );

    test('sends the file, the fields and the token, and tells the progress', () async {
      late http.BaseRequest sent;
      late String body;
      final progress = <double>[];
      final api = answering((request, stream) async {
        sent = request;
        body = await stream.bytesToString();
        return json({'id': '1'}, 201);
      });

      expect(await upload(api, onProgress: progress.add), {'id': '1'});

      expect(sent.method, 'POST');
      expect(sent.url.path, '/api/v1/things');
      expect(sent.url.hasQuery, isFalse);
      expect(sent.followRedirects, isFalse);
      expect(sent.headers['Authorization'], 'Bearer t');
      expect(sent.headers['content-type'], startsWith('multipart/form-data; boundary='));
      expect(body, contains('name="account_id"\r\n\r\na\r\n'));
      expect(body, contains('content-type: text/csv\r\n'));
      expect(body, contains('name="file"; filename="März.csv"\r\n\r\ndate,amount\n\r\n'));
      expect(progress, orderedEquals([...progress]..sort()));
      expect(progress.first, lessThan(1));
      expect(progress.last, 1);
    });

    test('is answered in the language of the app, with exact amounts', () async {
      debugAppLocale = const Locale('de');
      addTearDown(() => debugAppLocale = null);
      late http.BaseRequest sent;
      var status = 201;
      final api = answering((request, stream) async {
        sent = request;
        await stream.drain<void>();
        return json({
          'message': 'File is too large. Maximum size is 10MB.',
          'data': {'amount': '1,234 KWD', 'amount_decimal': '1.234'},
        }, status);
      });

      final answer = await upload(api);
      expect(sent.headers['Accept-Language'], 'de');
      expect(answer, containsPair('data', {'amount': '1.234', 'amount_decimal': '1.234'}));

      status = 422;
      await expectLater(
        upload(api),
        throwsA(isA<ForkApiException>()
            .having((e) => e.message, 'message', 'Die Datei ist zu groß. Erlaubt sind höchstens 10 MB.')),
      );
    });

    test('a refusal keeps its code', () async {
      final api = answering((_, __) async => json({'error': 'too_many_rows'}, 422));

      await expectLater(
        upload(api),
        throwsA(isA<ForkApiException>()
            .having((e) => e.statusCode, 'statusCode', 422)
            .having((e) => e.errorCode, 'errorCode', 'too_many_rows')),
      );
    });

    test('a lost connection is a network error', () async {
      final api = answering((_, __) async => throw http.ClientException('gone'));

      await expectLater(
        upload(api),
        throwsA(isA<ForkApiException>().having((e) => e.isNetworkError, 'isNetworkError', true)),
      );
    });

    test('can be cancelled while no answer comes', () async {
      final cancellation = TransferCancellation();
      final started = Completer<Future<void>?>();
      final api = answering((request, _) {
        started.complete((request as http.Abortable).abortTrigger);
        return Completer<http.StreamedResponse>().future;
      });

      final uploading = upload(api, cancellation: cancellation);
      final expectation = expectLater(uploading, throwsA(isA<TransferCancelledException>()));
      final abortTrigger = await started.future;
      cancellation.cancel();

      await expectation;
      await expectLater(abortTrigger, completes);
    });

    test('a file that is gone is not taken for a network error', () async {
      file.deleteSync();
      final api = answering((_, __) async => json({}, 201));

      await expectLater(upload(api), throwsA(isA<FileSystemException>()));
    });
  });

  group('download', () {
    late File target;

    setUp(() => target = File('${directory.path}/export.zip'));

    Future<void> download(
      ForkApiClient api, {
      int? expectedBytes,
      TransferProgress? onProgress,
      TransferCancellation? cancellation,
    }) =>
        api.download(
          '/api/v1/things/1/download',
          accessToken: 't',
          target: target,
          expectedBytes: expectedBytes,
          onProgress: onProgress,
          cancellation: cancellation,
        );

    test('writes the answer into the file and keeps the token in the header', () async {
      late http.BaseRequest sent;
      final progress = <double>[];
      final api = answering((request, _) async {
        sent = request;
        return http.StreamedResponse(Stream.fromIterable([[1, 2], [3, 4]]), 200);
      });

      await download(api, expectedBytes: 4, onProgress: progress.add);

      expect(target.readAsBytesSync(), [1, 2, 3, 4]);
      expect(progress, [0.5, 1]);
      expect(sent.url.path, '/api/v1/things/1/download');
      expect(sent.url.hasQuery, isFalse);
      expect(sent.headers['Authorization'], 'Bearer t');
      expect(sent.followRedirects, isFalse);
    });

    for (final (description, stream) in [
      ('too short', Stream.value([1, 2])),
      ('broken off', Stream<List<int>>.error(http.ClientException('gone'))),
    ]) {
      test('leaves nothing behind when the answer is $description', () async {
        final api = answering((_, __) async => http.StreamedResponse(stream, 200));

        await expectLater(
          download(api, expectedBytes: 4),
          throwsA(isA<ForkApiException>().having((e) => e.isNetworkError, 'isNetworkError', true)),
        );
        expect(target.existsSync(), isFalse);
      });
    }

    for (final (status, code) in [(409, 'export_not_ready'), (302, null)]) {
      test('a $status is a failure and writes nothing', () async {
        final api = answering((_, __) async => json({if (code != null) 'error': code}, status));

        await expectLater(
          download(api),
          throwsA(isA<ForkApiException>()
              .having((e) => e.statusCode, 'statusCode', status)
              .having((e) => e.errorCode, 'errorCode', code)),
        );
        expect(target.existsSync(), isFalse);
      });
    }

    testWidgets('a server that never answers is a network error', (tester) async {
      final api = answering((_, __) => Completer<http.StreamedResponse>().future);
      Object? failure;
      unawaited(download(api).catchError((Object error) => failure = error));

      await tester.pump(const Duration(seconds: 59));
      expect(failure, isNull);
      await tester.pump(const Duration(seconds: 1));

      expect(failure, isA<ForkApiException>().having((e) => e.isNetworkError, 'network', true));
    });

    test('can be cancelled halfway and leaves nothing behind', () async {
      final cancellation = TransferCancellation();
      final body = StreamController<List<int>>();
      final api = answering((request, _) async {
        unawaited((request as http.Abortable).abortTrigger?.then((_) {
          body.addError(http.RequestAbortedException());
          return body.close();
        }));
        return http.StreamedResponse(body.stream, 200);
      });
      body.add([1, 2]);

      await expectLater(
        download(
          api,
          expectedBytes: 4,
          onProgress: (_) => cancellation.cancel(),
          cancellation: cancellation,
        ),
        throwsA(isA<TransferCancelledException>()),
      );
      // The caller need not wait for the disk
      while (target.existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
  });
}
