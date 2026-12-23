import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// Runs before every test file. Parsing a transaction stores its flags, so even
/// tests of a model or service need storage.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  SharedPreferences.setMockInitialValues({});
  await testMain();
}
