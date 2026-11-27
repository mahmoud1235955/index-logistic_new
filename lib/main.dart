import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'app.dart';
import 'features/access/data/http_auth_repository.dart';

void main() {
  const api = String.fromEnvironment(
    'INDEX_API_URL',
    defaultValue: 'http://127.0.0.1:3000/api/v1/',
  );
  runApp(
    IndexLogisticsApp(
      showSplash: true,
      authRepository: HttpAuthRepository(
        Uri.parse(api.endsWith('/') ? api : '$api/'),
        http.Client(),
      ),
    ),
  );
}
