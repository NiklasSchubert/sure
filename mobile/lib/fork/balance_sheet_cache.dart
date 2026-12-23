import 'dart:convert';

import '../services/log_service.dart';
import 'session.dart';

const _prefsKey = 'fork.balance_sheet.v1';

/// The last balance sheet the server sent [session]'s user, in the fields of
/// the API. Null when none is stored.
Future<Map<String, dynamic>?> loadBalanceSheet(Session session) async {
  try {
    final stored = await session.read(_prefsKey);
    return stored == null ? null : jsonDecode(stored) as Map<String, dynamic>;
  } catch (e) {
    LogService.instance.warning('BalanceSheetCache', 'Could not load it: ${e.runtimeType}');
    return null;
  }
}

Future<void> saveBalanceSheet(Session session, Map<String, dynamic> answer) async {
  const fields = ['currency', 'net_worth', 'assets', 'liabilities'];
  try {
    await session.write(
      _prefsKey,
      jsonEncode({for (final field in fields) field: answer[field]}),
    );
  } catch (e) {
    LogService.instance.warning('BalanceSheetCache', 'Could not save it: ${e.runtimeType}');
  }
}
