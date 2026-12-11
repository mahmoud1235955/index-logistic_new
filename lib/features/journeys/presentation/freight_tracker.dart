import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../domain/commercial_models.dart';
import '../domain/freight_repository.dart';
import '../domain/package_group.dart';
import 'freight_cubit.dart';
import 'leopard_customer_workspace.dart';
import 'workspace_widgets.dart';

typedef EditFreightDraft =
    Future<void> Function(
      BuildContext context,
      QuoteDraft draft,
      String path,
      int revision,
      String? leopard,
    );

typedef DirectoryFreightRecipient = ({String id, String name});

class FreightTracker extends StatelessWidget {
  const FreightTracker({
    super.key,
    required this.copy,
    required this.edit,
    this.draft,
    this.leopard,
    this.recipient,
  });

  final AppCopy copy;
  final EditFreightDraft edit;
  final QuoteDraft? draft;
  final String? leopard;
  final DirectoryFreightRecipient? recipient;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        FreightCubit(context.read<FreightRepository>())
          ..load('freight-organizations'),
    child: BlocBuilder<FreightCubit, FreightState>(
      builder: (context, state) {
        final cubit = context.read<FreightCubit>();
        final rows = (state.data['data'] as List?) ?? [];
        return WorkspacePage(
          icon: Icons.local_shipping_outlined,
          title: copy.local('Freight requests', 'طلبات الشحن'),
          children: [
            ...freightFeedback(
              copy,
              state,
              () => cubit.load('freight-organizations'),
            ),
            if (!state.busy && state.error == null && rows.isEmpty)
              Text(
                copy.local(
                  'Join or create an organization to continue.',
                  'انضم إلى مؤسسة أو أنشئ واحدة للمتابعة.',
                ),
              ),
            for (final row in rows)
              if (draft == null || row['role'] != 'member')
                WorkspaceLink(
                  label: row['organization']['name'] as String,
                  onTap: () => openWorkspace(
                    context,
                    _FreightScope(
                      copy: copy,
                      org: row['organization']['id'] as String,
                      canWrite: row['role'] != 'member',
                      edit: edit,
                      draft: draft,
                      leopard: leopard,
                      recipient: recipient,
                    ),
                  ),
                ),
          ],
        );
      },
    ),
  );
}

Iterable<Widget> freightFeedback(
  AppCopy copy,
  FreightState state,
  VoidCallback retry,
) sync* {
  if (state.busy) yield const LinearProgressIndicator();
  if (state.error != null) {
    yield Text(switch (state.error) {
      'FREIGHT_LOCAL_ONLY' => copy.local(
        'Freight requests are unavailable in this environment.',
        'طلبات الشحن غير متاحة في هذه البيئة.',
      ),
      'AUTH_REQUIRED' || 'INVALID_SESSION' => copy.local(
        'Sign in to access freight requests.',
        'سجل الدخول للوصول إلى طلبات الشحن.',
      ),
      'FREIGHT_DRAFT_CHANGED' || 'FREIGHT_QUOTE_CHANGED' => copy.local(
        'The record changed. Reload and review before trying again.',
        'تغير السجل. أعد تحميله وراجعه قبل المحاولة مجدداً.',
      ),
      'FREIGHT_INCOMPLETE' || 'INVALID_INPUT' => copy.local(
        'Review the route, cargo and values entered.',
        'راجع المسار والبضائع والقيم المدخلة.',
      ),
      'FREIGHT_PROVIDER_UNAVAILABLE' => copy.local(
        'Check the organization IDs shared by your providers.',
        'تحقق من معرفات المؤسسات التي شاركها مقدمو الخدمات.',
      ),
      _ => copy.local(
        'The request could not be completed.',
        'تعذر إكمال الطلب.',
      ),
    });
    yield TextButton(
      onPressed: retry,
      child: Text(copy.local('Reload', 'إعادة التحميل')),
    );
  }
}

class _FreightScope extends StatelessWidget {
  const _FreightScope({
    required this.copy,
    required this.org,
    required this.canWrite,
    required this.edit,
    this.draft,
    this.leopard,
    this.recipient,
  });

  final AppCopy copy;
  final String org;
  final bool canWrite;
  final EditFreightDraft edit;
  final QuoteDraft? draft;
  final String? leopard;
  final DirectoryFreightRecipient? recipient;

  String get path => 'organizations/$org/freight';

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        FreightCubit(context.read<FreightRepository>())..load(path),
    child: BlocBuilder<FreightCubit, FreightState>(
      builder: (context, state) {
        final cubit = context.read<FreightCubit>();
        final rows = (state.data['data'] as List?) ?? [];
        return WorkspacePage(
          icon: Icons.track_changes_outlined,
          title: copy.local('Request tracker', 'متابعة الطلبات'),
          children: [
            WorkspaceNotice(
              copy: copy,
              message: copy.local(
                'Local service. Share this organization ID privately with authorized partners.',
                'خدمة محلية. شارك معرّف المؤسسة بشكل خاص مع الشركاء المخولين.',
              ),
            ),
            SelectableText(org),
            ...freightFeedback(copy, state, () => cubit.load(path)),
            if (!state.busy && draft != null && canWrite)
              FilledButton(
                onPressed: () async {
                  await cubit.write(path, {
                    'payload': encodeFreightDraft(draft!),
                    'leopardService': ?leopard,
                  });
                  if (!context.mounted) return;
                  final id = cubit.state.data['id'];
                  if (id is String) {
                    await _open(context, id, recipient: recipient);
                    if (context.mounted) await cubit.load(path);
                  }
                },
                child: Text(
                  copy.local(
                    'Save draft to this organization',
                    'احفظ المسودة في هذه المؤسسة',
                  ),
                ),
              ),
            if (rows.isEmpty &&
                !state.busy &&
                state.error == null &&
                draft == null)
              Text(
                copy.local(
                  'No requests for this organization.',
                  'لا توجد طلبات لهذه المؤسسة.',
                ),
              ),
            for (final row in rows)
              WorkspaceCard(
                icon: Icons.local_shipping_outlined,
                title:
                    '${freightStatus(copy, row['status'])} · ${(row['id'] as String).substring(0, 8)}',
                onTap: () async {
                  await _open(context, row['id'] as String);
                  if (context.mounted) await cubit.load(path);
                },
              ),
          ],
        );
      },
    ),
  );

  Future<void> _open(
    BuildContext context,
    String id, {
    DirectoryFreightRecipient? recipient,
  }) => openWorkspace(
    context,
    BlocProvider(
      create: (context) =>
          FreightCubit(context.read<FreightRepository>())..load('$path/$id'),
      child: _RequestDetail(
        copy: copy,
        org: org,
        path: '$path/$id',
        canWrite: canWrite,
        edit: edit,
        recipient: recipient,
      ),
    ),
  );
}

String freightStatus(AppCopy copy, Object? value) => switch (value) {
  'draft' => copy.local('Draft', 'مسودة'),
  'submitted' => copy.local('Submitted locally', 'تم التقديم محلياً'),
  'reviewing' => copy.local('Under review', 'قيد المراجعة'),
  'informationRequested' => copy.local('Update requested', 'مطلوب تحديث الطلب'),
  'closed' => copy.local('Closed', 'مغلق'),
  _ => copy.unavailable,
};

class _RequestDetail extends StatelessWidget {
  const _RequestDetail({
    required this.copy,
    required this.org,
    required this.path,
    required this.canWrite,
    required this.edit,
    this.recipient,
  });
  final AppCopy copy;
  final String org;
  final String path;
  final bool canWrite;
  final EditFreightDraft edit;
  final DirectoryFreightRecipient? recipient;

  @override
  Widget build(BuildContext context) => BlocBuilder<FreightCubit, FreightState>(
    builder: (context, state) {
      final cubit = context.read<FreightCubit>();
      final data = state.data;
      final payload = data['payload'] as FreightRecord?;
      final draft = payload == null ? null : decodeFreightDraft(payload);
      final owned = data['ownerId'] == org;
      final status = data['status'];
      final leopard = data['leopardService'] as String?;
      final quotes = (data['quotes'] as List?) ?? [];
      final latest = <String, Map>{};
      for (final quote in quotes.cast<Map>()) {
        latest.putIfAbsent(quote['providerId'] as String, () => quote);
      }
      return WorkspacePage(
        icon: Icons.receipt_long_outlined,
        title: copy.local('Request details', 'تفاصيل الطلب'),
        children: [
          ...freightFeedback(copy, state, () => cubit.load(path)),
          if (draft != null) ...[
            Text(freightStatus(copy, status)),
            if (leopard != null)
              WorkspaceNotice(
                copy: copy,
                message: copy.local(
                  'Leopard request. Stored locally for review. External delivery is unavailable.',
                  'طلب ليوبارد. يُحفظ محلياً للمراجعة. الإرسال الخارجي غير متاح.',
                ),
              ),
            for (final field in QuoteField.values)
              if (draft.text(field).isNotEmpty) Text(draft.text(field)),
            if (draft.packages.isNotEmpty)
              ContentPanel(
                title: copy.local('Package groups', 'مجموعات الطرود'),
                children: [
                  for (final group in draft.packages)
                    Text(
                      [
                        group.type.name,
                        '${group.values[PackageField.count] ?? ''} × '
                            '${group.values[PackageField.length] ?? ''} × '
                            '${group.values[PackageField.width] ?? ''} × '
                            '${group.values[PackageField.height] ?? ''} ${group.measure.name}',
                        '${group.values[PackageField.gross] ?? ''} ${group.mass.name}',
                      ].join(' · '),
                    ),
                ],
              ),
            if (CargoTotals.fromInputs(draft.packages) case final totals?)
              Text('${totals.kg.format(3)} kg · ${totals.cbm.format(3)} m³'),
            if (data['submittedAt'] case final String date)
              Text(date.split('T').first),
            if (data['leopardCustomerAccess'] == true)
              WorkspaceLink(
                label: copy.local(
                  'Shipment, documents and support',
                  'الشحنة والمستندات والدعم',
                ),
                onTap: () => openWorkspace(
                  context,
                  LeopardCustomerWorkspace(
                    copy: copy,
                    path: '$path/leopard',
                    repository: cubit.repo,
                    canWrite: canWrite,
                  ),
                ),
              ),
            if (!state.busy &&
                canWrite &&
                owned &&
                (status == 'draft' || status == 'informationRequested')) ...[
              WorkspaceLink(
                label: status == 'draft'
                    ? copy.local('Edit server draft', 'تعديل مسودة الخادم')
                    : copy.local(
                        'Update request details',
                        'تحديث تفاصيل الطلب',
                      ),
                onTap: () async {
                  await edit(
                    context,
                    draft,
                    path,
                    data['revision'] as int,
                    leopard,
                  );
                  if (context.mounted) await cubit.load(path);
                },
              ),
              if (status == 'draft')
                FilledButton(
                  onPressed: () async {
                    final selected = recipient;
                    final fields = await (selected != null && leopard == null
                        ? _confirmRecipient(context, selected)
                        : _prompt(
                            context,
                            leopard == null ? 'invite' : 'consent',
                          ));
                    if (!context.mounted || fields == null) return;
                    await cubit.write('$path/submit', {
                      'revision': data['revision'],
                      ...fields,
                    }, reload: path);
                  },
                  child: Text(
                    copy.local(
                      'Review and submit request',
                      'مراجعة وإرسال الطلب',
                    ),
                  ),
                ),
            ],
            if (!state.busy && canWrite && owned && status != 'closed')
              if (leopard != null &&
                  status == 'submitted' &&
                  data['leopardReviewConsentAt'] == null)
                OutlinedButton(
                  onPressed: () async {
                    final fields = await _prompt(context, 'consent');
                    if (context.mounted && fields != null) {
                      await cubit.write('$path/submit', {
                        'revision': data['revision'],
                        ...fields,
                      }, reload: path);
                    }
                  },
                  child: Text(
                    copy.local(
                      'Authorize Leopard review',
                      'السماح بمراجعة ليوبارد',
                    ),
                  ),
                ),
            if (!state.busy && canWrite && owned && status != 'closed')
              OutlinedButton(
                onPressed: () async {
                  final confirmed = await _prompt(context, 'close');
                  if (context.mounted && confirmed != null) {
                    await cubit.write('$path/close', {}, reload: path);
                  }
                },
                child: Text(copy.local('Close request', 'إغلاق الطلب')),
              ),
            if (!state.busy && canWrite && !owned && status == 'submitted')
              FilledButton(
                onPressed: () async {
                  final fields = await _prompt(context, 'quote');
                  if (!context.mounted || fields == null) return;
                  await cubit.write('$path/quotes', {
                    'previousVersion': latest[org]?['version'] ?? 0,
                    ...fields,
                  }, reload: path);
                },
                child: Text(
                  copy.local('Submit quotation version', 'إرسال نسخة عرض سعر'),
                ),
              ),
            if (latest.isNotEmpty) ...[
              ContentPanel(
                title: copy.local(
                  'Compare latest offers',
                  'مقارنة أحدث العروض',
                ),
                children: [
                  Text(
                    copy.local(
                      'Compare terms and currencies as entered. No exchange rates are applied.',
                      'قارن الشروط والعملات كما أُدخلت. لا تُطبق أسعار صرف.',
                    ),
                  ),
                  AdaptiveGrid(
                    children: [for (final row in latest.values) _quote(row)],
                  ),
                ],
              ),
              ExpansionTile(
                title: Text(copy.local('Quotation history', 'سجل نسخ العروض')),
                children: [for (final row in quotes.cast<Map>()) _quote(row)],
              ),
            ],
          ],
        ],
      );
    },
  );

  Widget _quote(Map row) => ContentPanel(
    title: '${row['amount']} ${row['currency']} · #${row['version']}',
    children: [
      SelectableText(row['providerId'] as String),
      Text(row['terms'] as String),
      Text(
        '${copy.local('Valid until', 'صالح حتى')} ${(row['validUntil'] as String).split('T').first}',
      ),
    ],
  );

  Future<FreightRecord?> _confirmRecipient(
    BuildContext context,
    DirectoryFreightRecipient selected,
  ) => showDialog<FreightRecord>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        copy.local('Confirm request submission', 'تأكيد إرسال الطلب'),
      ),
      content: Text(
        copy.local(
          'Share this freight request with ${selected.name}? Your organization and this provider can view it.',
          'هل تريد مشاركة طلب الشحن مع ${selected.name}؟ يمكن لمؤسستك وهذا المزود الاطلاع عليه.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(copy.local('Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, {'providerCompanyId': selected.id}),
          child: Text(copy.local('Confirm', 'تأكيد')),
        ),
      ],
    ),
  );

  Future<FreightRecord?> _prompt(BuildContext context, String action) =>
      showDialog<FreightRecord>(
        context: context,
        builder: (_) => _FreightAction(copy: copy, action: action),
      );
}

class _FreightAction extends StatefulWidget {
  const _FreightAction({required this.copy, required this.action});
  final AppCopy copy;
  final String action;

  @override
  State<_FreightAction> createState() => _FreightActionState();
}

class _FreightActionState extends State<_FreightAction> {
  final _form = GlobalKey<FormState>();
  final _controllers = List.generate(4, (_) => TextEditingController());
  bool _consent = false;
  AppCopy get copy => widget.copy;

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final labels = switch (action) {
      'invite' => [
        copy.local(
          'Provider organization IDs, separated by commas',
          'معرفات مؤسسات المزودين مفصولة بفاصلة',
        ),
      ],
      'quote' => [
        copy.local('Amount', 'المبلغ'),
        copy.local('Currency code', 'رمز العملة'),
        copy.local('Terms and inclusions', 'الشروط وما يشمله العرض'),
        copy.local('Validity in days', 'الصلاحية بالأيام'),
      ],
      _ => <String>[],
    };
    return AlertDialog(
      title: Text(switch (action) {
        'quote' => copy.local('Quotation', 'عرض السعر'),
        'close' => copy.local('Close this request?', 'إغلاق هذا الطلب؟'),
        _ => copy.local('Confirm request submission', 'تأكيد إرسال الطلب'),
      }),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (action == 'invite')
                Text(
                  copy.local(
                    'Your organization and the invited providers can view this request.',
                    'يمكن لمؤسستك ولمقدمي الخدمات المدعوين الاطلاع على هذا الطلب.',
                  ),
                ),
              for (var i = 0; i < labels.length; i++)
                TextFormField(
                  controller: _controllers[i],
                  decoration: InputDecoration(labelText: labels[i]),
                  validator: (v) {
                    final value = v?.trim() ?? '';
                    final valid = switch ((action, i)) {
                      ('invite', _) =>
                        value.split(',').length <= 5 &&
                            value
                                .split(',')
                                .every(
                                  (id) => RegExp(
                                    r'^[a-fA-F0-9-]{36}$',
                                  ).hasMatch(id.trim()),
                                ),
                      ('quote', 0) =>
                        RegExp(r'^\d{1,12}(\.\d{1,4})?$').hasMatch(value) &&
                            RegExp('[1-9]').hasMatch(value),
                      ('quote', 1) => RegExp(r'^[a-zA-Z]{3}$').hasMatch(value),
                      ('quote', 3) =>
                        (int.tryParse(value) ?? 0) >= 1 &&
                            (int.tryParse(value) ?? 0) <= 365,
                      _ => value.isNotEmpty && value.length <= 700,
                    };
                    return valid
                        ? null
                        : copy.local('Check this value', 'تحقق من هذه القيمة');
                  },
                ),
              if (action == 'consent')
                CheckboxListTile(
                  value: _consent,
                  onChanged: (v) => setState(() => _consent = v ?? false),
                  title: Text(
                    copy.local(
                      'I consent to share this request with authorized Leopard staff for in-app review and follow-up.',
                      'أوافق على مشاركة هذا الطلب مع موظفي ليوبارد المخولين للمراجعة والمتابعة داخل التطبيق.',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(copy.local('Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed: action == 'consent' && !_consent
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  String value(int i) => _controllers[i].text.trim();
                  final FreightRecord result = switch (action) {
                    'invite' => {
                      'providerIds': value(0)
                          .split(',')
                          .map((id) => id.trim().toLowerCase())
                          .toList(),
                    },
                    'consent' => {'leopardConsent': 'leopard-review-v2'},
                    'quote' => {
                      'amount': value(0),
                      'currency': value(1).toUpperCase(),
                      'terms': value(2),
                      'validUntil': DateTime.now()
                          .toUtc()
                          .add(Duration(days: int.parse(value(3))))
                          .toIso8601String(),
                    },
                    _ => {},
                  };
                  Navigator.pop(context, result);
                },
          child: Text(copy.local('Confirm', 'تأكيد')),
        ),
      ],
    );
  }
}
