import 'dart:io';

import 'package:sure_mobile/fork/phone_files.dart';

class FakePhoneFiles implements PhoneFiles {
  final calls = <String>[];
  PickedFile? picked;
  PhoneFilesException? failure;
  bool isPlaceChosen = true;
  bool lacksViewer = false;

  FakePhoneFiles({this.picked});

  void _call(String call) {
    calls.add(call);
    final failure = this.failure;
    if (failure != null) throw failure;
  }

  @override
  Future<PickedFile?> pick({required List<String> mimeTypes, required int maxBytes}) async {
    _call('pick up to $maxBytes');
    return picked;
  }

  @override
  Future<File> newExport(String name) async {
    _call('new $name');
    return File('/cache/$name');
  }

  @override
  Future<bool> save(File export, {required String mimeType}) async {
    _call('save ${export.path} as $mimeType');
    return isPlaceChosen;
  }

  @override
  Future<void> open(File export, {required String mimeType}) async {
    calls.add('open ${export.path} as $mimeType');
    if (lacksViewer) throw const PhoneFilesException(PhoneFilesFailure.unavailable);
  }

  @override
  Future<void> share(File export, {required String mimeType}) async =>
      _call('share ${export.path} as $mimeType');

  @override
  Future<void> delete(File file) async => calls.add('delete ${file.path}');

  @override
  Future<void> deleteAll() async => calls.add('delete all');
}

PickedFile pickedFile(String name, {int size = 100}) =>
    PickedFile(file: File('/cache/picked'), name: name, size: size);
