import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/state/app_view_state.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../../core/widgets/app_state_panel.dart';
import '../../catalog/data/local_category_repository.dart';
import '../../catalog/domain/service_category.dart';
import '../../catalog/presentation/catalog_copy.dart';
import '../../catalog/presentation/catalog_screen.dart';
import '../../directory/presentation/company_details_screen.dart';
import '../../home/domain/sector.dart';
import '../../journeys/presentation/category_workspace.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/search_repository.dart';
import 'search_cubit.dart';

class IndexedSearchPanel extends StatefulWidget {
  const IndexedSearchPanel({
    super.key,
    required this.copy,
    required this.query,
    required this.sectors,
    required this.onClear,
    this.workspace,
  });

  final AppCopy copy;
  final String query;
  final List<Sector> sectors;
  final VoidCallback onClear;
  final CatalogWorkspace? workspace;

  @override
  State<IndexedSearchPanel> createState() => _IndexedSearchPanelState();
}

class _IndexedSearchPanelState extends State<IndexedSearchPanel> {
  late final SearchCubit _cubit;
  final _activity = TextEditingController();
  AppCopy get copy => widget.copy;

  @override
  void initState() {
    super.initState();
    _cubit = SearchCubit(context.read<SearchRepository>())
      ..change(SearchFilters(query: widget.query))
      ..loadCountries();
  }

  @override
  void didUpdateWidget(IndexedSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) _cubit.query(widget.query);
  }

  @override
  void dispose() {
    _activity.dispose();
    _cubit.close();
    super.dispose();
  }

  String _entity(SearchEntity entity) => switch (entity) {
    SearchEntity.company => copy.local('Company', 'شركة'),
    SearchEntity.product => copy.local('Product', 'منتج'),
    SearchEntity.hsCode => copy.local('HS code', 'رمز جمركي'),
    SearchEntity.category => copy.local('Service category', 'قسم خدمة'),
  };

  String _verification(SearchVerification value) => switch (value) {
    SearchVerification.reviewed => copy.local('Reviewed', 'تمت المراجعة'),
    SearchVerification.verified => copy.local('Verified', 'موثّق'),
  };

  @override
  Widget build(BuildContext context) => BlocBuilder<SearchCubit, SearchState>(
    bloc: _cubit,
    builder: (context, state) {
      final filters = state.filters;
      final category = filters.entity == SearchEntity.category;
      final companyFilters =
          filters.entity == null || filters.entity == SearchEntity.company;
      return ContentPanel(
        children: [
          ExpansionTile(
            key: const ValueKey('discover-advanced-filters'),
            maintainState: true,
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.tune_rounded),
            title: Text(copy.local('Advanced filters', 'عوامل تصفية متقدمة')),
            children: [
              AdaptiveGrid(
                children: [
                  WorkspaceSelect(
                    title: copy.local('Record type', 'نوع السجل'),
                    options: SearchEntity.values,
                    selected: filters.entity,
                    copy: copy,
                    canClear: true,
                    label: _entity,
                    onChanged: (entity) {
                      final keepCompany =
                          entity == null || entity == SearchEntity.company;
                      if (!keepCompany) _activity.clear();
                      _cubit.change(
                        SearchFilters(
                          query: widget.query,
                          entity: entity,
                          country: entity == SearchEntity.category
                              ? null
                              : filters.country,
                          sector: entity == SearchEntity.category
                              ? null
                              : filters.sector,
                          activity: keepCompany ? filters.activity : '',
                          verification: keepCompany
                              ? filters.verification
                              : null,
                        ),
                      );
                    },
                  ),
                  if (!category) ...[
                    WorkspaceSelect(
                      title: copy.local(
                        'Country / HS jurisdiction',
                        'الدولة / النطاق الجمركي',
                      ),
                      options: state.countries.map((item) => item.code),
                      selected: filters.country,
                      copy: copy,
                      canClear: true,
                      label: (code) {
                        final value = state.countries.firstWhere(
                          (item) => item.code == code,
                        );
                        return copy.local(value.nameEn, value.nameAr);
                      },
                      onChanged: (country) => _cubit.change(
                        SearchFilters(
                          query: widget.query,
                          country: country,
                          entity: filters.entity,
                          sector: filters.sector,
                          activity: filters.activity,
                          verification: filters.verification,
                        ),
                      ),
                    ),
                    WorkspaceSelect(
                      title: copy.local('Industry sector', 'القطاع الصناعي'),
                      options: widget.sectors.map((item) => item.id),
                      selected: filters.sector,
                      copy: copy,
                      canClear: true,
                      label: (id) {
                        final value = widget.sectors.firstWhere(
                          (item) => item.id == id,
                        );
                        return copy.local(value.titleEn, value.titleAr);
                      },
                      onChanged: (sector) => _cubit.change(
                        SearchFilters(
                          query: widget.query,
                          country: filters.country,
                          entity: filters.entity,
                          sector: sector,
                          activity: filters.activity,
                          verification: filters.verification,
                        ),
                      ),
                    ),
                  ],
                  if (companyFilters) ...[
                    TextField(
                      key: const ValueKey('search-activity'),
                      controller: _activity,
                      maxLength: 100,
                      decoration: InputDecoration(
                        labelText: copy.local(
                          'Company activity',
                          'نشاط الشركة',
                        ),
                        counterText: '',
                      ),
                      onChanged: (activity) => _cubit.change(
                        SearchFilters(
                          query: widget.query,
                          country: filters.country,
                          entity: filters.entity,
                          sector: filters.sector,
                          activity: activity,
                          verification: filters.verification,
                        ),
                        debounce: true,
                      ),
                    ),
                    WorkspaceSelect(
                      title: copy.local('Company verification', 'توثيق الشركة'),
                      options: SearchVerification.values,
                      selected: filters.verification,
                      copy: copy,
                      canClear: true,
                      label: _verification,
                      onChanged: (verification) => _cubit.change(
                        SearchFilters(
                          query: widget.query,
                          country: filters.country,
                          entity: filters.entity,
                          sector: filters.sector,
                          activity: filters.activity,
                          verification: verification,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (state.countriesFailed && !category)
                TextButton(
                  onPressed: _cubit.loadCountries,
                  child: Text(
                    copy.local('Retry loading countries', 'إعادة تحميل الدول'),
                  ),
                ),
            ],
          ),
          if (filters.active)
            TextButton(
              onPressed: () {
                _activity.clear();
                widget.onClear();
                _cubit.change(const SearchFilters());
              },
              child: Text(
                copy.local('Clear search and filters', 'مسح البحث والمرشحات'),
              ),
            ),
          if (state.loading) const LinearProgressIndicator(),
          if (state.failed)
            AppStatePanel(
              state: AppViewState.error,
              copy: copy,
              onAction: _cubit.retry,
            ),
          if (filters.active &&
              !state.failed &&
              !state.loading &&
              state.results.isEmpty)
            AppStatePanel(
              state: AppViewState.empty,
              copy: copy,
              message: copy.noResults,
            ),
          for (final hit in state.results)
            WorkspaceLink(
              label: [
                _entity(hit.entity),
                if (hit.code != null) hit.code!,
                copy.local(hit.nameEn, hit.nameAr),
                if (hit.verification != null) _verification(hit.verification!),
              ].join(' · '),
              onTap: () => unawaited(_open(context, hit)),
            ),
          if (state.next != null && !state.loading && !state.failed)
            OutlinedButton(
              onPressed: _cubit.more,
              child: Text(copy.local('Load more', 'تحميل المزيد')),
            ),
        ],
      );
    },
  );

  Future<void> _open(BuildContext context, SearchHit hit) async {
    try {
      final Widget destination;
      switch (hit.entity) {
        case SearchEntity.company:
          final company = await _cubit.repository.searchCompany(hit.id);
          destination = CompanyDetailsScreen(company: company, copy: copy);
        case SearchEntity.category:
          final repository =
              context.read<CategoryRepository?>() ??
              const LocalCategoryRepository();
          final entries = repository.categories.isEmpty
              ? await repository.loadCategories()
              : repository.categories;
          final entry = entries.firstWhere((entry) => entry.id == hit.id);
          destination = CategoryDetailsScreen(
            copy: CatalogCopy(copy),
            category: entry,
            workspace: widget.workspace,
          );
        case SearchEntity.product:
          final product = await _cubit.repository.searchProduct(hit.id);
          destination = WorkspacePage(
            title: copy.local(product.english, product.arabic),
            children: [
              LabelValue(
                copy.local(
                  'Published HS references',
                  'المراجع الجمركية المنشورة',
                ),
                product.hs.isEmpty ? copy.unavailable : product.hs,
              ),
            ],
          );
        case SearchEntity.hsCode:
          destination = WorkspacePage(
            title: copy.local(hit.nameEn, hit.nameAr),
            children: [
              LabelValue(_entity(hit.entity), hit.code ?? copy.unavailable),
              LabelValue(
                copy.local(
                  'Tariff system and edition',
                  'نظام التعرفة والإصدار',
                ),
                [hit.system, hit.edition].whereType<String>().join(' · '),
              ),
              LabelValue(copy.countryLabel, hit.country ?? copy.unavailable),
            ],
          );
      }
      if (context.mounted) openWorkspace(context, destination);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              copy.local('This record is unavailable.', 'هذا السجل غير متاح.'),
            ),
          ),
        );
      }
    }
  }
}
