import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../domain/evidence_repository.dart';

class HttpEvidenceRepository implements EvidenceRepository {
  const HttpEvidenceRepository(this.auth);
  final HttpAuthRepository auth;

  @override
  Future<List<EvidenceRecord>> documents(String? claimId) async {
    final path = claimId == null ? 'assigned' : 'claims/$claimId';
    final response = await auth.requestWithSession(
      'claim-evidence/$path',
      (url) => http.Request('GET', url),
    );
    return (response['data'] as List).cast<EvidenceRecord>();
  }

  @override
  Future<void> upload(String claimId, Uint8List bytes) async {
    await auth.requestWithSession(
      'claim-evidence/claims/$claimId',
      (url) => http.MultipartRequest('POST', url)
        ..files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: 'evidence.pdf'),
        ),
    );
  }

  Future<EvidenceRecord> _action(
    String id,
    String action,
    EvidenceRecord data,
  ) => auth.requestWithSession(
    'claim-evidence/$id/$action',
    (url) => http.Request('POST', url)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(data),
  );

  @override
  Future<void> action(String id, String action, [EvidenceRecord? data]) async {
    await _action(id, action, data ?? {});
  }

  @override
  Future<Uint8List> download(String id) async {
    final access = await _action(id, 'access', {});
    return auth.privateBytesWithSession('claim-evidence/$id/download', {
      'code': access['code'] as String,
    });
  }
}
