import 'dart:async';

import 'package:flutter/material.dart';

import '../services/preferences_service.dart';
import 'strings/new_transaction_strings.dart';

/// Chooses between the steps and the form for a new transaction.
class GuidedCreateSetting extends StatefulWidget {
  const GuidedCreateSetting({super.key});

  @override
  State<GuidedCreateSetting> createState() => _GuidedCreateSettingState();
}

class _GuidedCreateSettingState extends State<GuidedCreateSetting> {
  bool _isOn = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final isOn = await PreferencesService.instance.getGuidesNewTransactions();
    if (mounted) setState(() => _isOn = isOn);
  }

  Future<void> _change(bool isOn) async {
    setState(() => _isOn = isOn);
    await PreferencesService.instance.setGuidesNewTransactions(isOn);
  }

  @override
  Widget build(BuildContext context) {
    final strings = NewTransactionStrings.of(context);
    return SwitchListTile(
      secondary: const Icon(Icons.format_list_numbered),
      title: Text(strings.guide),
      subtitle: Text(strings.guideHint),
      value: _isOn,
      onChanged: _change,
    );
  }
}
