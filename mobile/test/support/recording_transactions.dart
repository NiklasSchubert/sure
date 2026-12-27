import 'dart:async';

import 'category_fakes.dart';

/// Notes the transactions a form creates.
class RecordingTransactions extends FakeTransactionsProvider {
  final created = <Map<String, Object?>>[];
  FutureOr<bool> Function()? answer;

  RecordingTransactions() : super([]);

  @override
  Future<bool> createTransaction({
    required String accessToken,
    required String accountId,
    required String name,
    required String date,
    required String amount,
    required String currency,
    required String nature,
    String? notes,
    String? categoryId,
    String? categoryName,
    String? merchantId,
    String? merchantName,
    List<String>? tagIds,
    List<String>? tagNames,
  }) async {
    created.add({
      'accountId': accountId,
      'name': name,
      'date': date,
      'amount': amount,
      'currency': currency,
      'nature': nature,
      if (notes != null) 'notes': notes,
      'categoryId': categoryId,
      'categoryName': categoryName,
      'merchantId': merchantId,
      'tagIds': tagIds,
    });
    return answer?.call() ?? true;
  }
}
