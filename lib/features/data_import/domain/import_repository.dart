import 'dart:typed_data';

typedef ImportOrganization = ({String id, String name});
typedef ImportAccess = ({
  List<ImportOrganization> organizations,
  bool reviewer,
});
typedef ImportPage = ({List<ImportBatch> batches, String? next});
typedef ImportUpload = ({
  String name,
  Uint8List bytes,
  String key,
  String source,
  String sourceReference,
  String license,
  bool allowPublication,
});
typedef ImportIssue = ({int row, String code, String? field});

enum ImportStatus { uploaded, validated, applied, approved, rolledBack }

class ImportBatch {
  const ImportBatch({
    required this.id,
    required this.fileName,
    required this.status,
    required this.rowCount,
    required this.createdCount,
    required this.source,
    required this.sourceReference,
    required this.license,
    required this.allowPublication,
    required this.headers,
    this.mapping = const {},
    this.errors = const [],
    this.preview = const [],
    this.validCount,
    this.previewToken,
  });

  final String id, fileName, source, sourceReference, license;
  final ImportStatus status;
  final int rowCount, createdCount;
  final bool allowPublication;
  final List<String> headers;
  final Map<String, int> mapping;
  final List<ImportIssue> errors;
  final List<Map<String, Object?>> preview;
  final int? validCount;
  final String? previewToken;
}

abstract interface class ImportRepository {
  Future<ImportAccess> access();
  Future<ImportPage> list(String? organizationId, {String? after});
  Future<ImportBatch> detail(String? organizationId, String id);
  Future<ImportBatch> upload(String organizationId, ImportUpload file);
  Future<ImportBatch> preview(
    String organizationId,
    String id,
    Map<String, int> mapping,
  );
  Future<ImportBatch> apply(
    String organizationId,
    String id,
    String previewToken,
  );
  Future<ImportBatch> approve(String id, String reference, String publicSource);
  Future<ImportBatch> rollback(String? organizationId, String id);
  Future<List<ImportIssue>> errorReport(String organizationId, String id);
}
