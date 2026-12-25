import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/chat_provider.dart';
import 'package:sure_mobile/screens/chat_conversation_screen.dart';
import 'package:sure_mobile/screens/chat_list_screen.dart';
import 'package:sure_mobile/services/chat_service.dart';

import '../support/feedback.dart';
import '../support/messages.dart';
import '../support/signed_in_auth.dart';

const _networkError = 'Netzwerkfehler. Prüf deine Internetverbindung und versuch es noch einmal.';

Map<String, Object> _chat(String title) => {
      'id': title,
      'title': title,
      'created_at': '2026-06-01T00:00:00Z',
      'updated_at': '2026-06-01T00:00:00Z',
      'messages': <Object>[],
    };

void main() {
  late List<String> requests;

  /// Answers everything but the lists and chats themselves.
  late FutureOr<http.Response>? Function(http.Request request) respond;

  setUp(() {
    requests = [];
    respond = (_) => null;
  });

  Future<void> pump(WidgetTester tester, Widget screen) async {
    final client = MockClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      final answer = await respond(request);
      if (answer != null) return answer;
      final isList = request.url.path == '/api/v1/chats';
      return http.Response(
        jsonEncode(isList ? {'chats': [_chat('Budget'), _chat('Miete')]} : _chat('Budget')),
        200,
      );
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: PendingAuthProvider()),
          ChangeNotifierProvider(create: (_) => ChatProvider(chatService: ChatService(client: client))),
        ],
        child: MaterialApp(
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
    requests.clear();
  }

  group('the list', () {
    testWidgets('a swiped chat waits for the answer and comes back when it fails', (tester) async {
      await pump(tester, const ChatListScreen());
      final answer = Completer<http.Response>();
      respond = (request) => request.method == 'DELETE' ? answer.future : null;
      await tester.drag(find.text('Miete'), const Offset(-700, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Löschen'));
      await pumpAnimations(tester);
      expect(find.byType(BusySpinner), findsWidgets);

      answer.complete(http.Response('{}', 500));
      await tester.pumpAndSettle();
      expectErrorMessage(tester, 'Chat konnte nicht gelöscht werden');
      expect(find.text('Miete').hitTestable(), findsOneWidget);
      expect(find.byType(BusySpinner), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a swiped chat leaves once it is deleted', (tester) async {
      await pump(tester, const ChatListScreen());
      respond = (request) => request.method == 'DELETE' ? http.Response('', 204) : null;
      await tester.drag(find.text('Miete'), const Offset(-700, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Löschen'));
      await tester.pumpAndSettle();
      expect(find.text('Miete'), findsNothing);
      expect(find.text('Budget'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed deletion of several keeps the selection', (tester) async {
      await pump(tester, const ChatListScreen());
      final answer = Completer<http.Response>();
      respond = (request) => request.method == 'DELETE' ? answer.future : null;
      await tester.longPress(find.text('Miete'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Löschen'));
      await pumpAnimations(tester);
      expect(find.widgetWithIcon(IconButton, Icons.delete), findsNothing);
      expect(find.byType(BusySpinner), findsWidgets);

      answer.complete(http.Response('{}', 500));
      await tester.pumpAndSettle();
      expectErrorMessage(tester, 'Chat konnte nicht gelöscht werden');
      expect(find.byType(Checkbox), findsNWidgets(2));
    });

    testWidgets('a refresh shows that it runs and that it failed', (tester) async {
      await pump(tester, const ChatListScreen());
      final answer = Completer<http.Response>();
      respond = (_) => answer.future;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      expect(find.byType(BusySpinner), findsOneWidget);

      answer.completeError(http.ClientException('reset'));
      await tester.pumpAndSettle();
      expect(find.text(_networkError), findsOneWidget);
      expect(find.text('Miete'), findsOneWidget);
    });
  });

  group('a conversation', () {
    const screen = ChatConversationScreen(chatId: 'Budget');

    testWidgets('an undelivered message returns to the field with the reason', (tester) async {
      await pump(tester, screen);
      respond = (request) =>
          request.method == 'POST' ? throw http.ClientException('reset') : null;
      await tester.enterText(find.byType(TextField), 'Wie viel?');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      expect(find.text(_networkError), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Wie viel?'), findsOneWidget);
    });

    testWidgets('a new title shows that it is being saved and that it failed', (tester) async {
      await pump(tester, screen);
      final answer = Completer<http.Response>();
      respond = (request) => request.method == 'GET' ? null : answer.future;
      await tester.tap(find.text('Budget'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Neu');
      await tester.tap(find.text('Speichern'));
      await pumpAnimations(tester);
      expect(find.byType(BusySpinner), findsOneWidget);

      answer.complete(http.Response('{}', 500));
      await tester.pumpAndSettle();
      expectErrorMessage(tester, 'Chat konnte nicht aktualisiert werden');
      expect(find.byType(BusySpinner), findsNothing);
      expect(find.text('Budget'), findsOneWidget);
    });

    testWidgets('a refresh shows that it runs and that it failed', (tester) async {
      await pump(tester, screen);
      final answer = Completer<http.Response>();
      respond = (_) => answer.future;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      expect(find.byType(BusySpinner), findsOneWidget);
      answer.completeError(http.ClientException('reset'));
      await tester.pumpAndSettle();
      expect(find.text(_networkError), findsOneWidget);
    });
  });
}
