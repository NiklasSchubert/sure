import 'dart:async';

import 'package:flutter/material.dart';

import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'import_mappings_page.dart';
import 'import_question_page.dart';
import 'import_rows_page.dart';
import 'import_setup.dart';
import 'import_setup_page.dart';
import 'import_setup_steps.dart';
import 'list_page_parts.dart';
import 'strings/import_setup_strings.dart';

/// Asks what an import needs to know, one question per page: which column holds
/// what, which rows are wrong and where their values go. Completes with true once
/// all is answered.
class ImportSetupScreen extends StatefulWidget {
  final String id;

  /// Loaded when missing.
  final ImportSetup? setup;
  final ImportSetupService service;

  /// Why the file could not be imported without questions.
  final String? reason;

  const ImportSetupScreen({
    super.key,
    required this.id,
    this.setup,
    required this.service,
    this.reason,
  });

  @override
  State<ImportSetupScreen> createState() => _ImportSetupScreenState();
}

class _ImportSetupScreenState extends State<ImportSetupScreen> with ServerScreen {
  ImportSetup? _setup;
  ImportChoices _choices = const {};
  int _stepIndex = 0;
  bool _isBusy = false;
  ForkApiException? _loadError;

  @override
  void initState() {
    super.initState();
    if (widget.setup case final setup?) {
      _begin(setup);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  /// At the rows when they were read before.
  void _begin(ImportSetup setup) {
    _setup = setup;
    _choices = _initialChoicesOf(setup);
    _stepIndex = setup.rowsCount > 0 ? questionsFor(setup, _choices).length : 0;
  }

  static ImportChoices _initialChoicesOf(ImportSetup setup) => initialChoices(
        setup,
        (field) => ImportSetupStrings.namesOf(setup.kind, field),
      );

  Future<void> _load() async {
    final token = await accessToken();
    if (!mounted) return;
    setState(() => _loadError = null);
    try {
      if (token == null) throw const ForkApiException(401);
      final setup = await widget.service.fetch(accessToken: token, id: widget.id);
      if (mounted) setState(() => _begin(setup));
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  /// Keeps the page and the choices, for what a change to rows or values did.
  Future<void> _refreshCounts() async {
    final token = await accessToken();
    if (token == null || !mounted) return;
    try {
      final setup = await widget.service.fetch(accessToken: token, id: widget.id);
      if (mounted) setState(() => _setup = setup);
    } on ForkApiException catch (e) {
      if (mounted) showError(ImportSetupStrings.of(context).failure(e));
    }
  }

  Future<ImportSetup?> _run(Future<ImportSetup> Function(String token) request) async {
    if (_isBusy) return null;
    final strings = ImportSetupStrings.of(context);
    setState(() => _isBusy = true);
    try {
      final token = await accessToken();
      if (token == null) return null;
      final setup = await request(token);
      return mounted ? setup : null;
    } on ForkApiException catch (e) {
      showError(e.mayHaveSucceeded ? strings.publishUncertain : strings.failure(e));
      return null;
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _readFile({required String separator, required int skippedLines}) async {
    final setup = await _run(
      (token) => widget.service.readFile(
        accessToken: token,
        id: widget.id,
        separator: separator,
        skippedLines: skippedLines,
      ),
    );
    if (setup == null) return;
    setState(() {
      _setup = setup;
      _choices = _initialChoicesOf(setup);
      _stepIndex = _indexOfFile(setup);
    });
  }

  int _indexOfFile(ImportSetup setup) =>
      questionsFor(setup, _choices).indexWhere((step) => step is FileStep);

  Future<void> _takeTemplate() async {
    final setup = await _run(
      (token) => widget.service.takeTemplate(accessToken: token, id: widget.id),
    );
    if (setup == null) return;
    setState(() {
      _setup = setup;
      _choices = _initialChoicesOf(setup);
      _stepIndex = _indexOfFile(setup);
    });
    final fitsFile = questionsFor(setup, _choices).every((step) => isAnswered(step, setup, _choices));
    if (fitsFile) await _readRows(setup);
  }

  bool _hasNewChoices(ImportSetup setup) => _choices.entries.any(
        (choice) => (choice.value ?? '') != (setup.choices[choice.key] ?? ''),
      );

  Future<void> _readRows(ImportSetup setup) async {
    final hasRows = setup.rowsCount > 0;
    if (hasRows && !_hasNewChoices(setup)) return _goTo(questionsFor(setup, _choices).length);

    final strings = ImportSetupStrings.of(context);
    if (setup.fileRowsCount > setup.maxRowsCount) {
      return showError(strings.tooManyRowsFor(setup.maxRowsCount));
    }
    if (hasRows) {
      final confirmed = await confirmAction(
        context,
        title: strings.readAgainTitle,
        explanation: strings.readAgainExplanation,
        action: strings.readAgain,
      );
      if (!confirmed || !mounted) return;
    }
    final read = await _run(
      (token) => widget.service.readRows(accessToken: token, id: widget.id, choices: _choices),
    );
    if (read == null) return;
    setState(() {
      _setup = read;
      _choices = _initialChoicesOf(read);
      _stepIndex = questionsFor(read, _choices).length;
    });
  }

  void _goTo(int stepIndex) => setState(() => _stepIndex = stepIndex);

  void _goBack() {
    if (_isBusy) return;
    _stepIndex == 0 ? Navigator.pop(context) : _goTo(_stepIndex - 1);
  }

  void _goOn(ImportSetup setup, int questionsCount, int stepsCount) {
    final isLastQuestion = _stepIndex == questionsCount - 1;
    if (isLastQuestion) {
      unawaited(_readRows(setup));
    } else if (_stepIndex == stepsCount - 1) {
      Navigator.pop(context, true);
    } else {
      _goTo(_stepIndex + 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: _stepIndex == 0 && !_isBusy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: _buildStep(context),
    );
  }

  Widget _buildStep(BuildContext context) {
    final strings = ImportSetupStrings.of(context);
    final setup = _setup;
    if (setup == null) return _buildUnloaded(strings);

    final questions = questionsFor(setup, _choices);
    final steps = [...questions, ...reviewStepsFor(setup)];
    final stepIndex = _stepIndex.clamp(0, steps.length - 1);
    final step = steps[stepIndex];
    final navigation = SetupNavigation(
      title: strings.kindName(setup.kind.type),
      progress: (stepIndex + 1) / (steps.length + 1),
      isBusy: _isBusy,
      onBack: _goBack,
      onLeave: () => Navigator.pop(context),
      onNext: isAnswered(step, setup, _choices)
          ? () => _goOn(setup, questions.length, steps.length)
          : null,
    );
    // Its own scroll position for each page
    final key = ValueKey(stepIndex);
    return switch (step) {
      RowsStep() => ImportRowsPage(
          key: key,
          setup: setup,
          service: widget.service,
          navigation: navigation,
          onChanged: _refreshCounts,
        ),
      MappingStep(:final name) => ImportMappingsPage(
          key: key,
          setup: setup,
          step: name,
          service: widget.service,
          navigation: navigation,
          onChanged: _refreshCounts,
        ),
      _ => ImportQuestionPage(
          key: key,
          step: step,
          setup: setup,
          choices: _choices,
          navigation: navigation,
          reason: widget.reason,
          onAnswered: (answers) =>
              setState(() => _choices = withAnswers(setup, _choices, answers)),
          onTemplateTaken: _takeTemplate,
          onFileReadAgain: _readFile,
        ),
    };
  }

  Widget _buildUnloaded(ImportSetupStrings strings) {
    final error = _loadError;
    return CollapsingPage(
      title: strings.title,
      slivers: [
        PageFill(
          child: error == null
              ? const CircularProgressIndicator()
              : PageMessage.failed(
                  isOffline: error.isNetworkError,
                  message: strings.failure(error, fallback: strings.loadFailed),
                  onRetry: _load,
                ),
        ),
      ],
    );
  }
}
