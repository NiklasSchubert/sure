import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../services/log_service.dart';
import 'account_settings.dart';
import 'account_settings_service.dart';
import 'api/fork_api_client.dart';
import 'phone_files.dart';
import 'session.dart';

/// The last settings the server returned, shared by the settings pages.
class AccountSettingsStore extends ChangeNotifier implements LocalData {
  static const _prefsKey = 'fork.account_settings.v1';

  static AccountSettingsStore get instance =>
      Session.current.keep(AccountSettingsStore.new);

  final _session = Session.current;
  final AccountSettingsService _service;

  Map<String, dynamic>? _user;
  Map<String, dynamic>? _household;
  Map<String, dynamic>? _choices;
  List<Map<String, dynamic>>? _budgetShares = const [];

  // Rises with every change, so an answer from before it can be told
  int _revision = 0;

  AccountSettingsStore({AccountSettingsService? service})
      : _service = service ?? AccountSettingsService();

  /// These three are null until loaded, now or earlier.
  UserSettings? get user => _wrap(_user, UserSettings.new);
  HouseholdSettings? get household => _wrap(_household, HouseholdSettings.new);
  SettingChoices? get choices => _wrap(_choices, SettingChoices.new);

  /// Null when they could not be loaded, and empty while budgets cannot be shared.
  List<BudgetShare>? get budgetShares => _budgetShares?.map(BudgetShare.fromJson).toList();

  bool get canShareBudget =>
      (household?.isOn('personal_budgets') ?? false) &&
      (user?.isOn('preview_features_enabled') ?? false);

  static T? _wrap<T>(Map<String, dynamic>? json, T Function(Map<String, dynamic> json) wrap) =>
      json == null ? null : wrap(json);

  /// Shows what was loaded earlier.
  Future<void> open() async {
    if (_user != null) return;
    final revision = _revision;
    try {
      final stored = await _session.read(_prefsKey);
      if (stored == null || revision != _revision) return;

      final cached = jsonDecode(stored) as Map<String, dynamic>;
      _user = cached['user'] as Map<String, dynamic>;
      _household = cached['household'] as Map<String, dynamic>;
      _choices = cached['choices'] as Map<String, dynamic>;
      _budgetShares = (cached['budget_shares'] as List<dynamic>?)?.cast<Map<String, dynamic>>();
      notifyListeners();
    } catch (e) {
      LogService.instance.warning(
        'AccountSettingsStore',
        'Could not load cached settings: ${e.runtimeType}',
      );
    }
  }

  /// @throws [ForkApiException]
  Future<void> load(String accessToken) async {
    while (true) {
      final revision = _revision;
      final [user, household, choices] = await Future.wait([
        _service.fetchUser(accessToken: accessToken),
        _service.fetchHousehold(accessToken: accessToken),
        _service.fetchChoices(accessToken: accessToken),
      ]);
      if (_session.isOver) return;
      if (revision != _revision) continue;

      _user = user;
      _household = household;
      _choices = choices;
      return _loadBudgetShares(accessToken);
    }
  }

  /// @throws [ForkApiException]
  Future<void> updateUser(String accessToken, Map<String, dynamic> changes) async {
    await _keepUser(_service.updateUser(accessToken: accessToken, changes: changes));
    if (changes.containsKey('preview_features_enabled')) await _loadBudgetShares(accessToken);
  }

  /// @throws [ForkApiException]
  Future<void> changeEmail(String accessToken, String email) =>
      _keepUser(_service.changeEmail(accessToken: accessToken, email: email));

  /// @throws [ForkApiException]
  Future<void> resendEmailConfirmation(String accessToken) =>
      _keepUser(_service.resendEmailConfirmation(accessToken: accessToken));

  /// @throws [ForkApiException]
  /// @throws [FileSystemException] when the file cannot be read
  Future<void> uploadPicture(String accessToken, PickedFile picked) =>
      _keepUser(_service.uploadPicture(accessToken: accessToken, picked: picked));

  /// @throws [ForkApiException]
  Future<void> removePicture(String accessToken) =>
      _keepUser(_service.removePicture(accessToken: accessToken));

  /// @throws [ForkApiException]
  Future<void> updateHousehold(String accessToken, Map<String, dynamic> changes) async {
    final updated = await _service.updateHousehold(accessToken: accessToken, changes: changes);
    if (_session.isOver) return;
    _household = updated;
    await _publish();
    if (changes.containsKey('personal_budgets')) await _loadBudgetShares(accessToken);
  }

  /// @throws [ForkApiException]
  Future<void> shareBudget(String accessToken, String memberId, String? permission) async {
    final updated = await _service.shareBudget(
      accessToken: accessToken,
      memberId: memberId,
      permission: permission,
    );
    if (_session.isOver) return;
    _budgetShares = [
      for (final share in _budgetShares ?? const <Map<String, dynamic>>[])
        share['id'] == updated['id'] ? updated : share,
    ];
    await _publish();
  }

  @override
  void clear() {
    _user = null;
    _household = null;
    _choices = null;
    _budgetShares = const [];
    _revision++;
    notifyListeners();
  }

  Future<void> _keepUser(Future<Map<String, dynamic>> request) async {
    final updated = await request;
    if (_session.isOver) return;
    _user = updated;
    await _publish();
  }

  /// Never throws, as it follows a request that has succeeded.
  Future<void> _loadBudgetShares(String accessToken) async {
    final shares = canShareBudget ? await _fetchBudgetShares(accessToken) : const <Never>[];
    if (_session.isOver) return;
    _budgetShares = shares;
    await _publish();
  }

  Future<List<Map<String, dynamic>>?> _fetchBudgetShares(String accessToken) async {
    try {
      return await _service.fetchBudgetShares(accessToken: accessToken);
    } on ForkApiException catch (e) {
      LogService.instance.warning('AccountSettingsStore', 'Could not load budget shares: $e');
      return null;
    }
  }

  Future<void> _publish() async {
    _revision++;
    notifyListeners();
    try {
      final encoded = jsonEncode({
        'user': _user,
        'household': _household,
        'choices': _choices,
        'budget_shares': _budgetShares,
      });
      await _session.write(_prefsKey, encoded);
    } catch (e) {
      LogService.instance.warning(
        'AccountSettingsStore',
        'Could not persist settings: ${e.runtimeType}',
      );
    }
  }
}
