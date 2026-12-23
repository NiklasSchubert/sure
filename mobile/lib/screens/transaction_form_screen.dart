import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../fork/decimal_text.dart';
import '../fork/device_locale.dart';
import '../fork/strings/new_transaction_strings.dart';
import '../fork/system_bar_inset.dart';
import '../fork/transaction_figures.dart';
import '../fork/transaction_label_fields.dart';
import '../fork/unsaved_edits_guard.dart';
import '../models/account.dart';
import '../models/category.dart' as models;
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/privacy_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/log_service.dart';
import '../services/connectivity_service.dart';
import '../utils/amount_parser.dart';
import '../utils/money_masker.dart';
import '../widgets/sure_segmented_control.dart';
import '../l10n/app_localizations.dart';

class TransactionFormScreen extends StatefulWidget {
  final Account account;

  const TransactionFormScreen({super.key, required this.account});

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _dateController = TextEditingController();
  final _nameController = TextEditingController();
  final _log = LogService.instance;

  final _openedOn = DateTime.now();
  late DateTime _date = _openedOn; // fork: shown as the phone writes dates
  String _nature = 'expense';
  bool _showMoreFields = false;
  bool _isSubmitting = false;
  String? _submitError; // fork: a snackbar would be hidden behind this sheet
  models.Category? _selectedCategory;
  final _labels = ValueNotifier(const TransactionLabels());

  @override
  void initState() {
    super.initState();
    // Set default values
    _dateController.text = DateFormat.yMMMd(deviceLocale).format(_date);
    _fetchCategories();
  }

  Future<void> _fetchCategories() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final categoriesProvider = Provider.of<CategoriesProvider>(
      context,
      listen: false,
    );
    final accessToken = await authProvider.getValidAccessToken();
    if (accessToken != null) {
      categoriesProvider.fetchCategories(accessToken: accessToken);
    }
  }

  // fork: leaving asks first
  bool get _hasUnsavedEdits =>
      _amountController.text.trim().isNotEmpty ||
      _nameController.text.trim().isNotEmpty ||
      _selectedCategory != null ||
      _labels.value.merchant != null ||
      _labels.value.tagIds.isNotEmpty ||
      !DateUtils.isSameDay(_date, _openedOn);

  @override
  void dispose() {
    _amountController.dispose();
    _dateController.dispose();
    _nameController.dispose();
    _labels.dispose();
    super.dispose();
  }

  String? _validateAmount(String? value) {
    final l = AppLocalizations.of(context);
    if (value == null || value.trim().isEmpty) {
      return l.transactionFormAmountRequiredPrompt;
    }

    final double amount;
    try {
      amount = AmountParser.parse(value, locale: _currentLocaleName()).value;
    } on FormatException {
      return l.transactionFormAmountInvalidNumber;
    }

    if (amount <= 0) {
      return l.transactionFormAmountTooSmall;
    }

    return null;
  }

  String _currentLocaleName() {
    return Localizations.maybeLocaleOf(context)?.toString() ??
        Intl.getCurrentLocale();
  }

  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _dateController.text = DateFormat.yMMMd(deviceLocale).format(picked);
      });
    }
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final route = ModalRoute.of(context);
    // A dismissed sheet stays mounted while it slides away
    bool isOpen() => mounted && (route?.isCurrent ?? true);
    void fail(String message) {
      if (isOpen()) {
        setState(() => _submitError = message);
      } else {
        messenger.showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.red));
      }
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    _log.info('TransactionForm', 'Starting transaction creation...');

    final l = AppLocalizations.of(context);
    final name = NewTransactionStrings.of(context).nameOf(
      typed: _nameController.text,
      merchant: _labels.value.merchant?.name,
      nature: _nature,
    );

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final transactionsProvider = Provider.of<TransactionsProvider>(
        context,
        listen: false,
      );
      final connectivityService = Provider.of<ConnectivityService>(
        context,
        listen: false,
      );
      final accessToken = await authProvider.getValidAccessToken();

      if (accessToken == null) {
        _log.warning(
          'TransactionForm',
          'Access token is null, session expired',
        );
        fail(l.transactionFormSessionExpired);
        if (mounted) await authProvider.logout();
        return;
      }

      final canonicalAmount = AmountParser.canonicalize(
        _amountController.text,
        locale: _currentLocaleName(),
      );

      _log.info(
        'TransactionForm',
        'Calling TransactionsProvider.createTransaction (offline-first)',
      );

      // Use TransactionsProvider for offline-first transaction creation
      final success = await transactionsProvider.createTransaction(
        accessToken: accessToken,
        accountId: widget.account.id,
        name: name,
        date: toApiDate(_date),
        amount: canonicalAmount,
        currency: widget.account.currency,
        nature: _nature,
        categoryId: _selectedCategory?.id,
        categoryName: _selectedCategory?.name,
        merchantId: _labels.value.merchant?.id,
        merchantName: _labels.value.merchant?.name,
        tagIds: _labels.value.tagIds,
        tagNames: _labels.value.tagNames,
      );

      if (success) {
        _log.info(
          'TransactionForm',
          'Transaction created successfully (saved locally)',
        );

        messenger.showSnackBar(
          SnackBar(
            content: Text(
              connectivityService.isOnline
                  ? l.transactionFormCreateSuccessOnline
                  : l.transactionFormCreateSuccessOffline,
            ),
            backgroundColor: Colors.green,
          ),
        );
        if (mounted && isOpen()) {
          Navigator.pop(context, true); // Return true to indicate success
        }
      } else {
        _log.error('TransactionForm', 'Failed to create transaction');
        fail(l.transactionFormCreateFailed);
      }
    } catch (e) {
      _log.error(
        'TransactionForm',
        'Exception during transaction creation: $e',
      );
      fail(l.transactionFormCreateFailed);
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_amountController, _nameController, _labels],
      hasUnsavedEdits: () => _hasUnsavedEdits,
      staysOpen: _isSubmitting,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final hideAmounts = context.watch<PrivacyProvider>().hidden;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(28),
          topRight: Radius.circular(28),
        ),
      ),
      child: DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) {
          return Column(
            children: [
              // Handle bar
              Container(
                margin: const EdgeInsets.only(top: 22, bottom: 8),
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.onSurfaceVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // Title
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        l.transactionFormNewTitle,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // Form content
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: EdgeInsets.only(
                    left: 16,
                    right: 16,
                    top: 16,
                    bottom: MediaQuery.of(context).viewInsets.bottom + 24,
                  ).aboveSystemBar(context),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Account info card
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.account_balance_wallet,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.account.name,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                            ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        MoneyMasker.mask(inPhoneFormat(widget.account.balance, widget.account.currency), hidden: hideAmounts),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),

                        // Transaction type selection
                        Text(
                          l.transactionFormTypeLabel,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        SureSegmentedControl<String>(
                          selected: _nature,
                          onChanged: (value) {
                            setState(() {
                              _nature = value;
                            });
                          },
                          segments: [
                            SureSegment<String>(
                              value: 'expense',
                              label: l.transactionFormTypeExpense,
                              icon: const Icon(Icons.arrow_downward),
                            ),
                            SureSegment<String>(
                              value: 'income',
                              label: l.transactionFormTypeIncome,
                              icon: const Icon(Icons.arrow_upward),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        // Amount field
                        TextFormField(
                          controller: _amountController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: '${l.transactionFormAmountLabel} *',
                            prefixIcon: const Icon(Icons.payments_outlined),
                            suffixText: widget.account.currency,
                            helperText: l.transactionFormAmountHelper,
                          ),
                          validator: _validateAmount,
                        ),
                        const SizedBox(height: 24),

                        // More button
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _showMoreFields = !_showMoreFields;
                            });
                          },
                          icon: Icon(
                            _showMoreFields
                                ? Icons.expand_less
                                : Icons.expand_more,
                          ),
                          label: Text(
                            _showMoreFields
                                ? l.transactionFormLess
                                : l.transactionFormMore,
                          ),
                        ),

                        // Optional fields (shown when More is clicked)
                        if (_showMoreFields) ...[
                          const SizedBox(height: 16),

                          // Date field
                          TextFormField(
                            controller: _dateController,
                            readOnly: true,
                            decoration: InputDecoration(
                              labelText: l.transactionFormDateLabel,
                              prefixIcon: const Icon(Icons.calendar_today),
                              helperText: l.transactionFormDateHelper,
                            ),
                            onTap: _selectDate,
                          ),
                          const SizedBox(height: 16),

                          // Name field
                          TextFormField(
                            controller: _nameController,
                            decoration: InputDecoration(
                              labelText: l.transactionFormNameLabel,
                              prefixIcon: const Icon(Icons.label),
                              helperText: NewTransactionStrings.of(context).nameHint,
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Category picker
                          Consumer<CategoriesProvider>(
                            builder: (context, categoriesProvider, _) {
                              if (categoriesProvider.isLoading) {
                                return InputDecorator(
                                  decoration: InputDecoration(
                                    labelText: l.transactionFormCategoryLabel,
                                    prefixIcon: const Icon(Icons.category),
                                  ),
                                  child: Text(
                                    l.transactionFormCategoryLoading,
                                    style: Theme.of(context).textTheme.bodyLarge,
                                  ),
                                );
                              }

                              final categories = categoriesProvider.categories;

                              return DropdownButtonFormField<String?>(
                                value: _selectedCategory?.id,
                                style: Theme.of(context).textTheme.bodyLarge,
                                decoration: InputDecoration(
                                  labelText: l.transactionFormCategoryLabel,
                                  prefixIcon: const Icon(Icons.category),
                                  helperText: l.transactionFormCategoryHelper,
                                ),
                                isExpanded: true,
                                items: [
                                  DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text(l.transactionFormNoCategory),
                                  ),
                                  ...categories.map((category) {
                                    return DropdownMenuItem<String?>(
                                      value: category.id,
                                      child: Text(category.displayName),
                                    );
                                  }),
                                ],
                                onChanged: (value) {
                                  setState(() {
                                    if (value == null) {
                                      _selectedCategory = null;
                                    } else {
                                      _selectedCategory = categories.firstWhere(
                                        (c) => c.id == value,
                                      );
                                    }
                                  });
                                },
                              );
                            },
                          ),
                          const SizedBox(height: 16),
                          TransactionLabelFields(labels: _labels),
                        ],

                        const SizedBox(height: 32),

                        if (_submitError case final error?) ...[
                          Text(error, style: TextStyle(color: colorScheme.error)),
                          const SizedBox(height: 16),
                        ],

                        // Submit button
                        ElevatedButton(
                          onPressed: _isSubmitting ? null : _handleSubmit,
                          child: _isSubmitting
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(l.transactionFormCreateButton),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
