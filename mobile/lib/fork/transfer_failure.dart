import 'api/fork_api_client.dart';
import 'strings/transfer_strings.dart';
import 'transfer_service.dart';

String transferFailure(
  ForkApiException error,
  TransferStrings strings, {
  required String fallback,
}) {
  final status = error.statusCode;
  if (error.isUnsentWrite) return strings.neverSent;
  if (status == null) return strings.offline;
  if (error.isUnauthorized) return strings.signInAgain;
  if (TransferService.isUnsupported(error)) return strings.unsupported;
  if (status >= 500) return fallback;
  return error.message ?? fallback;
}
