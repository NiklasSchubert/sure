import 'api/fork_api_client.dart';
import 'strings/budget_strings.dart';

extension BudgetChangeOutcome on ForkApiException {
  /// Without a clear refusal the server may have made the change, for example
  /// when only its answer got lost.
  bool get mayHaveChangedBudget {
    if (wasNeverSent) return false;
    final status = statusCode;
    final isRefusal = status != null && status >= 400 && status < 500;
    return !isRefusal;
  }
}

/// What to tell the user when changing a budget failed. [unsupported] is for a
/// server without the endpoint.
String budgetFailureMessage(
  ForkApiException error,
  BudgetStrings strings, {
  required String unsupported,
  required String fallback,
}) {
  if (error.isUnsentWrite) return strings.neverSent;
  if (error.mayHaveChangedBudget) return strings.noClearAnswer;
  if (error.isUnauthorized) return strings.signInAgain;
  if (error.statusCode == 404) {
    // The endpoint names a missing budget in JSON; an unknown route does not.
    // A budget shared read-only counts as missing, like on the web.
    return error.errorCode == 'record_not_found' ? strings.notEditable : unsupported;
  }
  return error.message ?? fallback;
}
