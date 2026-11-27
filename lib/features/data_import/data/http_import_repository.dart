import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../domain/import_repository.dart';

class HttpImportRepository implements ImportRepository {
  HttpImportRepository(this.auth);

  final HttpAuthRepository auth;

  static String _path(String? organization) => organization == null
      ? 'directory/import-review'
      : 'organizations/${Uri.encodeComponent(organization)}/imports';

  Future<Map<String, dynamic>> _request(
    String method,
    String path, [
    Map<String, Object>? body,
  ]) => auth.requestWithSession(path, (url) {
    final request = http.Request(method, url);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    return request;
  });

  @override
  Future<ImportAccess> access() async {
    final result = await _request('GET', 'directory/import-access');
    return (
      organizations: _rows(result['organizations'])
          .map((row) => (id: row['id'] as String, name: row['name'] as String))
          .toList(),
      reviewer: result['reviewer'] == true,
    );
  }

  @override
  Future<ImportPage> list(String? organizationId, {String? after}) async {
    final prefix = _path(organizationId);
    final data = await _request(
      'GET',
      after == null
          ? prefix
          : '$prefix?after=${Uri.encodeQueryComponent(after)}',
    );
    return (
      batches: _rows(data['data']).map(_batch).toList(),
      next: data['nextCursor'] as String?,
    );
  }

  @override
  Future<ImportBatch> detail(String? organizationId, String id) async =>
      _batch(await _request('GET', '${_path(organizationId)}/$id'));

  @override
  Future<ImportBatch> upload(String organizationId, ImportUpload file) async =>
      _batch(
        await auth.requestWithSession(_path(organizationId), (url) {
          final request = http.MultipartRequest('POST', url)
            ..headers['Idempotency-Key'] = file.key
            ..fields.addAll({
              'source': file.source,
              'sourceReference': file.sourceReference,
              'license': file.license,
              'allowPublication': file.allowPublication.toString(),
            })
            ..files.add(
              http.MultipartFile.fromBytes(
                'file',
                file.bytes,
                filename: file.name,
              ),
            );
          return request;
        }),
      );

  @override
  Future<ImportBatch> preview(
    String organizationId,
    String id,
    Map<String, int> mapping,
  ) async => _batch(
    await _request('POST', '${_path(organizationId)}/$id/preview', mapping),
  );

  @override
  Future<ImportBatch> apply(
    String organizationId,
    String id,
    String previewToken,
  ) async => _batch(
    await _request('POST', '${_path(organizationId)}/$id/apply', {
      'previewToken': previewToken,
    }),
  );

  @override
  Future<ImportBatch> approve(
    String id,
    String reference,
    String publicSource,
  ) async => _batch(
    await _request('POST', '${_path(null)}/$id/approve', {
      'reference': reference,
      'publicSource': publicSource,
    }),
  );

  @override
  Future<ImportBatch> rollback(String? organizationId, String id) async =>
      _batch(await _request('POST', '${_path(organizationId)}/$id/rollback'));

  @override
  Future<List<ImportIssue>> errorReport(
    String organizationId,
    String id,
  ) async => _issues(
    (await _request('GET', '${_path(organizationId)}/$id/errors'))['errors'],
  );

  static Iterable<Map<String, dynamic>> _rows(Object? data) =>
      (data as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

  static List<ImportIssue> _issues(Object? data) => _rows(data)
      .map(
        (row) => (
          row: row['row'] as int,
          code: row['code'] as String,
          field: row['field'] as String?,
        ),
      )
      .toList();

  static ImportBatch _batch(Map<String, dynamic> row) => ImportBatch(
    id: row['id'] as String,
    fileName: row['fileName'] as String,
    status: ImportStatus.values.byName(row['status'] as String),
    rowCount: row['rowCount'] as int,
    createdCount: row['createdCount'] as int,
    source: row['source'] as String,
    sourceReference: row['sourceReference'] as String,
    license: row['license'] as String,
    allowPublication: row['allowPublication'] == true,
    headers: (row['headers'] as List<dynamic>).cast<String>(),
    mapping: (row['mapping'] as Map<String, dynamic>? ?? {})
        .cast<String, int>(),
    errors: _issues(row['errors']),
    preview: row['companies'] != null
        ? _rows(row['companies']).toList()
        : _rows(row['preview'])
              .map(
                (item) => <String, Object?>{
                  ...item['data'] as Map<String, dynamic>,
                  'importRowNumber': item['row'],
                },
              )
              .toList(),
    validCount: row['validCount'] as int?,
    previewToken: row['previewToken'] as String?,
  );
}
