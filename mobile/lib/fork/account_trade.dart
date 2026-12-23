import 'package:http/http.dart' as http;

import '../services/response_list_parser.dart';
import 'account_valuation.dart';
import 'api/fork_api_client.dart';
import 'decimal_text.dart';

class TradedSecurity {
  final String id;
  final String ticker;
  final String? name;

  const TradedSecurity({required this.id, required this.ticker, this.name});

  factory TradedSecurity.fromJson(Map<String, dynamic> json) => TradedSecurity(
        id: json['id'].toString(),
        ticker: json['ticker'].toString(),
        name: json['name']?.toString(),
      );

  String get label => name == null || name == ticker ? ticker : '$ticker · $name';
}

/// Quantity, price, fee and amount are decimals as text.
class AccountTrade {
  final String id;
  final DateTime date;
  final String name;

  /// Positive when money left the account.
  final String amount;
  final String currency;

  /// Negative for a sale, zero for dividends, interest and fees.
  final String quantity;
  final String price;
  final String fee;
  final String priceCurrency;
  final String? activityLabel;
  final String notes;
  final bool isExcluded;

  /// Imported by a provider, which owns its figures.
  final bool isLinked;

  /// Null for a trade about cash.
  final TradedSecurity? security;

  const AccountTrade({
    required this.id,
    required this.date,
    required this.name,
    required this.amount,
    required this.currency,
    required this.quantity,
    required this.price,
    required this.fee,
    required this.priceCurrency,
    required this.activityLabel,
    required this.notes,
    required this.isExcluded,
    required this.isLinked,
    required this.security,
  });

  factory AccountTrade.fromJson(Map<String, dynamic> json) {
    final security = json['security'];
    return AccountTrade(
      id: json['id'].toString(),
      date: DateTime.parse(json['date'].toString()),
      name: json['name']?.toString() ?? '',
      amount: json['amount'].toString(),
      currency: json['currency'].toString(),
      quantity: json['qty'].toString(),
      price: json['price'].toString(),
      fee: json['fee'].toString(),
      priceCurrency: json['price_currency'].toString(),
      activityLabel: json['investment_activity_label']?.toString(),
      notes: json['notes']?.toString() ?? '',
      isExcluded: json['excluded'] == true,
      isLinked: json['linked'] == true,
      security: security is Map<String, dynamic> ? TradedSecurity.fromJson(security) : null,
    );
  }

  bool get hasShares => !isZeroDecimal(quantity);
  bool get isSale => isNegativeDecimal(quantity);
}

class TradePage {
  final String currency;
  final bool canEdit;
  final bool canAdd;

  /// What the account has held, for dividends and interest.
  final List<TradedSecurity> securities;
  final List<AccountTrade> trades;
  final int totalPages;

  const TradePage({
    required this.currency,
    required this.canEdit,
    required this.canAdd,
    required this.securities,
    required this.trades,
    required this.totalPages,
  });
}

/// The types of the web's form. Deposits and withdrawals are transfers.
enum TradeType {
  buy,
  sell,
  dividend,
  interest;

  bool get hasShares => this == buy || this == sell;
}

class FoundSecurity {
  /// What a new trade names it by.
  final String id;
  final String ticker;
  final String? name;

  /// Exchange, currency, ISIN and price provider, as far as they are known.
  final List<String> details;

  const FoundSecurity({
    required this.id,
    required this.ticker,
    required this.name,
    required this.details,
  });

  factory FoundSecurity.fromJson(Map<String, dynamic> json) => FoundSecurity(
        id: json['id'].toString(),
        ticker: json['ticker'].toString(),
        name: json['name']?.toString(),
        details: [
          for (final key in ['exchange_name', 'currency', 'isin', 'price_provider'])
            if (json[key] case final String detail when detail.isNotEmpty) detail,
        ],
      );
}

class SecuritySearchResult {
  /// Whether the server has anyone to ask.
  final bool hasProvider;
  final List<FoundSecurity> securities;

  const SecuritySearchResult({required this.hasProvider, required this.securities});
}

/// Every method throws [ForkApiException].
class TradeService {
  final ForkApiClient _api;

  TradeService({http.Client? client}) : _api = ForkApiClient(client: client);

  Future<TradePage> fetchPage({
    required String accessToken,
    required String accountId,
    int page = 1,
  }) async {
    final body = requireJsonObject(
      await _api.get(_accountPath(accountId), accessToken: accessToken, query: {'page': '$page'}),
    );
    final account = requireJsonObject(body['account']);
    return TradePage(
      currency: account['currency'].toString(),
      canEdit: account['can_edit'] == true,
      canAdd: account['can_add'] == true,
      securities: extractJsonObjectList(body, key: 'securities').map(TradedSecurity.fromJson).toList(),
      trades: extractJsonObjectList(body, key: 'trades').map(AccountTrade.fromJson).toList(),
      totalPages: totalPagesOf(body),
    );
  }

  /// Makes the server ask its price providers.
  Future<SecuritySearchResult> searchSecurities({
    required String accessToken,
    required String query,
  }) async {
    final body = requireJsonObject(
      await _api.get('/api/v1/security_search', accessToken: accessToken, query: {'q': query}),
    );
    return SecuritySearchResult(
      hasProvider: body['provider_available'] == true,
      securities: extractJsonObjectList(body, key: 'securities').map(FoundSecurity.fromJson).toList(),
    );
  }

  Future<void> create({
    required String accessToken,
    required String accountId,
    required TradeType type,
    required DateTime date,
    required Map<String, String> fields,
  }) {
    return _api.post(
      _path,
      accessToken: accessToken,
      body: {
        'trade': {'account_id': accountId, 'type': type.name, 'date': isoDate(date), ...fields},
      },
    );
  }

  /// Returns the trade as it is now.
  Future<AccountTrade> update({
    required String accessToken,
    required String accountId,
    required String id,
    required Map<String, Object> changes,
  }) async {
    final body = await _api.patch(
      '${_accountPath(accountId)}/${Uri.encodeComponent(id)}',
      accessToken: accessToken,
      body: {'trade': changes},
    );
    return AccountTrade.fromJson(requireJsonObject(body));
  }

  Future<void> delete({required String accessToken, required String id}) =>
      _api.delete('$_path/${Uri.encodeComponent(id)}', accessToken: accessToken);

  static const _path = '/api/v1/trades';

  static String _accountPath(String accountId) =>
      '/api/v1/accounts/${Uri.encodeComponent(accountId)}/trades';
}
