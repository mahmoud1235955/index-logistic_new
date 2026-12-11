enum ReferenceField {
  country,
  destination,
  region,
  product,
  service,
  equipment,
  port,
  airport,
  permit,
  organizer,
  date,
  currency,
  carrier,
  tracking,
  source,
  temperature,
  language,
}

typedef ReferenceQuery = ({
  String category,
  Map<ReferenceField, String> fields,
});
typedef ReferenceRecord = ({
  String id,
  String titleEn,
  String titleAr,
  String summaryEn,
  String summaryAr,
  String source,
  Uri sourceUrl,
  String edition,
  DateTime effectiveFrom,
  DateTime effectiveThrough,
  DateTime reviewedAt,
  bool synthetic,
});

typedef ReferencePage = ({List<ReferenceRecord> records, String? nextCursor});

abstract interface class ReferenceProvider {
  Future<ReferencePage?> lookup(ReferenceQuery query, {String? after});
}

class LocalReferenceProvider implements ReferenceProvider {
  const LocalReferenceProvider();

  @override
  Future<ReferencePage?> lookup(ReferenceQuery query, {String? after}) async =>
      null;
}
