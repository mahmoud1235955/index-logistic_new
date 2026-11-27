import '../../directory/domain/company.dart';
import '../../directory/domain/directory_repository.dart';

enum SearchEntity { company, product, hsCode, category }

enum SearchVerification { reviewed, verified }

class SearchFilters {
  const SearchFilters({
    this.query = '',
    this.entity,
    this.country,
    this.sector,
    this.activity = '',
    this.verification,
  });

  final String query, activity;
  final SearchEntity? entity;
  final String? country, sector;
  final SearchVerification? verification;

  bool get active =>
      query.trim().isNotEmpty ||
      activity.trim().isNotEmpty ||
      entity != null ||
      country != null ||
      sector != null ||
      verification != null;

  SearchFilters withQuery(String value) => SearchFilters(
    query: value,
    entity: entity,
    country: country,
    sector: sector,
    activity: activity,
    verification: verification,
  );
}

typedef SearchHit = ({
  String id,
  SearchEntity entity,
  String nameAr,
  String nameEn,
  String? country,
  SearchVerification? verification,
  String? code,
  String? system,
  String? edition,
});

abstract interface class SearchRepository {
  Future<DirectoryPage<SearchHit>> find(SearchFilters filters, {String? after});
  Future<List<DirectoryCountry>> getCountries();
  Future<Company> searchCompany(String id);
  Future<DirectoryProduct> searchProduct(String id);
}
