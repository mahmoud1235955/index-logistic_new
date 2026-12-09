import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/localization/app_copy.dart';
import '../../claims/presentation/private_pdf_save.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/community_repository.dart';

const _images = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
};
const _documents = {
  'pdf': 'application/pdf',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
};

List<CommunityRecord> _records(CommunityRecord? value) =>
    (value?['data'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => row.cast<String, Object?>())
        .toList();

class CommunityAttachmentsScreen extends StatefulWidget {
  const CommunityAttachmentsScreen({
    super.key,
    required this.copy,
    required this.repository,
    required this.media,
    required this.path,
    required this.isPublic,
    required this.canUpload,
    required this.signedIn,
  });

  final AppCopy copy;
  final CommunityRepository repository;
  final CommunityMediaRepository media;
  final String path;
  final bool isPublic;
  final bool canUpload;
  final bool signedIn;

  @override
  State<CommunityAttachmentsScreen> createState() => _AttachmentsState();
}

class _AttachmentsState extends State<CommunityAttachmentsScreen> {
  late Future<CommunityRecord> _files = widget.repository.read(widget.path);
  bool _busy = false;

  void _reload() =>
      setState(() => _files = widget.repository.read(widget.path));

  Future<void> _action(
    Future<void> Function() perform, {
    bool reload = true,
  }) async {
    setState(() => _busy = true);
    try {
      await perform();
      if (mounted && reload) _reload();
    } catch (_) {
      if (mounted) _notice(context, widget.copy, false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async {
    final types = {..._images, if (!widget.isPublic) ..._documents};
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'Attachments',
          extensions: types.keys.toList(),
          mimeTypes: types.values.toSet().toList(),
          uniformTypeIdentifiers: [
            'public.jpeg',
            'public.png',
            'org.webmproject.webp',
            if (!widget.isPublic) ...[
              'com.adobe.pdf',
              'org.openxmlformats.wordprocessingml.document',
              'org.openxmlformats.spreadsheetml.sheet',
            ],
          ],
        ),
      ],
    );
    if (file == null || !mounted) return;
    final mime = types[file.name.split('.').last.toLowerCase()];
    if (mime == null ||
        await file.length() >
            (mime.startsWith('image/') ? 5 : 10) * 1024 * 1024) {
      if (mounted) _notice(context, widget.copy, false);
      return;
    }
    final bytes = await file.readAsBytes();
    try {
      await widget.media.uploadAttachment(widget.path, bytes, mime);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<void> _download(CommunityRecord row) async {
    final mime = row['mime'] as String;
    final extension = {
      ..._images,
      ..._documents,
    }.entries.firstWhere((entry) => entry.value == mime).key;
    await saveCommunityFile('attachment.$extension', mime, () async {
      final fresh = _records(await widget.repository.read(widget.path));
      final current = fresh.firstWhere((item) => item['id'] == row['id']);
      return widget.media.downloadAttachment(
        current['download'] as String,
        mime,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    return _Page(
      title: copy.local('Attachments', 'المرفقات'),
      children: [
        if (widget.canUpload)
          FilledButton.icon(
            onPressed: _busy ? null : () => _action(_upload),
            icon: const Icon(Icons.attach_file),
            label: Text(copy.local('Add attachment', 'إضافة مرفق')),
          ),
        if (widget.canUpload && widget.isPublic)
          Text(
            copy.local(
              'Images are visible after independent moderation.',
              'تظهر الصور بعد مراجعة مستقلة.',
            ),
          ),
        FutureBuilder<CommunityRecord>(
          future: _files,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done || _busy) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) return _Retry(copy: copy, retry: _reload);
            final rows = _records(snapshot.data);
            if (rows.isEmpty) {
              return Text(
                copy.local(
                  'No attachments available.',
                  'لا توجد مرفقات متاحة.',
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final row in rows)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row['pending'] == true
                                ? copy.local(
                                    'Pending moderation',
                                    'بانتظار المراجعة',
                                  )
                                : copy.local('Attachment', 'مرفق'),
                          ),
                          Text(
                            '${row['mime']} · ${(row['byteLength'] as int) ~/ 1024} KB',
                            textDirection: TextDirection.ltr,
                          ),
                          Wrap(
                            children: [
                              if (row['download'] is String)
                                TextButton(
                                  onPressed: () => _action(
                                    () => _download(row),
                                    reload: false,
                                  ),
                                  child: Text(copy.local('Download', 'تنزيل')),
                                ),
                              if (row['canWithdraw'] == true)
                                TextButton(
                                  onPressed: () => _action(() async {
                                    if (!await _confirm(context, copy)) return;
                                    await widget.repository.write(
                                      'attachments/${row['id']}/withdraw',
                                      {},
                                    );
                                  }),
                                  child: Text(copy.local('Remove', 'إزالة')),
                                ),
                              if (widget.signedIn &&
                                  row['canWithdraw'] != true &&
                                  row['download'] is String)
                                TextButton(
                                  onPressed: () => _action(
                                    () => _report(
                                      context,
                                      copy,
                                      widget.repository,
                                      'attachment',
                                      row['id'] as String,
                                    ),
                                    reload: false,
                                  ),
                                  child: Text(copy.local('Report', 'إبلاغ')),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

Future<bool> _confirm(BuildContext context, AppCopy copy) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(copy.local('Remove attachment?', 'إزالة المرفق؟')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(copy.local('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.local('Remove', 'إزالة')),
          ),
        ],
      ),
    ) ??
    false;

class CompanyReviewsScreen extends StatefulWidget {
  const CompanyReviewsScreen({
    super.key,
    required this.copy,
    required this.companyId,
    required this.repository,
    required this.signedIn,
  });

  final AppCopy copy;
  final String companyId;
  final CommunityRepository repository;
  final bool signedIn;

  @override
  State<CompanyReviewsScreen> createState() => _CompanyReviewsState();
}

class _CompanyReviewsState extends State<CompanyReviewsScreen> {
  String get _path => 'companies/${widget.companyId}/quote-reviews';
  String? _after;
  late Future<CommunityRecord> _reviews = widget.repository.read(_path);
  late Future<CommunityRecord>? _options = widget.signedIn
      ? widget.repository.read(
          'companies/${widget.companyId}/quote-review-options',
        )
      : null;
  bool _busy = false;

  void _page(String? cursor) => setState(() {
    _after = cursor;
    _reviews = widget.repository.read(
      cursor == null ? _path : '$_path?after=$cursor',
    );
  });

  Future<void> _run(Future<void> Function() perform) async {
    setState(() => _busy = true);
    try {
      await perform();
    } catch (_) {
      if (mounted) _notice(context, widget.copy, false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(List<CommunityRecord> quotes) async {
    final copy = widget.copy;
    var selected = 0;
    final ratings = <String, int>{};
    final dimensions = _dimensions(copy);
    final input = await showDialog<CommunityRecord>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            copy.local(
              'Rate a verified quote interaction',
              'تقييم تفاعل موثّق بشأن عرض سعر',
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: selected,
                  decoration: InputDecoration(
                    labelText: copy.local(
                      'Recorded quote',
                      'عرض السعر المسجّل',
                    ),
                  ),
                  isExpanded: true,
                  items: [
                    for (final item in quotes.indexed)
                      DropdownMenuItem(
                        value: item.$1,
                        child: Text(
                          '${item.$1 + 1} · ${(item.$2['createdAt'] as String).split('T').first}',
                          textDirection: TextDirection.ltr,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => update(() => selected = value!),
                ),
                for (final dimension in dimensions.entries)
                  DropdownButtonFormField<int>(
                    decoration: InputDecoration(labelText: dimension.value),
                    items: [
                      for (var value = 1; value <= 5; value++)
                        DropdownMenuItem(
                          value: value,
                          child: Text('$value / 5'),
                        ),
                    ],
                    onChanged: (value) =>
                        update(() => ratings[dimension.key] = value!),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(copy.local('Cancel', 'إلغاء')),
            ),
            FilledButton(
              onPressed: ratings.length != dimensions.length
                  ? null
                  : () => Navigator.pop(context, <String, Object?>{
                      'requestId': quotes[selected]['requestId'],
                      'version': quotes[selected]['version'],
                      ...ratings,
                    }),
              child: Text(copy.local('Submit review', 'إرسال التقييم')),
            ),
          ],
        ),
      ),
    );
    if (input == null || !mounted) return;
    await widget.repository.write(_path, input);
    if (mounted) {
      setState(
        () => _options = widget.repository.read(
          'companies/${widget.companyId}/quote-review-options',
        ),
      );
      _page(null);
      _notice(context, copy, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    return _Page(
      title: copy.local('Company reviews', 'تقييمات الشركة'),
      children: [
        Text(
          copy.local('Verified Quote Interaction', 'تفاعل موثّق بشأن عرض سعر'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(
          copy.local(
            'These ratings cover the quotation interaction only.',
            'تغطي هذه التقييمات التفاعل بشأن عرض السعر فقط.',
          ),
        ),
        if (widget.signedIn)
          FutureBuilder<CommunityRecord>(
            future: _options,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done || _busy) {
                return const LinearProgressIndicator();
              }
              final quotes = _records(snapshot.data);
              if (snapshot.hasError || quotes.isEmpty) {
                return Text(
                  copy.local(
                    'A qualifying recorded quotation and publishing consent are required to submit a rating.',
                    'يتطلب إرسال التقييم عرض سعر مسجّلاً ومؤهلاً وموافقة على النشر.',
                  ),
                );
              }
              return FilledButton(
                onPressed: () => _run(() => _review(quotes)),
                child: Text(
                  copy.local(
                    'Write a quote interaction review',
                    'كتابة تقييم لتفاعل بشأن عرض سعر',
                  ),
                ),
              );
            },
          ),
        FutureBuilder<CommunityRecord>(
          future: _reviews,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return _Retry(copy: copy, retry: () => _page(_after));
            }
            final rows = _records(snapshot.data);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (rows.isEmpty)
                  Text(
                    copy.local(
                      'No published quote interaction reviews.',
                      'لا توجد تقييمات منشورة لتفاعلات عروض الأسعار.',
                    ),
                  ),
                for (final row in rows)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final entry in _dimensions(copy).entries)
                            Text('${entry.value}: ${row[entry.key]} / 5'),
                          if (widget.signedIn)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _run(
                                      () => _report(
                                        context,
                                        copy,
                                        widget.repository,
                                        'review',
                                        row['id'] as String,
                                      ),
                                    ),
                              child: Text(copy.local('Report', 'إبلاغ')),
                            ),
                        ],
                      ),
                    ),
                  ),
                Wrap(
                  children: [
                    if (_after != null)
                      TextButton(
                        onPressed: () => _page(null),
                        child: Text(copy.local('First page', 'الصفحة الأولى')),
                      ),
                    if (snapshot.data?['nextCursor'] case final String next)
                      TextButton(
                        onPressed: () => _page(next),
                        child: Text(copy.local('Next page', 'الصفحة التالية')),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
        const Divider(),
        Text(
          copy.local('Verified Service Experience', 'تجربة خدمة موثّقة'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(
          copy.local(
            'Unavailable until completed-service evidence is independently reviewed.',
            'غير متاح حتى تتم مراجعة أدلة اكتمال الخدمة بشكل مستقل.',
          ),
        ),
      ],
    );
  }
}

Map<String, String> _dimensions(AppCopy copy) => {
  'responsiveness': copy.local('Responsiveness', 'سرعة الاستجابة'),
  'communication': copy.local('Communication', 'التواصل'),
  'professionalism': copy.local('Professionalism', 'المهنية'),
};

Future<void> _report(
  BuildContext context,
  AppCopy copy,
  CommunityRepository repository,
  String type,
  String id,
) async {
  final reasons = {
    'spam': copy.local('Spam', 'محتوى مزعج'),
    'impersonation': copy.local('Impersonation', 'انتحال الهوية'),
    'harassment': copy.local('Harassment', 'مضايقة'),
    'privacy': copy.local('Privacy', 'الخصوصية'),
    'other': copy.local('Other', 'أخرى'),
  };
  final reason = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(copy.local('Report reason', 'سبب البلاغ')),
      children: [
        for (final entry in reasons.entries)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, entry.key),
            child: Text(entry.value),
          ),
      ],
    ),
  );
  if (reason == null || !context.mounted) return;
  await repository.write('reports', {
    'targetType': type,
    'targetId': id,
    'reason': reason,
  });
  if (context.mounted) _notice(context, copy, true);
}

void _notice(BuildContext context, AppCopy copy, bool success) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        success
            ? copy.local('Submitted', 'تم الإرسال')
            : copy.local(
                'Action unavailable. Check eligibility or try again.',
                'الإجراء غير متاح. تحقق من الأهلية أو أعد المحاولة.',
              ),
      ),
    ),
  );
}

class _Retry extends StatelessWidget {
  const _Retry({required this.copy, required this.retry});
  final AppCopy copy;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(copy.local('Unavailable', 'غير متاح')),
      TextButton(
        onPressed: retry,
        child: Text(copy.local('Retry', 'إعادة المحاولة')),
      ),
    ],
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: children,
          ),
        ),
      ),
    ),
  );
}
