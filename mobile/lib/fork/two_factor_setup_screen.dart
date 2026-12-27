import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'account_security_service.dart';
import 'api/fork_api_client.dart';
import 'form_page.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'open_link.dart';
import 'password_field.dart';
import 'recurring_form_fields.dart';
import 'strings/account_settings_strings.dart';
import 'strings/security_strings.dart';

/// Leads from the key for the authenticator app to the backup codes. Neither is kept
/// once the page closes.
class TwoFactorSetupScreen extends StatefulWidget {
  final AccountSecurityService service;
  final OpenLink openLink;

  const TwoFactorSetupScreen({
    super.key,
    required this.service,
    this.openLink = openLinkOutside,
  });

  @override
  State<TwoFactorSetupScreen> createState() => _TwoFactorSetupScreenState();
}

class _TwoFactorSetupScreenState extends State<TwoFactorSetupScreen> with ServerScreen {
  static final _codePattern = RegExp(r'^\d{6}$');

  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _password = TextEditingController();

  TwoFactorSetup? _setup;
  List<String>? _backupCodes;
  ForkApiException? _loadError;
  bool _isConfirming = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = await accessToken();
    TwoFactorSetup? setup;
    ForkApiException? error;
    try {
      if (token == null) throw const ForkApiException(401);
      setup = await widget.service.setUpTwoFactor(accessToken: token);
    } on ForkApiException catch (e) {
      error = e;
    }
    if (!mounted) return;
    setState(() {
      _setup = setup;
      _loadError = error;
    });
  }

  Future<void> _confirm() async {
    if (_isConfirming || !validateInView(_formKey)) return;
    final strings = SecurityStrings.of(context);
    final settingsStrings = AccountSettingsStrings.of(context);
    final auth = context.read<AuthProvider>();
    setState(() {
      _isConfirming = true;
      _failure = null;
    });
    List<String>? backupCodes;
    String? failure;
    try {
      final token = await auth.getValidAccessToken();
      if (token == null) throw const ForkApiException(401);
      backupCodes = await widget.service.confirmTwoFactor(
        accessToken: token,
        password: _password.text,
        code: _enteredCode,
      );
    } on ForkApiException catch (e) {
      failure = e.mayHaveSucceeded ? strings.twoFactorUnanswered : settingsStrings.failure(e);
    }
    if (!mounted) return;
    setState(() {
      _isConfirming = false;
      _backupCodes = backupCodes;
      _failure = failure;
    });
  }

  // Authenticator apps show "123 456"
  String get _enteredCode => _code.text.replaceAll(RegExp(r'\s'), '');

  Future<void> _openAuthenticator(TwoFactorSetup setup) async {
    final failed = SecurityStrings.of(context).noAuthenticator;
    final hasOpened = await widget.openLink(setup.otpauthUrl);
    if (mounted) setState(() => _failure = hasOpened ? null : failed);
  }

  @override
  Widget build(BuildContext context) {
    final backupCodes = _backupCodes;
    if (backupCodes != null) return _BackupCodesPage(codes: backupCodes.join('\n'));
    final strings = SecurityStrings.of(context);
    final setup = _setup;
    if (setup == null) return _buildLoading(strings);
    return PopScope(
      canPop: !_isConfirming,
      child: Form(
        key: _formKey,
        child: FormPage(
          title: strings.twoFactor,
          isLocked: _isConfirming,
          saveBar: RecurringSaveBar(
            label: strings.turnOn,
            error: _failure,
            isSaving: _isConfirming,
            onSave: _confirm,
          ),
          children: _buildSteps(strings, setup),
        ),
      ),
    );
  }

  Widget _buildLoading(SecurityStrings strings) {
    final error = _loadError;
    return Scaffold(
      appBar: AppBar(title: Text(strings.twoFactor)),
      body: Center(
        child: error == null
            ? const CircularProgressIndicator()
            : SingleChildScrollView(
                child: PageMessage.failed(
                  isOffline: error.isNetworkError,
                  message: AccountSettingsStrings.of(context).failure(error),
                  onRetry: _load,
                ),
              ),
      ),
    );
  }

  List<Widget> _buildSteps(SecurityStrings strings, TwoFactorSetup setup) => [
        SectionTitle(strings.addToAuthenticator),
        OutlinedButton.icon(
          onPressed: () => _openAuthenticator(setup),
          icon: const Icon(Icons.open_in_new),
          label: Text(strings.openAuthenticator),
        ),
        const SizedBox(height: SureSpacing.xl),
        Text(strings.secretHint),
        const SizedBox(height: SureSpacing.md),
        SureCard(
          child: Row(
            children: [
              Expanded(child: SelectableText(setup.secret)),
              _CopyAction(
                text: setup.secret,
                builder: (context, hasCopied, copy) => IconButton(
                  icon: Icon(hasCopied ? Icons.check : Icons.copy),
                  tooltip: hasCopied ? strings.keyCopied : strings.copyKey,
                  onPressed: copy,
                ),
              ),
            ],
          ),
        ),
        SectionTitle(strings.confirmWithCode),
        TextFormField(
          controller: _code,
          decoration: InputDecoration(labelText: strings.code),
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          validator: (_) => _codePattern.hasMatch(_enteredCode) ? null : strings.codeMissing,
        ),
        const SizedBox(height: SureSpacing.xl),
        PasswordField(controller: _password, label: strings.password),
      ];
}

/// Tells on the button itself that [text] was copied, as a message would cover the
/// button of the form.
class _CopyAction extends StatefulWidget {
  final String text;
  final Widget Function(BuildContext context, bool hasCopied, VoidCallback copy) builder;

  const _CopyAction({required this.text, required this.builder});

  @override
  State<_CopyAction> createState() => _CopyActionState();
}

class _CopyActionState extends State<_CopyAction> {
  bool _hasCopied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (mounted) setState(() => _hasCopied = true);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _hasCopied, _copy);
}

class _BackupCodesPage extends StatelessWidget {
  /// One on each line.
  final String codes;

  const _BackupCodesPage({required this.codes});

  Future<void> _leave(BuildContext context) async {
    final strings = SecurityStrings.of(context);
    final navigator = Navigator.of(context);
    final hasSaved = await confirmAction(
      context,
      title: strings.leaveCodesQuestion,
      explanation: strings.leaveCodesExplanation,
      action: strings.codesSaved,
    );
    if (hasSaved && context.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = SecurityStrings.of(context);
    final codeStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave(context));
      },
      child: FormPage(
        title: strings.backupCodes,
        isLocked: false,
        saveBar: RecurringSaveBar(
          label: strings.codesSaved,
          error: null,
          isSaving: false,
          onSave: () => Navigator.of(context).pop(),
        ),
        children: [
          Text(strings.backupCodesExplanation),
          const SizedBox(height: SureSpacing.xl),
          SureCard(child: SelectableText(codes, style: codeStyle)),
          const SizedBox(height: SureSpacing.xl),
          _CopyAction(
            text: codes,
            builder: (context, hasCopied, copy) => OutlinedButton.icon(
              onPressed: copy,
              icon: Icon(hasCopied ? Icons.check : Icons.copy),
              label: Text(hasCopied ? strings.codesCopied : strings.copyCodes),
            ),
          ),
        ],
      ),
    );
  }
}
