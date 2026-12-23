import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/account_statement.dart';
import 'package:sure_mobile/fork/account_statements_screen.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/phone_files.dart';

import 'support/account_entries_harness.dart';
import 'support/fake_phone_files.dart';

const _path = '/api/v1/account_statements';
const _depot = {'id': 'acc', 'name': 'Depot', 'currency': 'EUR'};

Map<String, dynamic> _statement(
  String id, {
  Object? account,
  Object? suggestedAccount,
  String status = 'unmatched',
}) =>
    {
      'id': id,
      'filename': '$id.pdf',
      'byte_size': 2048,
      'review_status': status,
      'period_start_on': '2026-04-01',
      'period_end_on': '2026-04-30',
      'currency': 'KWD',
      'opening_balance': '-1234.5',
      'closing_balance': null,
      'account': account,
      'suggested_account': suggestedAccount,
    };

/// Uploads nothing, as files take real time that a widget test lacks.
class _Service extends AccountStatementService {
  final uploads = <(String name, String? accountId)>[];
  Future<({AccountStatement statement, bool isDuplicate})> Function(TransferCancellation)? answer;

  _Service({super.client});

  @override
  Future<({AccountStatement statement, bool isDuplicate})> upload({
    required String accessToken,
    required PickedFile picked,
    required String? accountId,
    required TransferProgress onProgress,
    required TransferCancellation cancellation,
  }) {
    uploads.add((picked.name, accountId));
    onProgress(0.42);
    return answer!(cancellation);
  }
}

void main() {
  late List<Map<String, dynamic>> statements;
  late AccountServer server;
  late _Service service;
  late FakePhoneFiles files;
  http.Response? Function(http.Request request)? refuse;

  setUp(() {
    statements = [_statement('april', suggestedAccount: _depot), _statement('march', account: _depot, status: 'linked')];
    refuse = null;
    files = FakePhoneFiles(picked: pickedFile('May.PDF'));
    server = AccountServer((request) {
      final refusal = refuse?.call(request);
      if (refusal != null) return refusal;
      if (request.method == 'GET') {
        return jsonResponse({
          'data': statements,
          'meta': {'total_pages': 1},
        });
      }
      final id = request.url.pathSegments[3];
      if (request.method == 'DELETE') {
        statements = [for (final s in statements) if (s['id'] != id) s];
        return http.Response('', 204);
      }
      final changed = switch (request.url.pathSegments.last) {
        'link' => _statement(id, account: _depot, status: 'linked'),
        'reject' => _statement(id, status: 'rejected'),
        _ => _statement(id),
      };
      statements = [for (final s in statements) s['id'] == id ? changed : s];
      return jsonResponse({'data': changed, 'meta': {'duplicate': false}});
    });
    service = _Service(client: server.client);
  });

  Future<void> pump(WidgetTester tester, {bool hideAmounts = false}) => server.pump(
        tester,
        AccountStatementsScreen(service: service, files: files),
        hideAmounts: hideAmounts,
      );

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('lists what waits for an account apart from what is linked', (tester) async {
    statements = [
      _statement('april', suggestedAccount: _depot),
      _statement('may', status: 'rejected'),
      _statement('june'),
      _statement('march', account: _depot),
    ];
    await pump(tester);

    const period = '1. Apr. 2026 – 30. Apr. 2026';
    expect(find.text('Suggested: Depot\n$period'), findsOneWidget);
    expect(find.text('Suggestion rejected\n$period'), findsOneWidget);
    expect(find.text('No suggestion\n$period'), findsOneWidget);
    expect(find.text('Depot\n$period'), findsOneWidget);
    expect(find.text('Not assigned'), findsOneWidget);
    expect(find.text('Linked'), findsOneWidget);
  });

  for (final (hideAmounts, amount) in [(false, '-1.234,500'), (true, '••••')]) {
    testWidgets('shows the known balance as $amount', (tester) async {
      await pump(tester, hideAmounts: hideAmounts);
      await tap(tester, 'april.pdf');

      expect(find.textContaining(amount), findsOneWidget);
      expect(find.text('Opening balance'), findsOneWidget);
      expect(find.text('Closing balance'), findsNothing);
    });
  }

  testWidgets('links the suggested account', (tester) async {
    await pump(tester);
    await tap(tester, 'april.pdf');
    await tap(tester, 'Link to Depot');

    final sent = server.sent('PATCH').single;
    expect(sent.url.path, '$_path/april/link');
    expect(server.bodyOf(sent), {'account_id': 'acc'});
    expect(find.text('Linked to Depot'), findsOneWidget);
    expect(find.text('Not assigned'), findsNothing);
  });

  testWidgets('links an account of the user\'s choice', (tester) async {
    await pump(tester);
    await tap(tester, 'april.pdf');
    await tap(tester, 'Choose an account to link');
    await tap(tester, 'Depot');

    expect(server.bodyOf(server.sent('PATCH').single), {'account_id': 'acc'});
  });

  testWidgets('rejects a suggestion', (tester) async {
    await pump(tester);
    await tap(tester, 'april.pdf');
    await tap(tester, 'Reject suggestion');

    expect(server.sent('PATCH').single.url.path, '$_path/april/reject');
    expect(find.textContaining('Suggested: Depot'), findsNothing);
  });

  testWidgets('unlinks a statement', (tester) async {
    await pump(tester);
    await tap(tester, 'march.pdf');
    await tap(tester, 'Unlink');

    expect(server.sent('PATCH').single.url.path, '$_path/march/unlink');
    expect(find.text('Linked'), findsNothing);
  });

  testWidgets('deletes a statement after asking', (tester) async {
    await pump(tester);
    await tap(tester, 'april.pdf');
    await tap(tester, 'Delete');
    expect(server.sent('DELETE'), isEmpty);
    expect(find.text('Delete "april.pdf"?'), findsOneWidget);
    await tap(tester, 'Delete');

    expect(server.sent('DELETE').single.url.path, '$_path/april');
    expect(find.text('april.pdf'), findsNothing);
  });

  testWidgets('a statement an import uses stays, with the reason', (tester) async {
    refuse = (request) =>
        request.method == 'DELETE' ? jsonResponse({'error': 'in_use', 'message': 'x'}, 409) : null;
    await pump(tester);
    await tap(tester, 'april.pdf');
    await tap(tester, 'Delete');
    await tap(tester, 'Delete');

    expect(find.textContaining('An import uses this statement'), findsOneWidget);
    expect(find.text('april.pdf'), findsOneWidget);
  });

  testWidgets('a deletion whose answer got lost does not leave the statement', (tester) async {
    await pump(tester);
    refuse = (request) {
      if (request.method != 'DELETE') return null;
      statements = [statements.last];
      throw http.ClientException('gone');
    };
    await tap(tester, 'april.pdf');
    await tap(tester, 'Delete');
    await tap(tester, 'Delete');

    expect(find.textContaining('No answer from the server'), findsOneWidget);
    expect(find.text('april.pdf'), findsNothing);
  });

  testWidgets('a list requested before a change does not undo it', (tester) async {
    await pump(tester);
    final outdated = Completer<http.Response>();
    final before = jsonResponse({
      'data': statements,
      'meta': {'total_pages': 1},
    });
    server.respond = _firstThen(outdated.future, server.respond);
    unawaited(tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator)).show());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('april.pdf'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Link to Depot'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    outdated.complete(before);
    await tester.pumpAndSettle();

    expect(server.sent('PATCH'), hasLength(1));
    expect(find.text('Not assigned'), findsNothing);
  });

  group('upload', () {
    final uploaded = AccountStatement.fromJson(_statement('may', account: _depot));

    Future<void> upload(WidgetTester tester, {String account = 'Depot'}) async {
      // The bar at the top keeps moving, so nothing settles
      await tester.tap(find.text('Upload statement'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(account).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('files a statement under an account and deletes the copy', (tester) async {
      service.answer = (_) async {
        statements = [_statement('may', account: _depot), ...statements];
        return (statement: uploaded, isDuplicate: false);
      };
      await pump(tester);
      await upload(tester);
      await tester.pumpAndSettle();

      expect(service.uploads, [('May.PDF', 'acc')]);
      expect(files.calls, ['pick up to ${25 * 1024 * 1024}', 'delete /cache/picked']);
      expect(find.text('Statement uploaded'), findsOneWidget);
      expect(find.text('may.pdf'), findsOneWidget);
    });

    testWidgets('can leave the account open, and tells of a file that is there', (tester) async {
      service.answer = (_) async => (
            statement: AccountStatement.fromJson(statements.first),
            isDuplicate: true,
          );
      await pump(tester);
      await upload(tester, account: 'Leave unassigned');
      await tester.pumpAndSettle();

      expect(service.uploads, [('May.PDF', null)]);
      expect(find.textContaining('already in the vault'), findsOneWidget);
      expect(find.text('april.pdf'), findsOneWidget);
    });

    testWidgets('shows its progress and can be cancelled', (tester) async {
      service.answer = (cancellation) async {
        await cancellation.whenCancelled;
        throw const TransferCancelledException();
      };
      await pump(tester);
      await upload(tester);
      expect(find.text('Uploading, 42 %'), findsOneWidget);
      final loads = server.sent('GET').length;

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Uploading'), findsNothing);
      expect(files.calls.last, 'delete /cache/picked');
      // It may have arrived before
      expect(server.sent('GET'), hasLength(loads + 1));
    });

    testWidgets('a lost answer shows whether the statement arrived', (tester) async {
      service.answer = (_) async {
        statements = [_statement('may'), ...statements];
        throw const ForkApiException(null);
      };
      await pump(tester);
      await upload(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('It cannot be filed twice'), findsOneWidget);
      expect(find.text('may.pdf'), findsOneWidget);
    });

    for (final (code, status, text) in [
      ('validation_failed', 422, 'cannot read this file'),
      ('duplicate', 409, 'linked to an account you cannot see'),
      ('not_found', 404, 'You cannot change this account'),
    ]) {
      testWidgets('explains $code', (tester) async {
        service.answer = (_) async => throw ForkApiException(status, errorCode: code, message: 'x');
        await pump(tester);
        await upload(tester);
        await tester.pumpAndSettle();

        expect(find.textContaining(text), findsOneWidget);
      });
    }

    for (final (picked, text) in [
      (pickedFile('photo.jpg'), 'Choose a PDF, CSV or XLSX file'),
      (pickedFile('empty.csv', size: 0), 'The file is empty'),
    ]) {
      testWidgets('refuses ${picked.name} before sending it', (tester) async {
        files.picked = picked;
        await pump(tester);
        await tap(tester, 'Upload statement');

        expect(find.text(text), findsOneWidget);
        expect(service.uploads, isEmpty);
        expect(files.calls.last, 'delete /cache/picked');
      });
    }

    testWidgets('refuses a file that is too large before sending it', (tester) async {
      files.failure = const PhoneFilesException(PhoneFilesFailure.tooLarge);
      await pump(tester);
      await tap(tester, 'Upload statement');

      expect(find.textContaining('The limit is 25 MB'), findsOneWidget);
      expect(service.uploads, isEmpty);
    });
  });

  testWidgets('guests are told that they lack the rights', (tester) async {
    refuse = (_) => jsonResponse({'error': 'forbidden', 'message': 'x'}, 403);
    await pump(tester);

    expect(find.text('You do not have the rights for this'), findsOneWidget);
    expect(find.text('Upload statement'), findsNothing);
  });
}

Respond _firstThen(Future<http.Response> first, Respond next) {
  var isFirst = true;
  return (request) {
    if (!isFirst) return next(request);
    isFirst = false;
    return first;
  };
}
