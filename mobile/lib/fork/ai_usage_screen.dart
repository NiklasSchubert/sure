import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'account_settings.dart';
import 'administration.dart';
import 'administration_page.dart';
import 'administration_service.dart';
import 'device_locale.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'setting_choice_sheet.dart';
import 'strings/administration_strings.dart';

class AiUsageScreen extends StatefulWidget {
  final AdministrationService service;

  const AiUsageScreen({super.key, required this.service});

  @override
  State<AiUsageScreen> createState() => _AiUsageScreenState();
}

class _AiUsageScreenState extends State<AiUsageScreen>
    with ServerScreen, AdministrationPage<AiUsageScreen, ({int days, AiUsage usage})> {
  static const _periods = [7, 30, 90, 365];

  int _days = 30;

  @override
  Future<({int days, AiUsage usage})> fetch(String token) async {
    final days = _days;
    final usage = await widget.service.fetchAiUsage(accessToken: token, days: days);
    return (days: days, usage: usage);
  }

  Future<void> _choosePeriod(AdministrationStrings strings) async {
    final choices = [
      for (final days in _periods) SettingChoice(value: '$days', label: strings.lastDays(days)),
    ];
    final chosen = await showSettingChoices(
      context,
      title: strings.period,
      choices: choices,
      selected: choices.firstWhere((choice) => choice.value == '$_days'),
    );
    if (chosen == null || !mounted) return;
    final days = int.parse(chosen.value);
    if (days == _days) return;
    _days = days;
    await save('period', (_) => reload());
    // The one shown stays when the other could not be loaded
    if (mounted) _days = content?.days ?? _days;
  }

  String _dollars(num cost) {
    final digits = cost > 0 && cost < 1 ? 4 : 2;
    return NumberFormat.currency(
            locale: deviceLocale, name: 'USD', symbol: r'$', decimalDigits: digits)
        .format(cost);
  }

  String _count(int count) => NumberFormat.decimalPattern(deviceLocale).format(count);

  @override
  Widget build(BuildContext context) {
    final strings = AdministrationStrings.of(context);
    return buildPage(
      title: strings.usage,
      slivers: (content) {
        final (:days, :usage) = content;
        return [
          RowSection(
            rows: [
              ListTile(
                title: Text(strings.period),
                subtitle: Text(strings.lastDays(days)),
                trailing: const Icon(Icons.chevron_right),
                onTap: canSave ? () => unawaited(_choosePeriod(strings)) : null,
              ),
            ],
          ),
          if (usage.totalCalls == 0)
            SliverToBoxAdapter(
              child: PageMessage(icon: Icons.insights, title: strings.noUsage),
            )
          else ...[
            RowSection(
              rows: [
                ListTile(
                  title: Text(strings.estimatedCost),
                  subtitle: Text([
                    '${strings.callCount(usage.totalCalls)}, ${strings.tokens(_count(usage.totalTokens))}',
                    if (usage.callsWithCost < usage.totalCalls)
                      strings.costKnownFor(usage.callsWithCost, usage.totalCalls),
                    strings
                        .pricesFrom(DateFormat.yMMMd(deviceLocale).format(usage.pricesCheckedOn)),
                  ].join('\n')),
                  trailing: Text(
                    _dollars(usage.totalCost),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            for (final (title, costs) in [
              (strings.byTask, usage.byOperation),
              (strings.byModel, usage.byModel),
            ])
              if (costs.isNotEmpty)
                RowSection(
                  title: title,
                  rows: [
                    for (final (:name, :cost) in costs)
                      ListTile(title: Text(name), trailing: Text(_dollars(cost))),
                  ],
                ),
            RowSection.builder(
              title: strings.latestCalls,
              rowCount: usage.calls.length,
              rowBuilder: (_, index) => _buildCall(strings, usage.calls[index]),
            ),
          ],
        ];
      },
    );
  }

  Widget _buildCall(AdministrationStrings strings, AiCall call) {
    final cost = call.cost;
    final price = cost == null ? strings.unknownPrice : _dollars(cost);
    return ListTile(
      title: Text(call.operation),
      subtitle: Text([
        DateFormat.yMMMd(deviceLocale).add_Hm().format(call.createdAt),
        '${call.model}, ${strings.tokens(_count(call.tokens))}',
      ].join('\n')),
      trailing: Text(call.hasFailed ? strings.failed : price),
    );
  }
}
