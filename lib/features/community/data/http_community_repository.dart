import 'dart:convert';
import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';

import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../../access/domain/auth_repository.dart';
import '../domain/community_repository.dart';

class HttpCommunityRepository
    implements CommunityRepository, CommunityMediaRepository {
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
          RegExp(
            r'^(?:posts/[a-f0-9-]+/(?:comments|attachments)|companies/[a-f0-9-]+/quote-reviews)(?:\?|$)',
          ).hasMatch(path)
      ? _publicRead(auth.baseUrl.resolve('community/$path'))
      : auth.requestWithSession(
          'community/$path',
          (url) => http.Request('GET', url),
        );

  @override
  Future<void> uploadAttachment(
    String path,
    Uint8List bytes,
    String mime,
  ) async {
    await auth.requestWithSession(
      'community/$path',
      (url) => http.MultipartRequest('POST', url)
        ..files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: 'attachment',
            contentType: MediaType.parse(mime),
          ),
        ),
    );
  }

  @override
  Future<Uint8List> downloadAttachment(String path, String mime) async {
    if (!RegExp(
      r'^attachments/[a-f0-9-]+/content\?expires=\d{13}&token=[a-f0-9]{64}$',
    ).hasMatch(path)) {
      throw const AuthFailure('ATTACHMENT_UNAVAILABLE');
    }
    if (auth.profile != null) {
      return auth.privateBytesWithSession('community/$path', null, mime: mime);
    }
    final response = await auth.client
        .get(auth.baseUrl.resolve('community/$path'))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 ||
        response.headers['content-type']?.split(';').first != mime) {
      throw const AuthFailure('ATTACHMENT_UNAVAILABLE');
    }
    return response.bodyBytes;
  }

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
