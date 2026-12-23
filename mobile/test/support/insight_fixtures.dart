import 'package:flutter/foundation.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/auth_provider.dart';

Map<String, dynamic> insightJson(
  String id, {
  String type = 'net_worth_milestone',
  String? title,
  String body = 'Your net worth crossed €10,000.00.',
  String generatedAt = '2026-06-14T05:45:00Z',
  Map<String, dynamic>? subject,
}) =>
    {
      'id': id,
      'type': type,
      'title': title ?? 'Insight $id',
      'body': body,
      'priority': 'medium',
      'status': 'active',
      'generated_at': generatedAt,
      if (subject != null) 'subject': subject,
    };

Map<String, dynamic> subjectJson({
  String? accountId,
  Map<String, String> categories = const {},
  String? start,
  String? end,
}) =>
    {
      'account_id': accountId,
      'categories': [
        for (final MapEntry(key: id, value: name) in categories.entries) {'id': id, 'name': name},
      ],
      'start_date': start,
      'end_date': end,
    };

class SignedInAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  final User? user;

  SignedInAuthProvider({String? userId = 'user-1'})
      : user = userId == null
            ? null
            : User(id: userId, email: 'a@example.com', uiLayout: 'dashboard', aiEnabled: false);

  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
