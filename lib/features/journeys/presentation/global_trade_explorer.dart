import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../community/domain/community_repository.dart';
import '../../community/presentation/community_screen.dart';
import '../../directory/domain/trade_explorer_repository.dart';
import '../../directory/presentation/company_details_screen.dart';
import '../../home/domain/home_repository.dart';
import '../../search/domain/search_repository.dart';
import 'trade_explorer_cubit.dart';
import 'workspace_widgets.dart';

String _flowLabel(AppCopy copy, TradeFlow flow) => flow == TradeFlow.import
    ? copy.local('Import by Country', 'الاستيراد حسب الدول')
    : copy.local('Export by Country', 'التصدير حسب الدول');

String _name(AppCopy copy, TradeRecord row) =>
    row[copy.isArabic ? 'nameAr' : 'nameEn'] as String? ?? '';

String _flag(String code) =>
    String.fromCharCodes(code.codeUnits.map((value) => value + 0x1f1a5));

const _regions = <(String, String)>[
  ('Africa', 'أفريقيا'),
  ('Asia', 'آسيا'),
  ('Europe', 'أوروبا'),
  ('North America', 'أمريكا الشمالية'),
  ('South America', 'أمريكا الجنوبية'),
  ('Oceania', 'أوقيانوسيا'),
  ('Antarctica', 'القارة القطبية الجنوبية'),
];

class TradeExplorerLinks extends StatelessWidget {
  const TradeExplorerLinks({
    super.key,
    required this.copy,
    this.flow,
    this.section = false,
  });
  final AppCopy copy;
  final TradeFlow? flow;
  final bool section;

  @override
  Widget build(BuildContext context) {
    if ((!section || kReleaseMode) &&
        context.read<TradeExplorerRepository?>() == null) {
      return const SizedBox.shrink();
    }
    final buttons = [
      for (final direction in flow == null ? TradeFlow.values : [flow!])
        FilledButton.icon(
          key: ValueKey('trade-explorer-${direction.name}'),
          icon: Icon(
            direction == TradeFlow.import
                ? Icons.move_to_inbox_outlined
                : Icons.outbox_outlined,
          ),
          label: Text(_flowLabel(copy, direction), textAlign: TextAlign.center),
          style: section
              ? FilledButton.styleFrom(minimumSize: const Size(0, 52))
              : null,
          onPressed: () => openWorkspace(
            context,
            GlobalTradeExplorer(copy: copy, flow: direction),
          ),
        ),
    ];
    if (!section) return Wrap(spacing: 12, runSpacing: 8, children: buttons);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: ContentPanel(
        title: copy.local('Global Trade Explorer', 'مستكشف التجارة العالمية'),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide =
                  constraints.maxWidth >=
                  MediaQuery.textScalerOf(context).scale(270);
              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: buttons,
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    for (final button in buttons) Expanded(child: button),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class GlobalTradeExplorer extends StatelessWidget {
  const GlobalTradeExplorer({
    super.key,
    required this.copy,
    required this.flow,
    this.forage,
    this.initialCompanyRole,
  });
  final AppCopy copy;
  final TradeFlow flow;
  final String? forage;
  final String? initialCompanyRole;

  @override
  Widget build(BuildContext context) {
    final repository = context.read<TradeExplorerRepository?>();
    if (repository == null) {
      return WorkspacePage(
        title: _flowLabel(copy, flow),
        icon: Icons.public,
        children: [
          WorkspaceNotice(
            copy: copy,
            message: copy.local(
              'Global Trade Explorer is unavailable in this environment.',
              'مستكشف التجارة العالمية غير متاح في هذه البيئة.',
            ),
          ),
        ],
      );
    }
    return BlocProvider(
      create: (context) => TradeExplorerCubit(
        repository,
        flow,
        fixed: {'forage': ?forage, if (forage != null) 'flow': flow.name},
      )..load(),
      child: BlocBuilder<TradeExplorerCubit, TradeExplorerState>(
        builder: (context, state) {
          final cubit = context.read<TradeExplorerCubit>();
          return WorkspacePage(
            title: _flowLabel(copy, flow),
            icon: Icons.public,
            children: [
              TextFormField(
                initialValue: state.filters['q'],
                decoration: InputDecoration(
                  labelText: copy.local(
                    'Search country or ISO code',
                    'البحث باسم البلد أو رمزه',
                  ),
                ),
                textInputAction: TextInputAction.search,
                onFieldSubmitted: (value) {
                  final filters = {...state.filters}..remove('q');
                  if (value.trim().isNotEmpty) filters['q'] = value.trim();
                  cubit.change(filters);
                },
              ),
              WorkspaceSelect<String>(
                title: copy.local('Region', 'المنطقة'),
                options: _regions.map((row) => row.$1),
                selected: state.filters['region'],
                canClear: true,
                copy: copy,
                label: (value) => copy.local(
                  value,
                  _regions.firstWhere((row) => row.$1 == value).$2,
                ),
                onChanged: (value) {
                  final filters = {...state.filters}..remove('region');
                  if (value != null) filters['region'] = value;
                  cubit.change(filters);
                },
              ),
              ..._status(
                copy,
                state,
                cubit,
                copy.local(
                  'No published countries match.',
                  'لا توجد بلدان منشورة مطابقة.',
                ),
              ),
              for (final row in state.rows)
                ListTile(
                  leading: Text(
                    _flag(row['code'] as String),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  title: Text(_name(copy, row)),
                  subtitle: Text(
                    '${row[copy.isArabic ? 'nameEn' : 'nameAr']} · ${row['code']}',
                  ),
                  onTap: () => openWorkspace(
                    context,
                    _TradeDashboard(
                      copy: copy,
                      flow: flow,
                      country: row,
                      forage: forage,
                      initialCompanyRole: initialCompanyRole,
                    ),
                  ),
                ),
              if (state.next != null)
                TextButton(
                  onPressed: state.loading ? null : cubit.more,
                  child: Text(copy.local('Load more', 'تحميل المزيد')),
                ),
            ],
          );
        },
      ),
    );
  }
}

Iterable<Widget> _status(
  AppCopy copy,
  TradeExplorerState state,
  TradeExplorerCubit cubit,
  String empty,
) sync* {
  if (state.loading) yield const LinearProgressIndicator();
  if (state.failure != null) {
    yield Text(
      state.failure == HomeRepositoryFailureKind.offline
          ? copy.local('No network connection.', 'لا يوجد اتصال بالشبكة.')
          : copy.local(
              'Trade Explorer is unavailable.',
              'مستكشف التجارة غير متاح.',
            ),
    );
    yield TextButton(
      onPressed: cubit.load,
      child: Text(copy.local('Retry', 'إعادة المحاولة')),
    );
  } else if (!state.loading && state.rows.isEmpty) {
    yield Text(empty);
  }
}

class _TradeDashboard extends StatelessWidget {
  const _TradeDashboard({
    required this.copy,
    required this.flow,
    required this.country,
    this.forage,
    this.initialCompanyRole,
  });
  final AppCopy copy;
  final TradeFlow flow;
  final TradeRecord country;
  final String? forage;
  final String? initialCompanyRole;

  String _tab(TradeTab tab) => switch (tab) {
    TradeTab.products => copy.local('Products', 'المنتجات'),
    TradeTab.partners => copy.local('Trading Partners', 'الدول الشريكة'),
    TradeTab.companies => copy.local('Companies', 'الشركات'),
  };

  Future<void> _filters(
    BuildContext context,
    TradeExplorerCubit cubit,
    TradeExplorerState state,
  ) async {
    final draft = {...state.filters};
    final allowed = <String, RegExp>{
      'sector': RegExp(r'^SEC-0[1-8]$'),
      'hs': RegExp(r'^\d{2,12}$'),
      'partner': RegExp(r'^[A-Z]{2}$'),
      'year': RegExp(r'^(19\d\d|20\d\d|2100)$'),
      'verification': RegExp(r'^(unverified|reviewed|verified)$'),
    };
    final form = GlobalKey<FormState>();
    final filters = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(copy.local('Trade filters', 'مرشحات التجارة')),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (field, label) in [
                  ('q', copy.local('Product name', 'اسم المنتج')),
                  (
                    'sector',
                    copy.local('Sector code (SEC-01 to SEC-08)', 'رمز القطاع'),
                  ),
                  ('hs', copy.local('HS code', 'رمز النظام المنسق')),
                  (
                    'partner',
                    copy.local('Partner ISO code', 'رمز الدولة الشريكة'),
                  ),
                  ('year', copy.local('Reporting year', 'سنة التقرير')),
                  if (state.tab == TradeTab.companies) ...[
                    if (forage != null)
                      (
                        'company',
                        copy.local(
                          'Supplier company name',
                          'اسم الشركة الموردة',
                        ),
                      ),
                    (
                      'activity',
                      copy.local(
                        'Public company activity',
                        'نشاط الشركة المنشور',
                      ),
                    ),
                    (
                      'verification',
                      copy.local(
                        'Company status (unverified, reviewed, verified)',
                        'حالة التحقق من الشركة',
                      ),
                    ),
                  ],
                ])
                  TextFormField(
                    initialValue: draft[field],
                    decoration: InputDecoration(labelText: label),
                    maxLength: 100,
                    validator: (value) {
                      final term = (value ?? '').trim();
                      final input = field == 'sector' || field == 'partner'
                          ? term.toUpperCase()
                          : term;
                      return input.isNotEmpty &&
                              allowed[field]?.hasMatch(input) == false
                          ? copy.local('Check the format.', 'تحقق من التنسيق.')
                          : null;
                    },
                    onSaved: (value) {
                      final term = (value ?? '').trim();
                      if (term.isEmpty) {
                        draft.remove(field);
                      } else {
                        draft[field] = field == 'sector' || field == 'partner'
                            ? term.toUpperCase()
                            : term;
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, <String, String>{}),
            child: Text(copy.local('Clear', 'مسح')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(copy.local('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              form.currentState!.save();
              if (draft['q'] != state.filters['q']) draft.remove('product');
              Navigator.pop(context, draft);
            },
            child: Text(copy.local('Apply filters', 'تطبيق المرشحات')),
          ),
        ],
      ),
    );
    if (filters != null) await cubit.change(filters);
  }

  Widget _product(
    TradeExplorerCubit cubit,
    TradeExplorerState state,
    TradeRecord row,
  ) {
    final product = row['product'] as TradeRecord;
    final hs = row['hsCode'] as TradeRecord;
    final partner =
        row[flow == TradeFlow.import ? 'origin' : 'destination'] as TradeRecord;
    return ContentPanel(
      title: _name(copy, product),
      children: [
        Text('${_name(copy, partner)} · HS ${hs['code']} · ${hs['edition']}'),
        Text(
          '${(row['periodStart'] as String).split('T').first} – ${(row['periodEnd'] as String).split('T').first}',
        ),
        if (row['value'] != null)
          Text(
            '${copy.local('Reported value', 'القيمة المبلغ عنها')} ${row['value']} ${row['currency']}',
          ),
        if (row['quantity'] != null)
          Text(
            '${copy.local('Reported quantity', 'الكمية المبلغ عنها')} ${row['quantity']} ${row['unit']}',
          ),
        Text('${copy.local('Source', 'المصدر')} · ${row['source']}'),
        Wrap(
          children: [
            TextButton(
              onPressed: () => cubit.change({
                ...state.filters,
                'product': product['id'] as String,
              }, tab: TradeTab.partners),
              child: Text(_tab(TradeTab.partners)),
            ),
            TextButton(
              onPressed: () => cubit.change({
                ...state.filters,
                'product': product['id'] as String,
                'partner': partner['code'] as String,
              }, tab: TradeTab.companies),
              child: Text(_tab(TradeTab.companies)),
            ),
          ],
        ),
      ],
    );
  }

  Iterable<Widget> _products(
    TradeExplorerCubit cubit,
    TradeExplorerState state,
  ) sync* {
    final groups = <String, List<TradeRecord>>{};
    for (final row in state.rows) {
      final product = row['product'] as TradeRecord;
      final sectors = (product['sectors'] as List).cast<TradeRecord>();
      for (final sector
          in sectors.isEmpty
              ? [copy.local('Sector unavailable', 'القطاع غير متاح')]
              : sectors.map((s) => _name(copy, s))) {
        groups.putIfAbsent(sector, () => []).add(row);
      }
    }
    for (final group in groups.entries) {
      yield Text(
        group.key,
        style: const TextStyle(fontWeight: FontWeight.bold),
      );
      for (final row in group.value) {
        yield _product(cubit, state, row);
      }
    }
  }

  Widget _company(BuildContext context, TradeRecord row) {
    final profile = row['company'] as TradeRecord?;
    final product = row['product'] as TradeRecord;
    final directory = context.read<SearchRepository?>();
    return ContentPanel(
      title: profile == null
          ? copy.local('Protected company', 'شركة محمية')
          : _name(copy, profile),
      children: [
        Text(
          '${row['role'] == 'importer' ? copy.local('Importer', 'مستورد') : copy.local('Exporter', 'مصدّر')} · ${row['countryCode']}',
        ),
        Text(
          '${copy.local('Reviewed trade evidence', 'أدلة تجارية مراجعة')} · ${_name(copy, product)}',
        ),
        if (row['source'] case final String source) Text(source),
        if (row['observedOn'] case final String observed)
          Text(observed.split('T').first),
        if (profile?['id'] case final String id when directory != null)
          TextButton(
            onPressed: () async {
              try {
                final company = await directory.searchCompany(id);
                if (context.mounted) {
                  await openWorkspace(
                    context,
                    CompanyDetailsScreen(company: company, copy: copy),
                  );
                }
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        copy.local(
                          'Company profile is unavailable.',
                          'ملف الشركة غير متاح.',
                        ),
                      ),
                    ),
                  );
                }
              }
            },
            child: Text(copy.viewCompanyDetails),
          ),
        if (row['communityPostId'] case final String post
            when context.read<CommunityRepository?>() != null)
          TextButton(
            onPressed: () => openWorkspace(
              context,
              CommunityScreen(copy: copy, initialFilters: {'post': post}),
            ),
            child: Text(
              copy.local(
                'View contact request options',
                'عرض خيارات طلب التواصل',
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => TradeExplorerCubit(
      context.read<TradeExplorerRepository>(),
      flow,
      country: country['code'] as String,
      fixed: {'forage': ?forage},
      initialTab: initialCompanyRole == null
          ? TradeTab.products
          : TradeTab.companies,
      initialFilters: {'role': ?initialCompanyRole},
    )..load(),
    child: BlocBuilder<TradeExplorerCubit, TradeExplorerState>(
      builder: (context, state) {
        final cubit = context.read<TradeExplorerCubit>();
        return WorkspacePage(
          title: '${_name(copy, country)} · ${_flowLabel(copy, flow)}',
          icon: Icons.public,
          children: [
            ContentPanel(
              icon: Icons.analytics_outlined,
              title: copy.local('Trade data', 'بيانات التجارة'),
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final tab in TradeTab.values)
                      ChoiceChip(
                        label: Text(_tab(tab)),
                        selected: state.tab == tab,
                        onSelected: (selected) {
                          if (selected) cubit.change(state.filters, tab: tab);
                        },
                      ),
                    if (forage != null && state.tab == TradeTab.companies)
                      for (final (role, en, ar) in [
                        ('supplier', 'Suppliers', 'الموردون'),
                        ('importer', 'Importers', 'المستوردون'),
                      ])
                        ChoiceChip(
                          label: Text(copy.local(en, ar)),
                          selected: state.filters['role'] == role,
                          onSelected: (selected) {
                            final filters = {...state.filters}
                              ..remove('role')
                              ..remove('company');
                            if (selected) filters['role'] = role;
                            cubit.change(filters);
                          },
                        ),
                    OutlinedButton(
                      onPressed: () => _filters(context, cubit, state),
                      child: Text(copy.local('Filters', 'المرشحات')),
                    ),
                    if (state.filters.isNotEmpty)
                      TextButton(
                        onPressed: () => cubit.change({}),
                        child: Text(
                          copy.local('Clear filters', 'مسح المرشحات'),
                        ),
                      ),
                  ],
                ),
                Text(
                  state.tab == TradeTab.companies
                      ? copy.local(
                          'Company-level trade evidence',
                          'أدلة تجارية على مستوى الشركة',
                        )
                      : copy.local(
                          'Verified national trade statistics',
                          'إحصاءات التجارة الوطنية الموثقة',
                        ),
                ),
              ],
            ),
            ..._status(
              copy,
              state,
              cubit,
              copy.local(
                'No verified records match.',
                'لا توجد سجلات موثقة مطابقة.',
              ),
            ),
            if (state.tab == TradeTab.products) ..._products(cubit, state),
            if (state.tab == TradeTab.partners)
              for (final row in state.rows)
                WorkspaceLink(
                  label:
                      '${_flag(row['code'] as String)} ${_name(copy, row)} · ${row['code']}',
                  onTap: () => cubit.change({
                    ...state.filters,
                    'partner': row['code'] as String,
                  }, tab: TradeTab.products),
                ),
            if (state.tab == TradeTab.companies)
              for (final row in state.rows) _company(context, row),
            if (state.next != null)
              TextButton(
                onPressed: state.loading ? null : cubit.more,
                child: Text(copy.local('Load more', 'تحميل المزيد')),
              ),
          ],
        );
      },
    ),
  );
}
