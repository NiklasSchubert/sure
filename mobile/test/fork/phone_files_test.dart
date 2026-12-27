import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/phone_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const files = PhoneFiles();
  final calls = <MethodCall>[];

  void answer(Object? Function() respond) {
    messenger.setMockMethodCallHandler(PhoneFiles.channel, (call) async {
      calls.add(call);
      return respond();
    });
  }

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(PhoneFiles.channel, null));

  Matcher failsBecause(PhoneFilesFailure reason) =>
      throwsA(isA<PhoneFilesException>().having((e) => e.reason, 'reason', reason));

  test('gives the picked file with its extension', () async {
    answer(() => {'path': '/cache/picked/1/file', 'name': 'Auszug 1.2024.PDF', 'size': 12});

    final picked = await files.pick(mimeTypes: ['application/pdf'], maxBytes: 100);

    expect(picked?.file.path, '/cache/picked/1/file');
    expect((picked?.name, picked?.size, picked?.extension), ('Auszug 1.2024.PDF', 12, '.pdf'));
    expect(calls.single.arguments, {'mimeTypes': ['application/pdf'], 'maxBytes': 100});
  });

  test('nothing picked and no place chosen are no failures', () async {
    answer(() => null);

    expect(await files.pick(mimeTypes: const [], maxBytes: 1), isNull);
    expect(await files.save(File('/a'), mimeType: 'application/zip'), isFalse);
  });

  for (final (code, reason) in [
    ('too_large', PhoneFilesFailure.tooLarge),
    ('unavailable', PhoneFilesFailure.unavailable),
    ('failed', PhoneFilesFailure.failed),
  ]) {
    test('tells $code apart', () async {
      answer(() => throw PlatformException(code: code));

      await expectLater(files.pick(mimeTypes: const [], maxBytes: 1), failsBecause(reason));
    });
  }

  test('a platform without the channel has no file access', () async {
    await expectLater(files.newExport('a.zip'), failsBecause(PhoneFilesFailure.unavailable));
    for (final handOver in [files.open, files.share]) {
      await expectLater(
        handOver(File('/a'), mimeType: 'application/zip'),
        failsBecause(PhoneFilesFailure.unavailable),
      );
    }
    // Nobody could do anything about it
    await files.delete(File('/a'));
  });
}
