import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'category_cache.dart';
import 'category_change_publisher.dart';
import 'category_edit_service.dart';
import 'category_form_screen.dart';
import 'strings/category_management_strings.dart';

/// Opens the form for a new category from outside the Categories screen, with
/// [parents] to choose from. [onAdded] also runs when the user left the form
/// while it was saving, and when the answer got lost but the category is there.
/// [onFailedAfterLeaving] gets the reason when saving fails without the form.
void openNewCategoryForm(
  BuildContext context, {
  required List<models.Category> parents,
  required ValueChanged<List<models.Category>> onAdded,
  required ValueChanged<String> onFailedAfterLeaving,
  CategoryEditService? service,
  CategoryChangePublisher? publisher,
}) {
  final categoryEditService = service ?? CategoryEditService();
  final categoryChangePublisher = publisher ?? CategoryChangePublisher.of(context);
  final authProvider = context.read<AuthProvider>();
  final categoriesProvider = context.read<CategoriesProvider>();
  final categoryCache = CategoryCache.instance;
  final messenger = ScaffoldMessenger.of(context);
  final strings = CategoryManagementStrings.of(context);
  late final Route<void> formRoute;
  var hasUnansweredSave = false;
  var startedSearches = 0;
  var latestFinishedSearch = 0;
  var isCreated = false;

  List<models.Category> knownCategories() {
    final fetched = categoriesProvider.categories;
    return fetched.isNotEmpty ? fetched : categoryCache.categories;
  }

  final initiallyKnownIds = {for (final category in knownCategories()) category.id};

  Future<void> findUnansweredCategory(String token) async {
    final search = ++startedSearches;
    final List<models.Category> fetched;
    try {
      fetched = await categoryEditService.fetchAll(accessToken: token);
    } on ForkApiException {
      // The form already shows that saving failed
      return;
    }
    final isOutdated = isCreated || search < latestFinishedSearch;
    if (isOutdated) return;
    latestFinishedSearch = search;

    onAdded(fetched.where((category) => !initiallyKnownIds.contains(category.id)).toList());
    await categoryChangePublisher.catchUp(accessToken: token, categories: fetched);
  }

  Future<bool> save(CategoryDraft draft) async {
    final token = await authProvider.getValidAccessToken();
    if (token == null) {
      if (formRoute.isCurrent) {
        messenger.showSnackBar(SnackBar(content: Text(strings.signInAgain)));
      } else {
        onFailedAfterLeaving(strings.signInAgain);
      }
      return false;
    }

    final models.Category created;
    try {
      created = await categoryEditService.create(accessToken: token, draft: draft);
    } on ForkApiException catch (e) {
      // A refusal can come from the category an unanswered save created
      hasUnansweredSave = hasUnansweredSave || e.mayHaveSucceeded;
      if (hasUnansweredSave) unawaited(findUnansweredCategory(token));
      if (formRoute.isCurrent) rethrow;
      onFailedAfterLeaving(strings.failure(e));
      return false;
    }

    isCreated = true;
    final replacements = {created.id: created};
    unawaited(
      categoryChangePublisher.publish(
        accessToken: token,
        categories: withReplacements(knownCategories(), replacements),
        replacements: replacements,
      ),
    );
    onAdded([created]);
    return true;
  }

  formRoute = BankSyncScope.route<void>(
    context,
    (_) => CategoryFormScreen(categories: parents, onSave: save),
  );
  Navigator.of(context).push(formRoute);
}
