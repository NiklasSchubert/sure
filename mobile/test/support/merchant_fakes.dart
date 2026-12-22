import 'package:flutter/foundation.dart';
import 'package:sure_mobile/models/merchant.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';

class FakeMerchantsProvider extends ChangeNotifier implements MerchantsProvider {
  final List<String> calls;

  @override
  List<Merchant> merchants = [];
  @override
  bool isLoading = false;
  @override
  bool hasFetched = true;

  FakeMerchantsProvider(this.calls);

  void finishLoading() {
    isLoading = false;
    notifyListeners();
  }

  @override
  void clear() {
    calls.add('clear merchants');
    merchants = [];
    hasFetched = false;
  }

  @override
  Future<void> fetchMerchants({required String accessToken, bool forceRefresh = false}) async {
    calls.add('fetch merchants');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
