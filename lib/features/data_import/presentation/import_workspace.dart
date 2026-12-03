import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../access/domain/auth_repository.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/import_repository.dart';
import 'import_cubit.dart';

class ImportWorkspace extends StatelessWidget {
  const ImportWorkspace({super.key, required this.copy});
  final AppCopy copy;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => ImportCubit(context.read<ImportRepository>())..load(),
    child: _ImportView(copy),
  );
}

const _fields = <(String, String, String, bool)>[
  ('nameAr', 'Arabic company name', 'اسم الشركة بالعربية', true),
  ('nameEn', 'English company name', 'اسم الشركة بالإنجليزية', true),
  ('country', 'Country', 'الدولة', true),
  ('activityAr', 'Arabic activity', 'النشاط بالعربية', true),
  ('activityEn', 'English activity', 'النشاط بالإنجليزية', true),
  ('registrationId', 'Registration reference', 'مرجع التسجيل', false),
  ('contactEmail', 'Private email', 'بريد خاص', false),
  ('contactPhone', 'Private phone', 'هاتف خاص', false),
  ('website', 'Private website', 'موقع إلكتروني خاص', false),
];

class _ImportView extends StatefulWidget {
  const _ImportView(this.copy);
  final AppCopy copy;

  @override
  State<_ImportView> createState() => _ImportViewState();
}

class _ImportViewState extends State<_ImportView> {
  static const _fileLimit = 1024 * 1024;
  final _source = TextEditingController();
  final _reference = TextEditingController();
  final _license = TextEditingController();
  final _reviewRef = TextEditingController();
  final _publicSource = TextEditingController();
  final _mapping = <String, int>{};
  final _uploadForm = GlobalKey<FormState>();
  final _reviewForm = GlobalKey<FormState>();
  XFile? _file;
  bool _allow = false;
  bool _reading = false;
  String? _localError, _key, _intent;

  AppCopy get copy => widget.copy;

  @override
  void dispose() {
    for (final controller in [
      _source,
      _reference,
      _license,
      _reviewRef,
      _publicSource,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String _status(ImportStatus status) => switch (status) {
    ImportStatus.uploaded => copy.local('Uploaded', 'تم الرفع'),
    ImportStatus.validated => copy.local('Previewed', 'تمت المعاينة'),
    ImportStatus.applied => copy.local(
      'Private draft batch',
      'دفعة مسودات خاصة',
    ),
    ImportStatus.approved => copy.local(
      'Published after review',
      'منشورة بعد المراجعة',
    ),
    ImportStatus.rolledBack => copy.local('Rolled back', 'تم التراجع'),
  };

  String _error(String code) => switch (code) {
    'IMPORT_PREVIEW_CHANGED' => copy.local(
      'The staged mapping changed. Validate and preview again.',
      'تغيّر ربط الأعمدة. أعد التحقق والمعاينة.',
    ),
    'AUTH_REQUIRED' || 'INVALID_SESSION' => copy.local(
      'Sign in to use data imports.',
      'سجل الدخول لاستخدام استيراد البيانات.',
    ),
    'IDEMPOTENCY_CONFLICT' => copy.local(
      'This upload key belongs to different content.',
      'مفتاح الرفع مرتبط بمحتوى مختلف.',
    ),
    'INVALID_IMPORT_FILE' ||
    'INVALID_IMPORT_CONTENT' ||
    'IMPORT_LIMIT_OR_EMPTY' ||
    'IMPORT_CELL_LIMIT' ||
    'INVALID_IMPORT_HEADERS' => copy.local(
      'Use a UTF-8 CSV or single-sheet XLSX with unique column headers, up to 1 MiB and 200 data rows.',
      'استخدم CSV بترميز UTF-8 أو XLSX بورقة واحدة وعناوين أعمدة فريدة، حتى 1 ميبيبايت و200 صف.',
    ),
    'INDEPENDENT_REVIEW_REQUIRED' => copy.local(
      'Another authorized reviewer must approve this batch.',
      'يجب أن يوافق مراجع مخوّل آخر على الدفعة.',
    ),
    'IMPORT_CHANGED_ROLLBACK_BLOCKED' => copy.local(
      'The imported records changed. Rollback was blocked.',
      'تغيّرت السجلات المستوردة، لذلك تعذّر التراجع.',
    ),
    'LICENSE_FORBIDS_PUBLICATION' || 'IMPORT_CANNOT_PUBLISH' => copy.local(
      'This batch cannot be published. Check its license and country records.',
      'لا يمكن نشر هذه الدفعة. تحقق من الترخيص وسجلات الدول.',
    ),
    'DIRECTORY_REVIEW_REQUIRED' ||
    'IMPORT_PERMISSION_REQUIRED' ||
    'FORBIDDEN' => copy.local(
      'Your account lacks permission for this action.',
      'حسابك لا يملك صلاحية هذا الإجراء.',
    ),
    _ => copy.local(
      'The import action failed ($code).',
      'تعذّر إكمال إجراء الاستيراد ($code).',
    ),
  };

  @override
  Widget build(BuildContext context) => BlocConsumer<ImportCubit, ImportState>(
    listenWhen: (previous, next) =>
        previous.selected?.id != next.selected?.id ||
        previous.organization != next.organization,
    listener: (context, state) {
      _mapping
        ..clear()
        ..addAll(state.selected?.mapping ?? const {});
      final headers = state.selected?.headers ?? const <String>[];
      for (final field in _fields) {
        final index = headers.indexWhere(
          (header) =>
              header.toLowerCase().replaceAll(RegExp(r'[_\s-]'), '') ==
              field.$1.toLowerCase(),
        );
        if (index >= 0) _mapping.putIfAbsent(field.$1, () => index);
      }
    },
    builder: (context, state) {
      final cubit = context.read<ImportCubit>();
      final organizations =
          state.access?.organizations ?? const <ImportOrganization>[];
      final batch = state.selected;
      final busy = state.busy || _reading;
      return WorkspacePage(
        icon: Icons.upload_file_outlined,
        title: copy.local('Company data import', 'استيراد بيانات الشركات'),
        children: [
          WorkspaceNotice(
            copy: copy,
            message: copy.local(
              'Uploads and previews are private. A separate reviewer approves publication where the license allows it.',
              'الملفات المرفوعة ومعايناتها خاصة. يعتمد مراجع مستقل النشر إذا سمح الترخيص بذلك.',
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          if (state.error != null || _localError != null)
            Semantics(
              liveRegion: true,
              child: Text(_error(_localError ?? state.error!)),
            ),
          if (state.access == null && !busy)
            OutlinedButton(
              onPressed: cubit.load,
              child: Text(copy.local('Try again', 'إعادة المحاولة')),
            ),
          if (state.access != null && !state.canBrowse)
            Text(
              copy.local(
                'An organization owner or admin can import. The directory reviewer role is required to publish.',
                'يمكن لمالك المؤسسة أو مديرها الاستيراد. ويلزم دور مراجع الدليل للنشر.',
              ),
            ),
          if (state.canBrowse)
            DropdownButton<String>(
              isExpanded: true,
              value: state.organization ?? '',
              items: [
                for (final org in organizations)
                  DropdownMenuItem(value: org.id, child: Text(org.name)),
                if (state.access?.reviewer == true)
                  DropdownMenuItem(
                    value: '',
                    child: Text(copy.local('Reviewer queue', 'قائمة المراجعة')),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (value) {
                      setState(() {
                        _file = null;
                        _key = null;
                        _intent = null;
                        _localError = null;
                        for (final controller in [
                          _source,
                          _reference,
                          _license,
                          _reviewRef,
                          _publicSource,
                        ]) {
                          controller.clear();
                        }
                        _allow = false;
                      });
                      cubit.choose(value == '' ? null : value);
                    },
            ),
          if (state.organization != null) _upload(cubit, busy),
          if (state.canBrowse)
            ContentPanel(
              title: copy.local('Batches', 'الدفعات'),
              children: [
                if (state.batches.isEmpty)
                  Text(
                    copy.local(
                      'No batches in this view.',
                      'لا توجد دفعات في هذا العرض.',
                    ),
                  ),
                for (final item in state.batches)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: WorkspaceCard(
                      title: item.fileName,
                      subtitle: _status(item.status),
                      icon: Icons.table_chart_outlined,
                      onTap: busy ? null : () => cubit.select(item.id),
                    ),
                  ),
                if (state.next != null)
                  TextButton(
                    onPressed: busy ? null : cubit.more,
                    child: Text(copy.local('Load more', 'تحميل المزيد')),
                  ),
              ],
            ),
          if (batch != null) _batch(cubit, state.organization, batch, busy),
        ],
      );
    },
  );

  Widget _upload(ImportCubit cubit, bool busy) => ContentPanel(
    title: copy.local('Upload CSV or XLSX', 'رفع CSV أو XLSX'),
    children: [
      Form(
        key: _uploadForm,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdaptiveGrid(
              children: [
                _text(
                  _source,
                  copy.local('Dataset source', 'مصدر مجموعة البيانات'),
                  200,
                ),
                _text(
                  _reference,
                  copy.local('Private source reference', 'مرجع المصدر الخاص'),
                  300,
                ),
                _text(
                  _license,
                  copy.local(
                    'License or permission reference',
                    'مرجع الترخيص أو الإذن',
                  ),
                  300,
                ),
              ],
            ),
            CheckboxListTile(
              value: _allow,
              onChanged: busy
                  ? null
                  : (value) => setState(() => _allow = value ?? false),
              title: Text(
                copy.local(
                  'The license permits publication',
                  'الترخيص يسمح بالنشر',
                ),
              ),
            ),
            OutlinedButton(
              onPressed: busy ? null : _pick,
              child: Text(
                _file?.name ?? copy.local('Choose a file', 'اختر ملفاً'),
              ),
            ),
            FilledButton(
              onPressed: busy || _file == null ? null : () => _send(cubit),
              child: Text(copy.local('Upload for mapping', 'رفع لربط الأعمدة')),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _batch(
    ImportCubit cubit,
    String? organization,
    ImportBatch batch,
    bool busy,
  ) {
    final editable =
        batch.status == ImportStatus.uploaded ||
        batch.status == ImportStatus.validated;
    final canPreview =
        _fields
            .where((field) => field.$4)
            .every((field) => _mapping.containsKey(field.$1)) &&
        _mapping.values.toSet().length == _mapping.length;
    final canApply =
        batch.previewToken != null &&
        batch.validCount == batch.rowCount &&
        batch.errors.isEmpty &&
        mapEquals(batch.mapping, _mapping);
    final canRollback = organization != null
        ? batch.status != ImportStatus.approved &&
              batch.status != ImportStatus.rolledBack
        : batch.status == ImportStatus.approved;
    return ContentPanel(
      title: batch.fileName,
      children: [
        Text('${_status(batch.status)} · ${batch.rowCount}'),
        LabelValue(
          copy.local('Dataset source', 'مصدر مجموعة البيانات'),
          batch.source,
        ),
        LabelValue(
          copy.local('Private source reference', 'مرجع المصدر الخاص'),
          batch.sourceReference,
        ),
        LabelValue(
          copy.local('License or permission', 'الترخيص أو الإذن'),
          batch.license,
        ),
        if (batch.status == ImportStatus.applied ||
            batch.status == ImportStatus.approved)
          LabelValue(
            copy.local('New company records', 'سجلات الشركات الجديدة'),
            '${batch.createdCount}',
          ),
        if (editable && organization != null) ...[
          for (final field in _fields)
            Row(
              children: [
                Expanded(
                  child: Text(
                    copy.local(field.$2, field.$3) + (field.$4 ? ' *' : ''),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButton<int>(
                    isExpanded: true,
                    value: _mapping[field.$1] ?? -1,
                    items: [
                      DropdownMenuItem(
                        value: -1,
                        child: Text(copy.local('Choose column', 'اختر عموداً')),
                      ),
                      for (final (index, label) in batch.headers.indexed)
                        DropdownMenuItem(
                          value: index,
                          child: Text(label, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => setState(() {
                            if (value == null || value == -1) {
                              _mapping.remove(field.$1);
                            } else {
                              _mapping[field.$1] = value;
                            }
                          }),
                  ),
                ),
              ],
            ),
          OutlinedButton(
            onPressed: busy || !canPreview
                ? null
                : () => cubit.preview(Map.of(_mapping)),
            child: Text(copy.local('Validate and preview', 'تحقق وعاين')),
          ),
          FilledButton(
            onPressed: busy || !canApply ? null : cubit.apply,
            child: Text(
              copy.local('Import as private drafts', 'استيراد كمسودات خاصة'),
            ),
          ),
        ],
        if (batch.validCount != null)
          LabelValue(
            copy.local('Valid rows', 'الصفوف الصالحة'),
            '${batch.validCount}',
          ),
        for (final row in batch.preview)
          LabelValue(
            '#${row['importRowNumber']} · ${row['countryCode']}',
            [
              row[copy.isArabic ? 'nameAr' : 'nameEn'],
              row[copy.isArabic ? 'activityAr' : 'activityEn'],
              row['registrationId'],
              row['contactEmail'],
              row['contactPhone'],
              row['website'],
            ].whereType<String>().join(' · '),
          ),
        for (final issue in batch.errors)
          Text(
            '#${issue.row} · ${[issue.field, issue.code].whereType<String>().join(' · ')}',
          ),
        if (batch.errors.isNotEmpty && organization != null)
          OutlinedButton(
            onPressed: busy
                ? null
                : () => _copyReport(cubit, organization, batch.id),
            child: Text(copy.local('Copy error report', 'نسخ تقرير الأخطاء')),
          ),
        if (organization == null && batch.status == ImportStatus.applied)
          Form(
            key: _reviewForm,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _text(
                  _reviewRef,
                  copy.local('Public review reference', 'مرجع المراجعة العلني'),
                  300,
                ),
                _text(
                  _publicSource,
                  copy.local('Public source label', 'اسم المصدر العلني'),
                  200,
                ),
                FilledButton(
                  onPressed: busy || batch.preview.isEmpty
                      ? null
                      : () {
                          if (_reviewForm.currentState?.validate() ?? false) {
                            cubit.approve(
                              _reviewRef.text.trim(),
                              _publicSource.text.trim(),
                            );
                          }
                        },
                  child: Text(copy.local('Approve and publish', 'اعتماد ونشر')),
                ),
              ],
            ),
          ),
        if (canRollback)
          OutlinedButton(
            onPressed: busy ? null : () => _confirmRollback(cubit),
            child: Text(copy.local('Roll back batch', 'التراجع عن الدفعة')),
          ),
      ],
    );
  }

  Widget _text(TextEditingController controller, String label, int max) =>
      TextFormField(
        controller: controller,
        maxLength: max,
        decoration: InputDecoration(labelText: label, counterText: ''),
        validator: (value) => value == null || value.trim().isEmpty
            ? copy.local('Required', 'مطلوب')
            : null,
      );

  Future<void> _pick() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'CSV and Excel',
            extensions: ['csv', 'xlsx'],
            uniformTypeIdentifiers: [
              'public.comma-separated-values-text',
              'org.openxmlformats.spreadsheetml.sheet',
            ],
          ),
        ],
      );
      if (!mounted || file == null) return;
      setState(() {
        _file = file;
        _key = null;
        _intent = null;
        _localError = null;
      });
    } catch (_) {
      if (mounted) setState(() => _localError = 'INVALID_IMPORT_FILE');
    }
  }

  Future<void> _send(ImportCubit cubit) async {
    final file = _file;
    if (file == null || !(_uploadForm.currentState?.validate() ?? false)) {
      return;
    }
    final metadata = (
      source: _source.text.trim(),
      reference: _reference.text.trim(),
      license: _license.text.trim(),
      allow: _allow,
    );
    final intent = jsonEncode([
      metadata.source,
      metadata.reference,
      metadata.license,
      metadata.allow,
    ]);
    if (_intent != intent || _key == null) {
      _intent = intent;
      _key = _idempotencyKey();
    }
    setState(() {
      _reading = true;
      _localError = null;
    });
    try {
      final length = await file.length();
      if (length == 0 || length > _fileLimit) throw const FormatException();
      final bytes = await file.openRead(0, _fileLimit + 1).fold(
        BytesBuilder(copy: false),
        (buffer, chunk) {
          if (buffer.length + chunk.length > _fileLimit) {
            throw const FormatException();
          }
          return buffer..add(chunk);
        },
      );
      if (!mounted) return;
      await cubit.upload((
        name: file.name,
        bytes: bytes.takeBytes(),
        key: _key!,
        source: metadata.source,
        sourceReference: metadata.reference,
        license: metadata.license,
        allowPublication: metadata.allow,
      ));
      if (mounted && cubit.state.error == null) setState(() => _file = null);
    } catch (_) {
      if (mounted) setState(() => _localError = 'INVALID_IMPORT_FILE');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _copyReport(
    ImportCubit cubit,
    String organization,
    String id,
  ) async {
    try {
      final issues = await cubit.repository.errorReport(organization, id);
      await Clipboard.setData(
        ClipboardData(
          text: const JsonEncoder.withIndent('  ').convert([
            for (final item in issues)
              {'row': item.row, 'code': item.code, 'field': item.field},
          ]),
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              copy.local('Error report copied.', 'تم نسخ تقرير الأخطاء.'),
            ),
          ),
        );
      }
    } on AuthFailure catch (error) {
      if (mounted) setState(() => _localError = error.code);
    } catch (_) {
      if (mounted) setState(() => _localError = 'REPORT_UNAVAILABLE');
    }
  }

  Future<void> _confirmRollback(ImportCubit cubit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          copy.local('Roll back this batch?', 'هل تريد التراجع عن هذه الدفعة؟'),
        ),
        content: Text(
          copy.local(
            'This removes unchanged records created by the batch and clears staged rows.',
            'يزيل هذا السجلات غير المعدلة التي أنشأتها الدفعة ويمسح الصفوف المرحلية.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(copy.local('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.local('Roll back', 'تراجع')),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await cubit.rollback();
  }

  String _idempotencyKey() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
