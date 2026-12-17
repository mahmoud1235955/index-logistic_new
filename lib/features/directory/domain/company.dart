enum CompanyTrustStatus { sample, unclaimed, claimed, reviewed, verified }

typedef CompanyProduct = ({
  String id,
  String nameEn,
  String nameAr,
  String? source,
  DateTime? reviewedAt,
});

/// Evidence required before a verified badge can be shown.
///
/// Values are intentionally absent from local demo fixtures. A data provider
/// must supply the actual source, review date, and evidence reference.
class CompanyVerificationEvidence {
  const CompanyVerificationEvidence({
    required this.source,
    required this.reviewedAt,
    required this.reference,
  });

  final String source;
  final DateTime reviewedAt;
  final String reference;

  bool get isComplete =>
      source.trim().isNotEmpty && reference.trim().isNotEmpty;
}

class Company {
  const Company({
    required this.name,
    required this.category,
    required this.location,
    required this.initials,
    required this.accent,
    this.country,
    this.countryAr,
    this.businessActivityAr,
    this.productCategory,
    this.productCategoryAr,
    this.lastReviewedAt,
    this.primaryDataSource,
    this.sectorId,
    this.trustStatus = CompanyTrustStatus.sample,
    this.verificationEvidence,
    this.id,
    this.nameAr,
    this.isPublicProfile = false,
    this.officialWebsite,
    this.sectorIds = const [],
    this.categoryIds = const [],
    this.products = const [],
    this.branches = const [],
  });

  final String name;
  final String? id, nameAr;
  final bool isPublicProfile;
  final Uri? officialWebsite;
  final List<String> sectorIds;
  final List<String> categoryIds;
  final List<CompanyProduct> products;
  final List<({String nameAr, String nameEn, String cityAr, String cityEn})>
  branches;

  String localizedName(bool arabic) => arabic ? nameAr ?? name : name;
  bool inSector(String id) => sectorId == id || sectorIds.contains(id);

  /// English business activity. Kept as `category` for existing callers.
  final String category;
  final String? businessActivityAr;
  final String? country;
  final String? countryAr;
  final String? productCategory;
  final String? productCategoryAr;
  final String location;
  final String initials;
  final int accent;
  final DateTime? lastReviewedAt;
  final String? primaryDataSource;
  final String? sectorId;
  final CompanyTrustStatus trustStatus;
  final CompanyVerificationEvidence? verificationEvidence;

  String get businessActivity => category;

  bool get isVerified =>
      !isPublicProfile &&
      trustStatus == CompanyTrustStatus.verified &&
      verificationEvidence?.isComplete == true;

  DateTime? get effectiveReviewedAt =>
      lastReviewedAt ?? (isVerified ? verificationEvidence!.reviewedAt : null);

  String? get effectiveDataSource =>
      primaryDataSource ?? (isVerified ? verificationEvidence!.source : null);
}
