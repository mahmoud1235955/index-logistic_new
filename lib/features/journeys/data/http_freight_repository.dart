import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../domain/freight_repository.dart';

class HttpFreightRepository implements FreightRepository, FreightDocuments {
  HttpFreightRepository(this.auth);
  final HttpAuthRepository auth;

  @override
  Future<Uint8List> downloadDocument(String path) {
    if (!RegExp(
      r'^organizations/[a-f0-9-]+/freight/[a-f0-9-]+/leopard/documents/[a-f0-9-]+$',
    ).hasMatch(path)) {
      throw ArgumentError('Invalid Leopard document path');
    }
    return auth.privateBytesWithSession(path, null);
  }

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
