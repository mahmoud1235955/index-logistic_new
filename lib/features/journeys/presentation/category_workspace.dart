import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/state/app_view_state.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../../core/widgets/app_state_panel.dart';
import '../../catalog/domain/service_category.dart';
import '../../community/domain/community_repository.dart';
import '../../directory/domain/company.dart';
import '../../directory/domain/directory_repository.dart';
import '../../home/domain/sector.dart';
import '../../trade/domain/shipment.dart';
import '../../trade/presentation/trade_screen.dart';
import '../domain/commercial_models.dart';
import '../domain/freight_repository.dart';
import '../domain/local_workspace.dart';
import '../domain/reference_lookup.dart';
import 'commercial_board.dart';
import 'container_planner.dart';
import 'directory_workspace.dart';
import 'emissions_workspace.dart';
import 'jobs_workspace.dart';
import 'meeting_workspace.dart';
import 'payment_guides.dart';
import 'quote_workspace.dart';
import 'special_cargo_workspace.dart';
import 'user_guides.dart';
import 'workspace_widgets.dart';

typedef CatalogWorkspace = ({
  LocalWorkspace session,
  List<Sector> sectors,
  List<Company> companies,
});

const _providerCategories = {
  'CAT-04',
  'CAT-05',
  'CAT-06',
  'CAT-07',
  'CAT-08',
  'CAT-09',
  'CAT-10',
  'CAT-11',
  'CAT-12',
  'CAT-14',
  'CAT-15',
  'CAT-17',
  'CAT-18',
};

class CategoryWorkspaceEntry extends StatelessWidget {
  const CategoryWorkspaceEntry({
    super.key,
    required this.copy,
    required this.category,
    required this.workspace,
  });
  final AppCopy copy;
  final ServiceCategory category;
  final CatalogWorkspace workspace;

  @override
  Widget build(BuildContext context) {
    final id = category.id;
    final (label, page) = switch (id) {
      'CAT-01' || 'CAT-02' => (
        copy.local('Open commercial directory', 'افتح الدليل التجاري'),
        DirectoryWorkspace(
          copy: copy,
          workspace: workspace.session,
          sectors: workspace.sectors,
          companies: workspace.companies,
          exporter: id == 'CAT-02',
          sectorsFirst: true,
        ),
      ),
      'CAT-24' => (
        copy.local(
          'Browse jobs and professional services',
          'تصفح الوظائف والخدمات المهنية',
        ),
        JobsWorkspace(copy: copy),
      ),
      'CAT-16' => (
        copy.local('Container planner', 'مخطط الحاويات'),
        ContainerPlanner(copy: copy),
      ),
      'CAT-25' => (
        copy.local('Time and meetings', 'التوقيت والاجتماعات'),
        MeetingWorkspace(copy: copy),
      ),
      'CAT-28' => (
        copy.local('International payment methods', 'طرق الدفع الدولية'),
        PaymentGuides(copy: copy),
      ),
      'CAT-30' => (
        copy.local('Emissions and CBAM', 'الانبعاثات وآلية CBAM'),
        EmissionsWorkspace(copy: copy),
      ),
      'CAT-33' => (
        copy.local('Special cargo preparation', 'تجهيز البضائع الخاصة'),
        SpecialCargoWorkspace(copy: copy),
      ),
      'CAT-34' => (
        copy.local('Cold chain preparation', 'تجهيز سلسلة التبريد'),
        ColdChainWorkspace(copy: copy),
      ),
      'CAT-27' => (
        copy.local('Freight quotation draft', 'مسودة طلب سعر الشحن'),
        QuoteWorkspace(copy: copy, workspace: workspace.session),
      ),
      'CAT-32' => (
        copy.local('Browse export opportunities', 'تصفح فرص التصدير'),
        CommercialBoard(
          copy: copy,
          workspace: workspace.session,
          initialType: CommercialType.opportunity,
        ),
      ),
      'CAT-35' => (
        copy.local(
          'Explore academy and advisory topics',
          'استكشف موضوعات الأكاديمية والاستشارات',
        ),
        _Academy(copy: copy, category: category, workspace: workspace),
      ),
      _ when _scopes.containsKey(id) => (
        copy.local('Open category filters', 'افتح مرشحات القسم'),
        ReferenceWorkspace(
          copy: copy,
          category: category,
          fields: _scopes[id]!,
        ),
      ),
      _ => ('', null),
    };
    return page == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (_providerCategories.contains(id))
                  WorkspaceLink(
                    key: const ValueKey('category-provider-directory'),
                    icon: Icons.business_outlined,
                    label: switch (id) {
                      'CAT-06' => copy.local(
                        'Browse exporter support organizations',
                        'تصفح جهات دعم المصدّرين',
                      ),
                      'CAT-14' => copy.local(
                        'Browse commercial representatives',
                        'تصفح الممثلين التجاريين',
                      ),
                      'CAT-15' => copy.local(
                        'Browse event organizers',
                        'تصفح منظّمي الفعاليات',
                      ),
                      _ => copy.local(
                        'Browse service providers',
                        'تصفح مقدمي الخدمة',
                      ),
                    },
                    onTap: () => openWorkspace(
                      context,
                      DirectoryWorkspace(
                        copy: copy,
                        workspace: workspace.session,
                        sectors: workspace.sectors,
                        companies: workspace.companies,
                        providerCategory: category,
                      ),
                    ),
                  ),
                WorkspaceLink(
                  key: const ValueKey('category-workspace-entry'),
                  label: label,
                  onTap: () => openWorkspace(context, page),
                ),
                if (id == 'CAT-22')
                  WorkspaceLink(
                    label: copy.local(
                      'Prepare a special shipment',
                      'جهّز شحنة خاصة',
                    ),
                    onTap: () => openWorkspace(
                      context,
                      SpecialCargoWorkspace(
                        copy: copy,
                        workspace: workspace.session,
                      ),
                    ),
                  ),
                if (id == 'CAT-32' &&
                    context.read<CommunityRepository?>() != null)
                  WorkspaceLink(
                    key: const ValueKey('category-purchase-requests'),
                    label: copy.local(
                      'Browse purchase requests',
                      'تصفح طلبات الشراء',
                    ),
                    onTap: () => openWorkspace(
                      context,
                      CommercialBoard(
                        copy: copy,
                        workspace: workspace.session,
                        initialType: CommercialType.buying,
                      ),
                    ),
                  ),
                if (id == 'CAT-29' &&
                    context.read<FreightRepository?>() != null)
                  WorkspaceLink(
                    key: const ValueKey('category-track-freight'),
                    icon: Icons.location_searching,
                    label: copy.local(
                      'Track my freight requests',
                      'تابع طلبات الشحن الخاصة بي',
                    ),
                    onTap: () =>
                        QuoteWorkspace.track(context, copy, workspace.session),
                  ),
              ],
            ),
          );
  }
}

const _scopes = <String, List<ReferenceField>>{
  'CAT-04': [
    ReferenceField.country,
    ReferenceField.product,
    ReferenceField.service,
  ],
  'CAT-05': [
    ReferenceField.country,
    ReferenceField.product,
    ReferenceField.service,
  ],
  'CAT-06': [
    ReferenceField.country,
    ReferenceField.product,
    ReferenceField.source,
  ],
  'CAT-07': [
    ReferenceField.region,
    ReferenceField.permit,
    ReferenceField.service,
  ],
  'CAT-08': [
    ReferenceField.region,
    ReferenceField.destination,
    ReferenceField.equipment,
  ],
  'CAT-09': [
    ReferenceField.port,
    ReferenceField.destination,
    ReferenceField.carrier,
    ReferenceField.date,
  ],
  'CAT-10': [
    ReferenceField.airport,
    ReferenceField.destination,
    ReferenceField.carrier,
  ],
  'CAT-11': [
    ReferenceField.country,
    ReferenceField.destination,
    ReferenceField.equipment,
  ],
  'CAT-12': [
    ReferenceField.country,
    ReferenceField.destination,
    ReferenceField.service,
  ],
  'CAT-13': [
    ReferenceField.country,
    ReferenceField.destination,
    ReferenceField.product,
  ],
  'CAT-14': [
    ReferenceField.country,
    ReferenceField.region,
    ReferenceField.service,
    ReferenceField.source,
  ],
  'CAT-15': [
    ReferenceField.country,
    ReferenceField.product,
    ReferenceField.organizer,
    ReferenceField.date,
  ],
  'CAT-17': [
    ReferenceField.country,
    ReferenceField.port,
    ReferenceField.permit,
  ],
  'CAT-18': [
    ReferenceField.product,
    ReferenceField.equipment,
    ReferenceField.service,
  ],
  'CAT-19': [
    ReferenceField.country,
    ReferenceField.service,
    ReferenceField.source,
  ],
  'CAT-20': [
    ReferenceField.country,
    ReferenceField.product,
    ReferenceField.service,
  ],
  'CAT-21': [
    ReferenceField.destination,
    ReferenceField.product,
    ReferenceField.date,
  ],
  'CAT-22': [
    ReferenceField.destination,
    ReferenceField.permit,
    ReferenceField.product,
  ],
  'CAT-23': [
    ReferenceField.destination,
    ReferenceField.product,
    ReferenceField.service,
  ],
  'CAT-26': [
    ReferenceField.currency,
    ReferenceField.date,
    ReferenceField.source,
  ],
  'CAT-29': [ReferenceField.carrier, ReferenceField.tracking],
};

enum _ReferenceStatus {
  initial,
  loading,
  unavailable,
  incomplete,
  invalidDate,
  empty,
  error,
  loaded,
}

typedef _LookupState = ({
  _ReferenceStatus status,
  List<ReferenceRecord> records,
  Map<ReferenceField, String> inputs,
  String? cursor,
});

class _LookupCubit extends Cubit<_LookupState> {
  _LookupCubit(this.category, this.provider)
    : super((
        status: _ReferenceStatus.initial,
        records: [],
        inputs: {},
        cursor: null,
      ));
  final String category;
  final ReferenceProvider provider;
  int _version = 0;

  void edit(ReferenceField field, String value) {
    _version++;
    emit((
      status: _ReferenceStatus.initial,
      records: const [],
      inputs: Map.unmodifiable({...state.inputs, field: value}),
      cursor: null,
    ));
  }

  Future<void> lookup({bool more = false}) async {
    if (more &&
        (state.cursor == null || state.status == _ReferenceStatus.loading)) {
      return;
    }
    final version = ++_version;
    final inputs = {
      for (final entry in state.inputs.entries)
        if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim(),
    };
    final country = inputs[ReferenceField.country] ?? '';
    final enteredDate = inputs[ReferenceField.date];
    final date = enteredDate == null ? null : DateTime.tryParse(enteredDate);
    final validation = switch (category) {
      'CAT-20'
          when !RegExp(r'^[A-Za-z]{2}$').hasMatch(country) ||
              !inputs.containsKey(ReferenceField.product) ||
              !inputs.containsKey(ReferenceField.service) =>
        _ReferenceStatus.incomplete,
      'CAT-15'
          when enteredDate != null &&
              (date == null ||
                  date.toIso8601String().substring(0, 10) != enteredDate) =>
        _ReferenceStatus.invalidDate,
      _ => null,
    };
    if (validation != null) {
      emit((
        status: validation,
        records: const [],
        inputs: state.inputs,
        cursor: null,
      ));
      return;
    }
    final cursor = more ? state.cursor : null;
    final previous = more ? state.records : const <ReferenceRecord>[];
    emit((
      status: _ReferenceStatus.loading,
      records: previous,
      inputs: inputs,
      cursor: cursor,
    ));
    try {
      final result = await provider.lookup((
        category: category,
        fields: inputs,
      ), after: cursor);
      if (isClosed || version != _version) return;
      final records = {
        for (final entry in [...previous, ...?result?.records]) entry.id: entry,
      }.values.toList(growable: false);
      emit((
        status: result == null
            ? _ReferenceStatus.unavailable
            : records.isEmpty
            ? _ReferenceStatus.empty
            : _ReferenceStatus.loaded,
        records: List.unmodifiable(records),
        inputs: inputs,
        cursor: result?.nextCursor == cursor ? null : result?.nextCursor,
      ));
    } catch (_) {
      if (!isClosed && version == _version) {
        emit((
          status: _ReferenceStatus.error,
          records: previous,
          inputs: inputs,
          cursor: cursor,
        ));
      }
    }
  }
}

class ReferenceWorkspace extends StatelessWidget {
  const ReferenceWorkspace({
    super.key,
    required this.copy,
    required this.category,
    required this.fields,
    this.provider,
  });
  final AppCopy copy;
  final ServiceCategory category;
  final List<ReferenceField> fields;
  final ReferenceProvider? provider;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => _LookupCubit(
      category.id,
      provider ??
          context.read<ReferenceProvider?>() ??
          const LocalReferenceProvider(),
    ),
    child: BlocBuilder<_LookupCubit, _LookupState>(
      builder: (context, state) {
        final cubit = context.read<_LookupCubit>();
        return WorkspacePage(
          icon: Icons.manage_search,
          title: copy.local(category.nameEn, category.nameAr),
          children: [
            WorkspaceNotice(
              copy: copy,
              message: copy.local(
                'Search for independently reviewed references applicable to your scope.',
                'ابحث عن مراجع تمت مراجعتها بشكل مستقل وتنطبق على نطاقك.',
              ),
            ),
            if (fields.contains(ReferenceField.tracking))
              Text(
                copy.local(
                  'Reviewed carrier references are available when published. This lookup keeps shipment numbers on this device.',
                  'تُعرض مراجع شركات النقل المراجعة عند نشرها. يبقى رقم الشحنة على هذا الجهاز.',
                ),
              ),
            ContentPanel(
              title: copy.local('Directory search', 'البحث في الدليل'),
              icon: Icons.manage_search_outlined,
              children: [
                AdaptiveGrid(
                  children: [
                    for (final field in fields)
                      TextField(
                        key: ValueKey(field),
                        decoration: InputDecoration(labelText: _label(field)),
                        onChanged: (value) => cubit.edit(field, value),
                      ),
                  ],
                ),
                WorkspaceLink(
                  key: const ValueKey('category-lookup-check'),
                  label: copy.local(
                    'Check source availability',
                    'تحقق من توفر المصدر',
                  ),
                  icon: Icons.search,
                  onTap: cubit.lookup,
                ),
              ],
            ),
            switch (state.status) {
              _ReferenceStatus.loading => AppStatePanel(
                state: AppViewState.loading,
                copy: copy,
              ),
              _ReferenceStatus.error => AppStatePanel(
                state: AppViewState.error,
                copy: copy,
                onAction: () => cubit.lookup(more: state.cursor != null),
              ),
              _ReferenceStatus.incomplete => Text(
                copy.local(
                  'Enter a two-letter jurisdiction code, product and service to check for reviewed guidance.',
                  'أدخل رمز الاختصاص من حرفين والمنتج والخدمة للتحقق من توفر إرشادات مراجعة.',
                ),
              ),
              _ReferenceStatus.invalidDate => Text(
                copy.local(
                  'Enter the event date as YYYY-MM-DD.',
                  'أدخل تاريخ الفعالية بصيغة YYYY-MM-DD.',
                ),
              ),
              _ReferenceStatus.empty when category.id == 'CAT-20' => ContentPanel(
                title: copy.local('Scope unsupported', 'النطاق غير مدعوم'),
                children: [
                  Text(
                    copy.local(
                      'No active reviewed guidance matches this jurisdiction, product and service.',
                      'لا توجد إرشادات مراجعة وسارية تطابق هذا الاختصاص والمنتج والخدمة.',
                    ),
                  ),
                ],
              ),
              _ReferenceStatus.empty when category.id == 'CAT-14' => ContentPanel(
                children: [
                  Text(
                    copy.local(
                      'No reviewed commercial representation records match this scope.',
                      'لا توجد سجلات تمثيل تجاري مراجعة تطابق هذا النطاق.',
                    ),
                  ),
                ],
              ),
              _ReferenceStatus.empty => AppStatePanel(
                state: AppViewState.empty,
                copy: copy,
              ),
              _ReferenceStatus.unavailable => ContentPanel(
                title: copy.local(
                  'Verified data unavailable',
                  'البيانات الموثقة غير متاحة',
                ),
                children: [
                  Text(
                    copy.local(
                      'This search scope requires a connected and verified source.',
                      'يتطلب نطاق البحث مصدرًا متصلًا وموثقًا.',
                    ),
                  ),
                ],
              ),
              _ReferenceStatus.loaded => const SizedBox.shrink(),
              _ReferenceStatus.initial => const SizedBox.shrink(),
            },
            for (final row in state.records)
              ContentPanel(
                title: copy.local(row.titleEn, row.titleAr),
                children: [
                  if (row.synthetic)
                    Text(
                      copy.local('Synthetic fixture', 'بيانات اختبار اصطناعية'),
                    ),
                  Text(copy.local(row.summaryEn, row.summaryAr)),
                  LabelValue(copy.local('Source', 'المصدر'), row.source),
                  LabelValue(copy.local('Edition', 'الإصدار'), row.edition),
                  LabelValue(
                    copy.local('Effective dates', 'تواريخ السريان'),
                    '${_date(row.effectiveFrom)} – ${_date(row.effectiveThrough)}',
                  ),
                  LabelValue(
                    copy.local('Reviewed', 'تاريخ المراجعة'),
                    _date(row.reviewedAt),
                  ),
                  SelectableText(
                    row.sourceUrl.toString(),
                    textDirection: TextDirection.ltr,
                  ),
                  if (category.id == 'CAT-19')
                    WorkspaceLink(
                      label: copy.local(
                        'Check applicable landed-cost rules',
                        'تحقق من قواعد التكلفة الواصلة',
                      ),
                      icon: Icons.calculate_outlined,
                      onTap: () => openTrade(context, copy, TradeMode.landed),
                    ),
                ],
              ),
            if (state.status == _ReferenceStatus.loaded && state.cursor != null)
              WorkspaceLink(
                label: copy.local(
                  'Load more references',
                  'عرض المزيد من المراجع',
                ),
                onTap: () => cubit.lookup(more: true),
              ),
          ],
        );
      },
    ),
  );

  String _date(DateTime date) =>
      date.toUtc().toIso8601String().substring(0, 10);

  String _label(ReferenceField field) => switch (field) {
    ReferenceField.country => copy.local(
      'Country of origin or jurisdiction',
      'بلد المنشأ أو الاختصاص',
    ),
    ReferenceField.destination => copy.local('Destination', 'الوجهة'),
    ReferenceField.region => copy.local(
      'City or service area',
      'المدينة أو نطاق الخدمة',
    ),
    ReferenceField.product => copy.local(
      'Product or specialty',
      'المنتج أو التخصص',
    ),
    ReferenceField.service => copy.local(
      'Service or procedure',
      'الخدمة أو الإجراء',
    ),
    ReferenceField.equipment => copy.local(
      'Equipment or packaging type',
      'نوع المعدات أو التغليف',
    ),
    ReferenceField.port => copy.local(
      'Port or entry point',
      'الميناء أو المنفذ',
    ),
    ReferenceField.airport => copy.local('Origin airport', 'مطار الانطلاق'),
    ReferenceField.permit => copy.local(
      'Licence or regime type',
      'نوع الترخيص أو النظام',
    ),
    ReferenceField.organizer => copy.local('Organizer', 'المنظم'),
    ReferenceField.date => copy.local(
      'Event, shipment or source date',
      'تاريخ الحدث أو الشحنة أو المصدر',
    ),
    ReferenceField.currency => copy.local('Currency pair', 'زوج العملات'),
    ReferenceField.carrier => copy.local(
      'Carrier or operator',
      'الناقل أو المشغل',
    ),
    ReferenceField.tracking => copy.local(
      'Example tracking reference',
      'مرجع تتبع توضيحي',
    ),
    ReferenceField.source => copy.local(
      'Source or framework',
      'المصدر أو الإطار المرجعي',
    ),
    ReferenceField.temperature => copy.local(
      'Product temperature requirement and unit',
      'متطلب حرارة المنتج ووحدته',
    ),
    ReferenceField.language => copy.local('Language', 'اللغة'),
  };
}

class _Academy extends StatelessWidget {
  const _Academy({
    required this.copy,
    required this.category,
    required this.workspace,
  });
  final AppCopy copy;
  final ServiceCategory category;
  final CatalogWorkspace workspace;

  @override
  Widget build(BuildContext context) => WorkspacePage(
    icon: Icons.school_outlined,
    title: copy.local(
      'Academy and advisory topics',
      'موضوعات الأكاديمية والاستشارات',
    ),
    children: [
      WorkspaceNotice(copy: copy),
      WorkspaceLink(
        label: copy.local(
          'Search reviewed learning resources',
          'ابحث في مصادر التعلم المراجعة',
        ),
        onTap: () => openWorkspace(
          context,
          ReferenceWorkspace(
            copy: copy,
            category: category,
            fields: const [ReferenceField.product, ReferenceField.language],
          ),
        ),
      ),
      for (final (title, body) in [
        (
          copy.local('Shipment preparation', 'تجهيز الشحنة'),
          copy.local(
            'Start with the route, cargo description, package measurements and service scope.',
            'ابدأ بالمسار ووصف البضاعة وقياسات العبوات ونطاق الخدمة.',
          ),
        ),
        (
          copy.local(
            'Commercial source checking',
            'التحقق من المصادر التجارية',
          ),
          copy.local(
            'Check source date, scope and evidence before relying on a company claim.',
            'تحقق من تاريخ المصدر ونطاقه وأدلته قبل الاعتماد على ادعاء شركة.',
          ),
        ),
      ])
        ContentPanel(title: title, children: [Text(body)]),
      if (context.read<DirectoryRepository?>() != null)
        WorkspaceLink(
          label: copy.local(
            'Find consulting providers',
            'ابحث عن مقدمي الاستشارات',
          ),
          onTap: () => openWorkspace(
            context,
            DirectoryWorkspace(
              copy: copy,
              workspace: workspace.session,
              sectors: workspace.sectors,
              companies: workspace.companies,
              providerCategory: category,
            ),
          ),
        ),
      WorkspaceLink(
        label: copy.local(
          'Walkthrough and glossary',
          'دليل الاستخدام والمصطلحات',
        ),
        onTap: () => openWorkspace(context, UserGuides(copy: copy)),
      ),
    ],
  );
}
