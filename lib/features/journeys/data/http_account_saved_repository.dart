import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../domain/account_saved_repository.dart';
import '../domain/local_workspace.dart';

class HttpAccountSavedRepository implements AccountSavedRepository {
  HttpAccountSavedRepository(this.auth);

  final HttpAuthRepository auth;
  static const _path = 'me/directory-saves';

  @override
  Future<List<SavedItem>> list() async {
    final result = await auth.requestWithSession(
      '$_path?includeFollows=1',
      (url) => http.Request('GET', url),
    );
    return [
      for (final row in (result['data'] as List).cast<Map<String, dynamic>>())
        (
          id: row['id'] as String,
          kind: SavedKind.values.byName(row['kind'] as String),
          english: row['nameEn'] as String,
          arabic: row['nameAr'] as String,
        ),
    ];
  }

  @override
  Future<void> setSaved(SavedItem item, bool saved) async {
    await auth.requestWithSession(
      '$_path/${item.kind.name}/${Uri.encodeComponent(item.id)}',
      (url) => http.Request(saved ? 'PUT' : 'DELETE', url),
    );
  }
}
