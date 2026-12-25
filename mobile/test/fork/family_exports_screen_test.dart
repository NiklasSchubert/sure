import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/family_export.dart';
import 'package:sure_mobile/fork/family_exports_screen.dart';
import 'package:sure_mobile/fork/phone_files.dart';

import '../support/feedback.dart';
import 'support/account_entries_harness.dart';
import 'support/fake_phone_files.dart';

const _path = '/api/v1/family_exports';
final _now = DateTime.utc(2026, 5, 4, 12);

Map<String, dynamic> _export(String id, String status, {DateTime? updatedAt}) => {
      'id': id,
      'status': status,
      'filename': '$id.zip',
      'downloadable': status == 'completed',
      'file': {'attached': status == 'completed', 'byte_size': status == 'completed' ? 2097152 : null},
      'created_at': _now.toIso8601String(),
      'updated_at': (updatedAt ?? _now).toIso8601String(),
    };

/// Downloads nothing, as files take real time that a widget test lacks.
class _Service extends FamilyExportService {
  final downloads = <String>[];
  Completer<void>? running;
  Object? failure;

  _Service({super.client});

  @override
  Future<void> download({
    required String accessToken,
    required FamilyExport export,
    required File target,
    required TransferProgress onProgress,
    required TransferCancellation cancellation,
  }) async {
    downloads.add('${export.id} to ${target.path}');
    onProgress(0.42);
    final failure = this.failure;
    if (failure != null) throw failure;
    final running = this.running;
    if (running == null) return;
    await Future.any([running.future, cancellation.whenCancelled]);
    if (cancellation.isCancelled) throw const TransferCancelledException();
  }
}

void main() {
  late List<Map<String, dynamic>> exports;
  late AccountServer server;
  late _Service service;
  late FakePhoneFiles files;
  FutureOr<http.Response>? Function(http.Request request)? refuse;

  setUp(() {
    exports = [_export('done', 'completed')];
    refuse = null;
    files = FakePhoneFiles();
    server = AccountServer((request) {
      final refusal = refuse?.call(request);
      if (refusal != null) return refusal;
      final id = request.url.pathSegments.elementAtOrNull(3);
      if (request.method == 'DELETE') {
        exports = [for (final e in exports) if (e['id'] != id) e];
        return http.Response('', 204);
      }
      if (request.url.path.endsWith('/cancel')) {
        exports = [for (final e in exports) e['id'] == id ? _export('$id', 'failed') : e];
        return jsonResponse({'data': exports.firstWhere((e) => e['id'] == id)});
      }
      if (request.method == 'POST') {
        exports = [_export('new', 'pending'), ...exports];
        return jsonResponse({'data': exports.first}, 202);
      }
      return jsonResponse({
        'data': exports,
        'meta': {'total_pages': 1},
      });
    });
    service = _Service(client: server.client);
  });

  Future<void> pump(WidgetTester tester, {bool settles = true}) => server.pump(
        tester,
        FamilyExportsScreen(service: service, files: files, clock: () => _now.toLocal()),
        settles: settles,
      );

  Future<void> choose(WidgetTester tester, String action) async {
    await tester.tap(find.byIcon(Icons.adaptive.more).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  testWidgets('lists exports with their state and size', (tester) async {
    exports = [
      _export('done', 'completed'),
      _export('broken', 'failed'),
    ];
    await pump(tester);

    expect(find.text('Complete · 2 MB'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
  });

  testWidgets('starts an export once and follows it until it is done', (tester) async {
    await pump(tester);

    await tester.tap(find.text('New export'));
    await tester.pumpAndSettle();
    expect(server.sent('POST'), isEmpty);
    await tester.tap(find.text('Export data'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(server.sent('POST').single.url.path, _path);
    expect(find.text('In progress'), findsOneWidget);

    exports = [_export('new', 'completed'), _export('done', 'completed')];
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('In progress'), findsNothing);

    final loads = server.sent('GET').length;
    await tester.pump(const Duration(minutes: 1));
    expect(server.sent('GET'), hasLength(loads));
  });

  testWidgets('a lost answer loads the list before anyone tries again', (tester) async {
    await pump(tester);
    refuse = (request) {
      if (request.method != 'POST') return null;
      exports = [_export('new', 'completed'), ...exports];
      throw http.ClientException('gone');
    };

    await tester.tap(find.text('New export'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export data'));
    await tester.pumpAndSettle();

    expect(find.textContaining('No answer from the server'), findsOneWidget);
    expect(find.text('Complete · 2 MB'), findsNWidgets(2));
  });

  testWidgets('saves an export and deletes the copy', (tester) async {
    await pump(tester);
    await choose(tester, 'Save to phone');

    expect(service.downloads, ['done to /cache/done.zip']);
    expect(files.calls, [
      'new done.zip',
      'save /cache/done.zip as application/zip',
      'delete /cache/done.zip',
    ]);
    expect(find.text('Export saved'), findsOneWidget);
  });

  testWidgets('says nothing about saving when no place was chosen', (tester) async {
    files.isPlaceChosen = false;
    await pump(tester);
    await choose(tester, 'Save to phone');

    expect(files.calls.last, 'delete /cache/done.zip');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('leaves a shared copy to the app it was shared with', (tester) async {
    await pump(tester);
    await choose(tester, 'Share');

    expect(files.calls, ['new done.zip', 'share /cache/done.zip as application/zip']);
  });

  testWidgets('a download shows its progress and can be cancelled', (tester) async {
    service.running = Completer();
    await pump(tester);
    await choose(tester, 'Share');

    expect(find.text('Downloading, 42 %'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Downloading'), findsNothing);
    expect(files.calls, ['new done.zip', 'delete /cache/done.zip']);
  });

  testWidgets('leaving stops the download and shares nothing', (tester) async {
    service.running = Completer();
    await pump(tester);
    await choose(tester, 'Share');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    expect(files.calls, ['new done.zip', 'delete /cache/done.zip']);
  });

  for (final (failure, text) in [
    (const ForkApiException(null), 'The export could not be downloaded completely'),
    (const FileSystemException('full'), 'The file could not be read or saved'),
  ]) {
    testWidgets('a failed download deletes the copy: $text', (tester) async {
      service.failure = failure;
      await pump(tester);
      await choose(tester, 'Save to phone');

      expect(find.text(text), findsOneWidget);
      expect(files.calls, ['new done.zip', 'delete /cache/done.zip']);
    });
  }

  testWidgets('says so where the phone has no file access', (tester) async {
    files.failure = const PhoneFilesException(PhoneFilesFailure.unavailable);
    await pump(tester);
    await choose(tester, 'Share');

    expect(find.textContaining('cannot choose or save files'), findsOneWidget);
    expect(service.downloads, isEmpty);
  });

  testWidgets('deletes an export after asking', (tester) async {
    await pump(tester);
    await choose(tester, 'Delete');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.sent('DELETE'), isEmpty);

    await choose(tester, 'Delete');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(server.sent('DELETE').single.url.path, '$_path/done');
    expect(find.text('No exports yet'), findsOneWidget);
  });

  testWidgets('only gives up on an export without progress for an hour', (tester) async {
    exports = [_export('slow', 'processing', updatedAt: _now.subtract(const Duration(minutes: 59)))];
    await pump(tester);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.byIcon(Icons.adaptive.more), findsNothing);

    exports = [_export('slow', 'processing', updatedAt: _now.subtract(const Duration(minutes: 61)))];
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('No progress for an hour'), findsOneWidget);
    await choose(tester, 'Mark as failed');
    await tester.tap(find.widgetWithText(FilledButton, 'Mark as failed'));
    await tester.pumpAndSettle();

    expect(server.sent('POST').single.url.path, '$_path/slow/cancel');
    expect(find.text('Failed'), findsOneWidget);
  });

  for (final (response, text) in [
    (jsonResponse({'error': 'forbidden', 'message': 'x'}, 403), 'Only an administrator'),
    (http.Response('<html></html>', 404), 'Your server cannot do this'),
    (jsonResponse({'error': 'internal_server_error'}, 500), 'Could not load this'),
  ]) {
    testWidgets('a ${response.statusCode} while loading is explained', (tester) async {
      refuse = (_) => response;
      await pump(tester);

      expect(find.textContaining(text), findsOneWidget);
      expect(find.text('New export'), findsNothing);
    });
  }

  testWidgets('says when a deletion failed after the user left', (tester) async {
    await pump(tester);
    final answer = Completer<http.Response>();
    refuse = (request) => request.method == 'DELETE' ? answer.future : null;
    await tester.tap(find.byIcon(Icons.adaptive.more).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await pumpAnimations(tester);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await leaveScreen(tester);
    answer.complete(jsonResponse({'error': 'validation_failed', 'message': 'Still in use'}, 422));
    await tester.pumpAndSettle();
    expect(find.text('Still in use'), findsOneWidget);
  });

  testWidgets('a list that could not be loaded again offers to', (tester) async {
    await pump(tester);
    refuse = (_) => throw http.ClientException('offline');
    await tester.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing here works offline'), findsOneWidget);

    final answer = Completer<http.Response>();
    refuse = (_) => answer.future;
    await tester.tap(find.text('Try Again'));
    await tester.pump();
    expect(spinnerIn<TextButton>('Try Again'), findsOneWidget);
    expect(find.text('Complete · 2 MB'), findsOneWidget);

    answer.complete(jsonResponse({'data': exports, 'meta': {'total_pages': 1}}));
    await tester.pumpAndSettle();
    expect(find.text('Try Again'), findsNothing);
    expect(find.text('New export'), findsOneWidget);
  });

  testWidgets('offline says that nothing works and loads again on request', (tester) async {
    refuse = (_) => throw http.ClientException('offline');
    await pump(tester);
    expect(find.textContaining('Nothing here works offline'), findsOneWidget);

    refuse = null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('Complete · 2 MB'), findsOneWidget);
    expect(find.text('New export'), findsOneWidget);
  });
}
