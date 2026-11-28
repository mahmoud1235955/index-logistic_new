import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../domain/freight_repository.dart';

class HttpFreightRepository implements FreightRepository {
  HttpFreightRepository(this.auth);
  final HttpAuthRepository auth;

  @override
  Future<FreightRecord> read(String path) =>
      auth.requestWithSession(path, (url) => http.Request('GET', url));

  @override
  Future<FreightRecord> write(
    String path,
    FreightRecord body, {
    bool replace = false,
  }) => auth.requestWithSession(
    path,
    (url) => http.Request(replace ? 'PUT' : 'POST', url)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(body),
  );
}
