import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/automatic_import.dart';
import 'package:sure_mobile/fork/automatic_import_screen.dart';
import 'package:sure_mobile/fork/automatic_imports_screen.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/import_follower.dart';
import 'package:sure_mobile/fork/phone_files.dart';

import '../support/feedback.dart';
import 'support/account_entries_harness.dart';
import 'support/automatic_import_fixtures.dart';
import 'support/fake_phone_files.dart';

const _path = '/api/v1/automatic_imports/imp';

/// Uploads nothing, as files take real time that a widget test lacks.
class _Service extends AutomaticImportService {
  final uploads = <(String name, String? accountId)>[];
  late Future<AutomaticImport> Function(String? accountId, TransferCancellation) answer;

  _Service({super.client});

  @override
  Future<AutomaticImport> upload({
    required String accessToken,
    required PickedFile picked,
    required String? accountId,
    required TransferProgress onProgress,
    required TransferCancellation cancellation,
  }) {
    uploads.add((picked.name, accountId));
    onProgress(0.42);
    return answer(accountId, cancellation);
  }
}

void main() {
  late Map<String, dynamic> current;
  late AccountServer server;
  late _Service service;
  late FakePhoneFiles files;
  late List<Uri> openedLinks;
  late bool opensLinks;
  late Completer<void> poll;
  FutureOr<http.Response>? Function(http.Request request)? refuse;

  setUp(() {
    current = importJson();
    refuse = null;
    openedLinks = [];
    opensLinks = true;
    files = FakePhoneFiles(picked: pickedFile('transactions.csv'));
    server = AccountServer((request) {
      final refusal = refuse?.call(request);
      if (refusal != null) return refusal;
      if (request.url.path == '/api/v1/imports') {
        return jsonResponse({
          'data': [
            {
              'id': 'imp',
              'status': current['status'],
              'created_at': current['created_at'],
              'rows_count': current['transactions_count'],
            },
          ],
        });
      }
      if (request.method == 'DELETE') return http.Response('', 204);
      if (request.method == 'POST') current = importJson(status: 'importing');
      return jsonResponse({'data': current});
    });
    service = _Service(client: server.client)
      ..answer = (_, __) async => AutomaticImport.fromJson(importJson());
  });

  Future<void> pump(WidgetTester tester, {bool hideAmounts = false}) async {
    // Belongs to the test's own clock, which setUp does not
    poll = Completer();
    final follower = ImportFollower(
      service: service,
      recalculations: server.recalculations,
      signedInUser: () => 'user',
      newAccessToken: () async => 'token',
      refreshLabels: (_) async {},
      refreshTransactions: (_, __) async {},
      pause: (_) => poll.future,
    );
    addTearDown(follower.dispose);
    await server.pump(
      tester,
      AutomaticImportsScreen(
        service: service,
        follower: follower,
        files: files,
        openLink: (uri) async {
          openedLinks.add(uri);
          return opensLinks;
        },
      ),
      hideAmounts: hideAmounts,
    );
  }

  // For while a bar or circle keeps turning
  Future<void> pumpAWhile(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await pumpAWhile(tester);
  }

  testWidgets('shows what a file will import before anything is imported', (tester) async {
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();

    expect(service.uploads, [('transactions.csv', null)]);
    expect(files.calls, ['pick up to ${10 * 1024 * 1024}', 'delete /cache/picked']);
    expect(find.byType(AutomaticImportScreen), findsOneWidget);
    expect(find.textContaining('Nothing has been imported yet'), findsOneWidget);
    expect(find.text('15. Mai 2024 – 17. Mai 2024'), findsOneWidget);
    expect(find.text('New categories (2)'), findsOneWidget);
    expect(find.text('Groceries, Fun'), findsOneWidget);
    expect(find.textContaining('New tags'), findsNothing);
    expect(find.textContaining('45,125'), findsNWidgets(2));
    expect(find.textContaining('1.500,000'), findsNWidgets(2));
    expect(server.sent('POST'), isEmpty);
  });

  testWidgets('warns before it adds transactions a second time', (tester) async {
    service.answer = (_, __) async => AutomaticImport.fromJson(importJson(doubledCount: 2));
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();
    expect(find.text('2 transactions will be there twice'), findsOneWidget);
    expect(find.textContaining('1 transaction is already in the account'), findsOneWidget);

    await tap(tester, 'Import');
    await tap(tester, 'Cancel');
    expect(server.sent('POST'), isEmpty);
    await tap(tester, 'Import');
    await tap(tester, 'Import anyway');
    expect(server.sent('POST'), hasLength(1));
  });

  testWidgets('does not warn when nothing is added twice', (tester) async {
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();

    expect(find.textContaining('will be there twice'), findsNothing);
    await tap(tester, 'Import');
    expect(server.sent('POST'), hasLength(1));
  });

  testWidgets('a file that is already being imported is followed', (tester) async {
    current = importJson(status: 'importing');
    service.answer = (_, __) async => AutomaticImport.fromJson(current);
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    expect(find.textContaining('You can leave this screen'), findsOneWidget);

    current = importJson(status: 'complete');
    poll.complete();
    await tester.pumpAndSettle();
    expect(find.text('Complete'), findsOneWidget);
  });

  testWidgets('does not claim that nothing was imported when it was', (tester) async {
    current = importJson(status: 'failed', isDataCommitted: true, error: 'No queue');
    await pump(tester);
    await tap(tester, 'Failed · 3 transactions');
    await tester.pumpAndSettle();

    expect(find.textContaining('The transactions were imported'), findsOneWidget);
    expect(find.textContaining('No transactions were added'), findsNothing);
    expect(find.text('Discard'), findsNothing);
    expect(find.text('Try Again'), findsOneWidget);
  });

  testWidgets('leaving during an upload opens nothing', (tester) async {
    final answer = Completer<AutomaticImport>();
    service.answer = (_, __) => answer.future;
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('Elsewhere'))));
    await pumpAWhile(tester);

    answer.complete(AutomaticImport.fromJson(importJson()));
    await tester.pumpAndSettle();

    expect(find.byType(AutomaticImportScreen), findsNothing);
    expect(find.text('Elsewhere'), findsOneWidget);
  });

  testWidgets('hides the amounts of a preview', (tester) async {
    await pump(tester, hideAmounts: true);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();

    expect(find.textContaining('••••'), findsNWidgets(4));
    expect(find.textContaining('1.500'), findsNothing);
  });

  testWidgets('imports once and only calls it complete when the server does', (tester) async {
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Import'));
    button.onPressed!();
    button.onPressed!();
    await pumpAWhile(tester);

    expect(server.sent('POST').single.url.path, '$_path/publish');
    expect(find.text('In progress'), findsOneWidget);
    expect(find.text('Complete'), findsNothing);

    current = importJson(status: 'complete');
    poll.complete();
    await tester.pumpAndSettle();

    expect(find.text('Complete'), findsOneWidget);
    expect(find.textContaining('2 of 3 transactions added'), findsOneWidget);
  });

  testWidgets('says that balances are still being calculated', (tester) async {
    server.recalculationStatus = 'syncing';
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();
    await tap(tester, 'Import');
    current = importJson(status: 'complete');
    poll.complete();
    await pumpAWhile(tester);

    expect(find.text('Balances are still being calculated'), findsOneWidget);
    expect(find.text('Complete'), findsNothing);
  });

  testWidgets('shows why an import failed and offers it again', (tester) async {
    current = importJson(status: 'failed', error: 'Out of luck');
    await pump(tester);
    expect(find.text('Failed · 3 transactions'), findsOneWidget);
    await tap(tester, 'Failed · 3 transactions');
    await tester.pumpAndSettle();

    expect(find.textContaining('No transactions were added'), findsOneWidget);
    expect(find.text('Out of luck'), findsOneWidget);
    await tap(tester, 'Try Again');
    expect(server.sent('POST').single.url.path, '$_path/publish');
  });

  testWidgets('a publishing without an answer can be repeated', (tester) async {
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();
    refuse = (request) => request.method == 'POST' ? throw http.ClientException('gone') : null;
    await tap(tester, 'Import');
    await tester.pumpAndSettle();

    expect(find.textContaining('nothing is imported twice'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Import'), findsOneWidget);
  });

  testWidgets('asks for the account only when the file does not name it', (tester) async {
    service.answer = (accountId, _) async => accountId == null
        ? throw const ForkApiException(422, errorCode: 'account_required')
        : AutomaticImport.fromJson(importJson());
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    expect(find.textContaining('does not say which of your accounts'), findsOneWidget);
    await tap(tester, 'Depot');
    await tester.pumpAndSettle();

    expect(service.uploads, [('transactions.csv', null), ('transactions.csv', 'acc')]);
    expect(find.byType(AutomaticImportScreen), findsOneWidget);
  });

  testWidgets('sends files that need choices to the browser', (tester) async {
    service.answer = (_, __) async => throw const ForkApiException(422, errorCode: 'columns_unclear');
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    expect(find.textContaining('Its columns have to be assigned'), findsOneWidget);
    await tap(tester, 'Open in the browser');
    await tester.pumpAndSettle();

    expect(openedLinks.single.path, '/imports/new');
    expect(openedLinks.single.hasQuery, isFalse);
    expect(files.calls.last, 'delete /cache/picked');
    expect(find.byType(AutomaticImportScreen), findsNothing);
  });

  for (final (error, text) in [
    (const ForkApiException(null), 'Just choose the file again'),
    (const ForkApiException(422, errorCode: 'too_many_rows'), 'too many rows'),
    (const ForkApiException(422, errorCode: 'unreadable_file'), 'not a CSV file with a header'),
    (const ForkApiException(404), 'Your server cannot do this'),
    (const ForkApiException(404, errorCode: 'not_found'), 'You cannot change this account'),
    (const ForkApiException(409, errorCode: 'already_importing'), 'being imported right now'),
  ]) {
    testWidgets('a refused upload is explained: $text', (tester) async {
      service.answer = (_, __) async => throw error;
      await pump(tester);
      await tap(tester, 'Choose CSV file');
      await tester.pumpAndSettle();

      expect(find.textContaining(text), findsOneWidget);
      // It may have been stored nevertheless
      expect(server.requests.where((r) => r.url.path == '/api/v1/imports'), hasLength(2));
    });
  }

  testWidgets('an upload can be cancelled', (tester) async {
    service.answer = (_, cancellation) async {
      await cancellation.whenCancelled;
      throw const TransferCancelledException();
    };
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    expect(find.text('Uploading, 42 %'), findsOneWidget);
    await tap(tester, 'Cancel');
    await tester.pumpAndSettle();

    expect(find.textContaining('Uploading'), findsNothing);
    expect(files.calls.last, 'delete /cache/picked');
    expect(server.requests.where((r) => r.url.path == '/api/v1/imports'), hasLength(2));
  });

  testWidgets('refuses other files before sending them', (tester) async {
    files.picked = pickedFile('statement.xlsx');
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();

    expect(find.text('Choose a CSV file'), findsOneWidget);
    expect(service.uploads, isEmpty);
  });

  testWidgets('discards an import after asking and returns to the list', (tester) async {
    await pump(tester);
    await tap(tester, 'Choose CSV file');
    await tester.pumpAndSettle();
    await tap(tester, 'Discard');
    expect(server.sent('DELETE'), isEmpty);
    await tap(tester, 'Discard');
    await tester.pumpAndSettle();

    expect(server.sent('DELETE').single.url.path, _path);
    expect(find.byType(AutomaticImportScreen), findsNothing);
  });

  testWidgets('an import that needs choices points to its page on the web', (tester) async {
    current = importJson(isPublishable: false);
    await pump(tester);
    await tap(tester, 'Not imported yet · 3 transactions');
    await tester.pumpAndSettle();
    expect(find.text('Import'), findsNothing);
    await tap(tester, 'Open in the browser');

    expect(openedLinks.single.path, '/imports/imp');
  });

  testWidgets('says when the browser could not be opened', (tester) async {
    opensLinks = false;
    current = importJson(isPublishable: false);
    await pump(tester);
    await tap(tester, 'Not imported yet · 3 transactions');
    await tester.pumpAndSettle();
    await tap(tester, 'Open in the browser');

    expect(find.text('The browser could not be opened'), findsOneWidget);
  });

  for (final (button, method) in [('Import', 'POST'), ('Discard', 'DELETE')]) {
    testWidgets('"$button" shows that it runs', (tester) async {
      await pump(tester);
      await tap(tester, 'Choose CSV file');
      await tester.pumpAndSettle();
      final answer = Completer<http.Response>();
      refuse = (request) => request.method == method ? answer.future : null;
      await tap(tester, button);
      if (method == 'DELETE') await tap(tester, button);
      expect(find.byType(BusySpinner), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(BusySpinner),
          matching: find.widgetWithText(BusyLabel, button),
        ),
        findsOneWidget,
      );

      answer.complete(jsonResponse({'error': 'validation_failed', 'message': 'Refused'}, 422));
      await tester.pumpAndSettle();
      expect(find.text('Refused'), findsOneWidget);
      expect(find.byType(BusySpinner), findsNothing);
    });
  }

  testWidgets('asking again about a long import shows it, and that it failed', (tester) async {
    current = importJson(status: 'importing');
    await pump(tester);
    await tap(tester, 'In progress · 3 transactions');
    refuse = (_) => jsonResponse({'error': 'forbidden'}, 403);
    poll.complete();
    await tester.pumpAndSettle();

    final answer = Completer<http.Response>();
    refuse = (_) => answer.future;
    await tap(tester, 'Try Again');
    expect(spinnerIn<OutlinedButton>('Try Again'), findsOneWidget);
    answer.completeError(http.ClientException('offline'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing here works offline'), findsOneWidget);
  });

  testWidgets('follows an import that was started elsewhere', (tester) async {
    current = importJson(status: 'importing');
    await pump(tester);
    await tap(tester, 'In progress · 3 transactions');
    expect(find.textContaining('You can leave this screen'), findsOneWidget);

    current = importJson(status: 'complete');
    poll.complete();
    await tester.pumpAndSettle();
    expect(find.text('Complete'), findsOneWidget);
  });

  testWidgets('offline says that nothing works', (tester) async {
    refuse = (_) => throw http.ClientException('offline');
    await pump(tester);

    expect(find.textContaining('Nothing here works offline'), findsOneWidget);
    expect(find.text('Choose CSV file'), findsNothing);
  });
}
