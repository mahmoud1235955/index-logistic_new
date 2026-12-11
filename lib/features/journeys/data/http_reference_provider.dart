import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/reference_lookup.dart';

class HttpReferenceProvider implements ReferenceProvider {
  const HttpReferenceProvider(this.baseUrl, this.client);

  final Uri baseUrl;
  final http.Client client;

  @override
  Future<ReferencePage?> lookup(ReferenceQuery query, {String? after}) async {
    final scope = {
      for (final entry in query.fields.entries)
        if (entry.key != ReferenceField.tracking &&
            entry.value.trim().isNotEmpty)
          entry.key.name: entry.value.trim(),
    };
    final uri = baseUrl
        .resolve('catalog/references')
        .replace(
          queryParameters: {
            'category': query.category,
            if (scope.isNotEmpty) 'scope': jsonEncode(scope),
            'after': ?after,
          },
        );
    final response = await client.get(uri).timeout(const Duration(seconds: 8));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) throw StateError('REFERENCE_UNAVAILABLE');
    final page = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    return (
      records: [
        for (final row in page['data'] as List)
          (
            id: row['id'] as String,
            titleEn: row['titleEn'] as String,
            titleAr: row['titleAr'] as String,
            summaryEn: row['summaryEn'] as String,
            summaryAr: row['summaryAr'] as String,
            source: row['sourceTitle'] as String,
            sourceUrl: _source(row['sourceUrl'] as String),
            edition: row['edition'] as String,
            effectiveFrom: DateTime.parse(row['effectiveFrom'] as String),
            effectiveThrough: DateTime.parse(row['effectiveThrough'] as String),
            reviewedAt: DateTime.parse(row['reviewedAt'] as String),
            synthetic: row['synthetic'] as bool,
          ),
      ],
      nextCursor: page['nextCursor'] as String?,
    );
  }

  Uri _source(String value) {
    final uri = Uri.parse(value);
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const FormatException('Invalid reference source');
    }
    return uri;
  }
}
