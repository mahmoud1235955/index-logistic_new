import 'company.dart';

typedef DirectoryPage<T> = ({List<T> items, String? next});
typedef DirectoryCountry = ({String code, String nameAr, String nameEn});
typedef DirectoryProduct = ({
  String id,
  String english,
  String arabic,
  String? country,
  String? sector,
  String? category,
  String hs,
});

abstract interface class DirectoryRepository {
  Future<List<DirectoryCountry>> getCountries();
  Future<DirectoryPage<Company>> getCompanies({
    String? query,
    String? sector,
    String? country,
    String? category,
    String? after,
  });
  Future<DirectoryPage<DirectoryProduct>> getProducts({
    String? query,
    String? sector,
    String? country,
    String? after,
  });
}
