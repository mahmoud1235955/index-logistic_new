import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../catalog/domain/service_category.dart';
import '../../home/data/home_mock_data.dart';
import '../../home/domain/home_repository.dart';
import '../../home/domain/sector.dart';
import '../../search/domain/search_repository.dart';
import '../domain/company.dart';
import '../domain/directory_repository.dart';
import '../domain/trade_explorer_repository.dart';

class HttpDirectoryRepository
    implements
        DirectoryRepository,
        CategoryRepository,
        HomeRepository,
        TradeExplorerRepository,
        SearchRepository {
  HttpDirectoryRepository(this.baseUrl, this.client);

  final Uri baseUrl;
  final http.Client client;

  @override
  Future<TradePage> tradeCountries(Map<String, String> filters) =>
      _tradePage('trade-explorer/countries', filters);

  @override
  Future<TradePage> tradeDashboard(
    String country,
    TradeFlow flow,
    TradeTab tab,
    Map<String, String> filters,
  ) => _tradePage(
    'trade-explorer/countries/$country/${flow.name}/${tab.name}',
    filters,
  );

  Future<TradePage> _tradePage(String path, Map<String, String> filters) async {
    final response = await _get(path, filters);
    return (
      rows: _rows(response['data']).toList(),
      next: response['nextCursor'] as String?,
    );
  }

  @override
  List<ServiceCategory> categories = const [];

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String?> query,
  ) async {
    final parameters = {
      for (final item in query.entries)
        if (item.value != null && item.value!.isNotEmpty) item.key: item.value!,
    };
    try {
      final response = await client
          .get(
            baseUrl
                .resolve(path)
                .replace(
                  queryParameters: parameters.isEmpty ? null : parameters,
                ),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        throw const HomeRepositoryException(HomeRepositoryFailureKind.error);
      }
      return _object(jsonDecode(utf8.decode(response.bodyBytes)));
    } on TimeoutException {
      throw const HomeRepositoryException(HomeRepositoryFailureKind.offline);
    } on http.ClientException {
      throw const HomeRepositoryException(HomeRepositoryFailureKind.offline);
    }
  }

  static Map<String, dynamic> _object(Object? row) =>
      row as Map<String, dynamic>;
  static Iterable<Map<String, dynamic>> _rows(Object? rows) =>
      (rows as List<dynamic>).map(_object);

  @override
  Future<List<ServiceCategory>> loadCategories() async {
    final response = await _get('catalog/categories', {
      'limit': '35',
      'include': 'metadata',
    });
    final values = _rows(response['data'])
        .map((row) {
          final future = row['futurePhase'] as String?;
          return ServiceCategory(
            id: row['id'] as String,
            slug: row['slug'] as String,
            nameAr: row['nameAr'] as String,
            nameEn: row['nameEn'] as String,
            descriptionAr: row['descriptionAr'] as String,
            descriptionEn: row['descriptionEn'] as String,
            type: CategoryType.values.byName(row['type'] as String),
            futureCapability: future == null
                ? null
                : CategoryCapability(
                    nameAr: row['futureNameAr'] as String,
                    nameEn: row['futureNameEn'] as String,
                    phase: CategoryPhase.values.byName(future),
                  ),
          );
        })
        .toList(growable: false);
    categories = List.unmodifiable(values);
    return categories;
  }

  @override
  Future<List<Sector>> getSectors() async {
    final response = await _get('catalog/sectors', const {});
    return _rows(response['data'])
        .map((row) {
          final id = row['id'] as String;
          final visual = HomeMockData.sectors.firstWhere(
            (sector) => sector.id == id,
          );
          return Sector(
            id: id,
            titleAr: row['nameAr'] as String,
            titleEn: row['nameEn'] as String,
            descriptionAr: row['descriptionAr'] as String,
            descriptionEn: row['descriptionEn'] as String,
            icon: visual.icon,
            tint: visual.tint,
          );
        })
        .toList(growable: false);
  }

  @override
  Future<List<Company>> getFeaturedCompanies() async =>
      (await getCompanies()).items.take(6).toList(growable: false);

  @override
  Future<List<DirectoryCountry>> getCountries() async {
    final countries = <DirectoryCountry>[];
    String? after;
    do {
      final response = await _get('directory/countries', {
        'limit': '50',
        'after': after,
      });
      countries.addAll(
        _rows(response['data']).map(
          (row) => (
            code: row['code'] as String,
            nameAr: row['nameAr'] as String,
            nameEn: row['nameEn'] as String,
          ),
        ),
      );
      final next = response['nextCursor'] as String?;
      if (next != null && next == after) {
        throw const HomeRepositoryException(HomeRepositoryFailureKind.error);
      }
      after = next;
    } while (after != null);
    return countries;
  }

  @override
  Future<DirectoryPage<Company>> getCompanies({
    String? query,
    String? sector,
    String? country,
    String? category,
    String? after,
  }) async {
    final response = await _get('directory/companies', {
      'q': query,
      'sector': sector,
      'country': country,
      'category': category,
      'after': after,
    });
    return (
      items: _rows(response['data']).map(_company).toList(growable: false),
      next: response['nextCursor'] as String?,
    );
  }

  @override
  Future<DirectoryPage<DirectoryProduct>> getProducts({
    String? query,
    String? sector,
    String? country,
    String? after,
  }) async {
    if (country != null) {
      final page = await find(
        SearchFilters(
          entity: SearchEntity.product,
          query: query ?? '',
          sector: sector,
          country: country,
        ),
        after: after,
      );
      return (
        items: await Future.wait(
          page.items.map((hit) => searchProduct(hit.id)),
        ),
        next: page.next,
      );
    }
    final response = await _get('directory/products', {
      'q': query,
      'sector': sector,
      'after': after,
    });
    return (
      items: _rows(response['data']).map(_product).toList(growable: false),
      next: response['nextCursor'] as String?,
    );
  }

  @override
  Future<DirectoryPage<SearchHit>> find(
    SearchFilters filters, {
    String? after,
  }) async {
    final response = await _get('search', {
      'q': filters.query.trim(),
      'type': filters.entity?.name,
      'country': filters.country,
      'sector': filters.sector,
      'activity': filters.activity.trim(),
      'verification': filters.verification?.name,
      'after': after,
    });
    return (
      items: _rows(response['data'])
          .map(
            (row) => (
              id: row['id'] as String,
              entity: SearchEntity.values.byName(row['type'] as String),
              nameAr: row['nameAr'] as String,
              nameEn: row['nameEn'] as String,
              country: row['countryCode'] as String?,
              code: row['code'] as String?,
              verification: SearchVerification.values
                  .where((value) => value.name == row['verification'])
                  .firstOrNull,
              system: row['system'] as String?,
              edition: row['edition'] as String?,
            ),
          )
          .toList(growable: false),
      next: response['nextCursor'] as String?,
    );
  }

  @override
  Future<Company> searchCompany(String id) async => _company(
    await _get('directory/companies/${Uri.encodeComponent(id)}', const {}),
  );

  @override
  Future<DirectoryProduct> searchProduct(String id) async => _product(
    await _get('directory/products/${Uri.encodeComponent(id)}', const {}),
  );

  DirectoryProduct _product(Map<String, dynamic> row) => (
    id: row['id'] as String,
    english: row['nameEn'] as String,
    arabic: row['nameAr'] as String,
    country: null,
    sector: null,
    category: null,
    hs: _rows(row['hsClassifications'])
        .map((link) {
          final code = _object(link['hsCode']);
          return "${code['code']} (${code['countryCode']}, ${code['system']} ${code['edition']})";
        })
        .join(', '),
  );

  Company _company(Map<String, dynamic> row) {
    final country = _object(row['country']);
    final english = row['nameEn'] as String;
    final source = row['source'] as String?;
    final reviewed = DateTime.tryParse(row['reviewedAt'] as String? ?? '');
    final reference = row['publicReviewReference'] as String?;
    final status = switch (row['reviewStatus']) {
      'verified' => CompanyTrustStatus.verified,
      'reviewed' => CompanyTrustStatus.reviewed,
      _ => CompanyTrustStatus.unclaimed,
    };
    final products = _rows(row['products']).toList();
    // V2 public profiles expose a website field; operational company rows omit it.
    final isPublicProfile = row.containsKey('website');
    final value = row['website'];
    final website = value is String ? Uri.tryParse(value) : null;
    return Company(
      id: row['id'] as String,
      name: english,
      isPublicProfile: isPublicProfile,
      officialWebsite:
          website != null &&
              website.scheme == 'https' &&
              website.host.isNotEmpty &&
              website.userInfo.isEmpty &&
              !website.hasQuery &&
              !website.hasFragment
          ? website
          : null,
      nameAr: row['nameAr'] as String,
      country: country['nameEn'] as String,
      countryAr: country['nameAr'] as String,
      category: row['activityEn'] as String,
      businessActivityAr: row['activityAr'] as String,
      location: country['nameEn'] as String,
      initials: english
          .trim()
          .split(RegExp(r'\s+'))
          .take(2)
          .map((word) => String.fromCharCode(word.runes.first))
          .join()
          .toUpperCase(),
      accent: 0xFF24634D,
      lastReviewedAt: reviewed,
      primaryDataSource: source,
      trustStatus: status,
      verificationEvidence:
          reviewed == null || reference == null || source == null
          ? null
          : CompanyVerificationEvidence(
              source: source,
              reviewedAt: reviewed,
              reference: reference,
            ),
      sectorIds: _rows(
        row['sectors'],
      ).map((sector) => sector['id'] as String).toList(),
      categoryIds: _rows(
        row['categories'] ?? const [],
      ).map((category) => category['id'] as String).toList(growable: false),
      productCategory: products.isEmpty
          ? null
          : products.map((r) => r['nameEn']).join(', '),
      products: products
          .map(
            (row) => (
              id: row['id'] as String,
              nameEn: row['nameEn'] as String,
              nameAr: row['nameAr'] as String,
              source: row['source'] as String?,
              reviewedAt: DateTime.tryParse(row['reviewedAt'] as String? ?? ''),
            ),
          )
          .toList(growable: false),
      productCategoryAr: products.isEmpty
          ? null
          : products.map((r) => r['nameAr']).join('، '),
      branches: _rows(row['branches'])
          .map(
            (branch) => (
              nameAr: branch['nameAr'] as String,
              nameEn: branch['nameEn'] as String,
              cityAr: branch['cityAr'] as String,
              cityEn: branch['cityEn'] as String,
            ),
          )
          .toList(),
    );
  }
}
