import 'dart:io';

import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';

class FamilyExport {
  static const _stuckAfter = Duration(hours: 1);

  final String id;
  final String status;
  final String filename;
  final bool isDownloadable;
  final int? byteSize;
  final DateTime createdAt;
  final DateTime updatedAt;

  const FamilyExport({
    required this.id,
    required this.status,
    required this.filename,
    required this.isDownloadable,
    required this.byteSize,
    required this.createdAt,
    required this.updatedAt,
  });

  factory FamilyExport.fromJson(Map<String, dynamic> json) {
    final file = json['file'];
    final byteSize = file is Map ? file['byte_size'] : null;
    return FamilyExport(
      id: json['id'].toString(),
      status: json['status'].toString(),
      filename: json['filename'].toString(),
      isDownloadable: json['downloadable'] == true,
      byteSize: byteSize is int ? byteSize : null,
      createdAt: DateTime.parse(json['created_at'].toString()).toLocal(),
      updatedAt: DateTime.parse(json['updated_at'].toString()).toLocal(),
    );
  }

  bool get isInProgress => status == 'pending' || status == 'processing';
  bool get hasFailed => status == 'failed';

  /// From when on the server lets the user give up on it.
  bool isStuck(DateTime now) => isInProgress && now.difference(updatedAt) > _stuckAfter;
}

/// Every method throws [ForkApiException].
class FamilyExportService {
  static const _path = '/api/v1/family_exports';
  static const mimeType = 'application/zip';

  final ForkApiClient _api;

  FamilyExportService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// The newest first.
  Future<List<FamilyExport>> fetchAll({required String accessToken}) async {
    final all = await _api.getAllPages(_path, accessToken: accessToken, key: 'data');
    return all.map(FamilyExport.fromJson).toList();
  }

  Future<FamilyExport> create({required String accessToken}) async =>
      _parse(await _api.post(_path, accessToken: accessToken));

  Future<FamilyExport> giveUp({required String accessToken, required String id}) async =>
      _parse(await _api.post('${_pathOf(id)}/cancel', accessToken: accessToken));

  Future<void> delete({required String accessToken, required String id}) =>
      _api.delete(_pathOf(id), accessToken: accessToken);

  Future<void> download({
    required String accessToken,
    required FamilyExport export,
    required File target,
    required TransferProgress onProgress,
    required TransferCancellation cancellation,
  }) =>
      _api.download(
        '${_pathOf(export.id)}/download',
        accessToken: accessToken,
        target: target,
        expectedBytes: export.byteSize,
        onProgress: onProgress,
        cancellation: cancellation,
      );

  static String _pathOf(String id) => '$_path/${Uri.encodeComponent(id)}';

  static FamilyExport _parse(Object? body) {
    final data = body is Map ? body['data'] : null;
    if (data is! Map<String, dynamic>) throw const ForkApiException(200);
    return FamilyExport.fromJson(data);
  }
}
