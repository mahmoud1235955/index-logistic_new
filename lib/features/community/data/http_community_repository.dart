import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../../access/domain/auth_repository.dart';
import '../domain/community_repository.dart';

class HttpCommunityRepository implements CommunityRepository {
  HttpCommunityRepository(this.auth);
  final HttpAuthRepository auth;

  @override
  Future<CommunityRecord> posts(Map<String, String> filters) => _publicRead(
    auth.baseUrl
        .resolve('community/posts')
        .replace(queryParameters: filters.isEmpty ? null : filters),
  );

  Future<CommunityRecord> _publicRead(Uri url) async {
    final response = await auth.client
        .get(url)
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      if (response.statusCode == 503) {
        try {
          final body = jsonDecode(utf8.decode(response.bodyBytes));
          if (body is Map && body['errorCode'] == 'COMMUNITY_LOCAL_ONLY') {
            throw const AuthFailure('COMMUNITY_LOCAL_ONLY');
          }
        } on FormatException {
          throw const AuthFailure('COMMUNITY_UNAVAILABLE');
        }
      }
      throw const AuthFailure('COMMUNITY_UNAVAILABLE');
    }
    return (jsonDecode(utf8.decode(response.bodyBytes)) as Map)
        .cast<String, Object?>();
  }

  @override
  Future<CommunityRecord> read(String path) =>
      auth.profile == null &&
          RegExp(r'^posts/[A-Za-z0-9-]+/comments(?:\?|$)').hasMatch(path)
      ? _publicRead(auth.baseUrl.resolve('community/$path'))
      : auth.requestWithSession(
          'community/$path',
          (url) => http.Request('GET', url),
        );

  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) => auth.requestWithSession(
    'community/$path',
    (url) => http.Request(replace ? 'PUT' : 'POST', url)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(body),
  );
}
