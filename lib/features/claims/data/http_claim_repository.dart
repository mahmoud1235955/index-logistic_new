import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../domain/claim_repository.dart';

class HttpClaimRepository implements ClaimRepository {
  HttpClaimRepository(this.auth);
  final HttpAuthRepository auth;

  Future<Map<String, dynamic>> _request(
    String path, {
    Map<String, String>? body,
  }) => auth.requestWithSession('company-claims$path', (url) {
    final request = http.Request(body == null ? 'GET' : 'POST', url);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    return request;
  });

  @override
  Future<List<ClaimEntry>> list({required bool review}) async {
    final response = await _request(review ? '/review' : '');
    return (response['data'] as List)
        .map<ClaimEntry>(
          (row) => (
            id: row['id'] as String,
            state: row['state'] as String,
            nameAr: row['company']['nameAr'] as String,
            nameEn: row['company']['nameEn'] as String,
            history: (row['events'] as List)
                .map<String>((event) => event['action'] as String)
                .toList(),
          ),
        )
        .toList();
  }

  @override
  Future<void> submit(String companyId) async {
    await _request(
      '/company/${Uri.encodeComponent(companyId)}',
      body: const {},
    );
  }

  @override
  Future<void> dispute(String companyId) async {
    await _request(
      '/company/${Uri.encodeComponent(companyId)}/dispute',
      body: const {},
    );
  }

  @override
  Future<void> action(String id, String action) async {
    await _request(
      '/${Uri.encodeComponent(id)}/actions/${Uri.encodeComponent(action)}',
      body: const {},
    );
  }

  @override
  Future<void> decide(String id, String action, String reason) async {
    await _request(
      '/${Uri.encodeComponent(id)}/decision',
      body: {'action': action, 'reason': reason},
    );
  }

  @override
  Future<DateTime> verifiedUntil(String id) async {
    final result = await _request('/${Uri.encodeComponent(id)}/representation');
    return DateTime.parse(result['expiresAt'] as String).toLocal();
  }
}
