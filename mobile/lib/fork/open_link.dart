import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Whether another app opened [uri]. Without one, some phones throw instead of
/// answering.
Future<bool> openLinkOutside(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on PlatformException {
    return false;
  }
}
