import '../failed_upload.dart';
import 'feature_strings.dart';

class FailedUploadStrings extends FeatureStrings {
  const FailedUploadStrings(super.locale);
  FailedUploadStrings.of(super.context) : super.of();

  String get title => text(en: 'Not uploaded', de: 'Nicht hochgeladen');
  String explanation(String name) => text(
        en: '"$name" could not be uploaded and is only on this device. Try again, or discard it for good.',
        de: '„$name“ konnte nicht hochgeladen werden und liegt nur auf diesem Gerät. Versuch es erneut oder verwirf die Transaktion endgültig.',
      );
  String get tryAgain => text(en: 'Try again', de: 'Erneut versuchen');
  String get discard => text(en: 'Discard', de: 'Verwerfen');
  String get discarded => text(en: 'Transaction discarded', de: 'Transaktion verworfen');

  String uploaded(Set<UploadLabel> leftOut) {
    if (leftOut.isEmpty) return text(en: 'Transaction uploaded', de: 'Transaktion hochgeladen');

    final names = [
      for (final label in leftOut)
        switch (label) {
          UploadLabel.category => text(en: 'category', de: 'Kategorie'),
          UploadLabel.merchant => text(en: 'merchant', de: 'Händler'),
          UploadLabel.tags => text(en: 'tags', de: 'Tags'),
        },
    ].join(', ');
    return text(
      en: 'Uploaded without what no longer exists: $names',
      de: 'Hochgeladen ohne das, was es nicht mehr gibt: $names',
    );
  }

  /// [error] is what TransactionsService answered.
  String failure(String? error) {
    if (error == 'unauthorized') return signInAgain;
    final uploadFailed = text(
      en: 'The transaction could not be uploaded',
      de: 'Die Transaktion konnte nicht hochgeladen werden',
    );
    final hasReason = error != null && !error.startsWith('Network error');
    return hasReason ? '$uploadFailed: $error' : uploadFailed;
  }
}
