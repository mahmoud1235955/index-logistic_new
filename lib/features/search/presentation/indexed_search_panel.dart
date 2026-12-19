import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/state/app_view_state.dart';
import '../../../core/state/client_state_repository.dart';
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
    this.persistence,
  });

  final AppCopy copy;
  final String query;
  final List<Sector> sectors;
  final VoidCallback onClear;
  final CatalogWorkspace? workspace;
  final WorkspacePreferences? persistence;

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
    _cubit = SearchCubit(
      context.read<SearchRepository>(),
      persistence: widget.persistence,
    );
    _cubit
      ..change(_cubit.state.filters.withQuery(widget.query))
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
      final grouped = <SearchEntity, List<SearchHit>>{};
      for (final hit in state.results) {
        (grouped[hit.entity] ??= []).add(hit);
      }
      return ContentPanel(
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final entity in <SearchEntity?>[
                null,
                ...SearchEntity.values,
              ])
                ChoiceChip(
                  label: Text(_tabLabel(entity)),
                  selected: filters.entity == entity,
                  onSelected: (selected) {
                    if (selected) _selectEntity(entity);
                  },
                ),
            ],
          ),
          if (!category)
            if (MediaQuery.sizeOf(context).width < 700)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('discover-advanced-filters'),
                  icon: const Icon(Icons.tune_rounded),
                  label: Text(_filterLabel),
                  onPressed: () => _showFilters(context),
                ),
              )
            else
              ExpansionTile(
                key: const ValueKey('discover-advanced-filters'),
                tilePadding: EdgeInsets.zero,
                leading: const Icon(Icons.tune_rounded),
                title: Text(_filterLabel),
                children: _filterFields(state),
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
          if (state.results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Semantics(
                header: true,
                child: Text(
                  copy.local('Search results', 'نتائج البحث'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
          for (final group in grouped.entries) ...[
            Semantics(
              header: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 8),
                child: Text(
                  _tabLabel(group.key),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            for (final hit in group.value)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: WorkspaceCard(
                  title: copy.local(hit.nameEn, hit.nameAr),
                  subtitle: [
                    _entity(hit.entity),
                    if (hit.entity == SearchEntity.category) hit.id,
                    if (hit.code != null) hit.code!,
                    if (hit.country != null) hit.country!,
                    if (hit.verification != null)
                      _verification(hit.verification!),
                  ].join(' · '),
                  icon: switch (hit.entity) {
                    SearchEntity.company => Icons.business_outlined,
                    SearchEntity.product => Icons.inventory_2_outlined,
                    SearchEntity.hsCode => Icons.tag,
                    SearchEntity.category => Icons.design_services_outlined,
                  },
                  onTap: () => unawaited(_open(context, hit)),
                ),
              ),
          ],
          if (state.next != null && !state.loading && !state.failed)
            OutlinedButton(
              onPressed: _cubit.more,
              child: Text(copy.local('Load more', 'تحميل المزيد')),
            ),
        ],
      );
    },
  );

  String get _filterLabel => copy.local('Filters', 'عوامل التصفية');

  String _tabLabel(SearchEntity? entity) => switch (entity) {
    null => copy.local('All', 'الكل'),
    SearchEntity.company => copy.local('Companies', 'الشركات'),
    SearchEntity.product => copy.local('Products', 'المنتجات'),
    SearchEntity.hsCode => copy.local('HS Codes', 'الرموز الجمركية'),
    SearchEntity.category => copy.local('Services', 'الخدمات'),
  };

  void _selectEntity(SearchEntity? entity) {
    final current = _cubit.state.filters;
    final company = entity == null || entity == SearchEntity.company;
    final category = entity == SearchEntity.category;
    if (!company) _activity.clear();
    _cubit.change(
      SearchFilters(
        query: widget.query,
        entity: entity,
        country: category ? null : current.country,
        sector: category ? null : current.sector,
        activity: company ? current.activity : '',
        verification: company ? current.verification : null,
      ),
    );
  }

  Future<void> _showFilters(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => BlocBuilder<SearchCubit, SearchState>(
      bloc: _cubit,
      builder: (context, state) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                _filterLabel,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 12),
            ..._filterFields(state),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(copy.local('Show results', 'عرض النتائج')),
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _filterFields(SearchState state) {
    final filters = state.filters;
    final category = filters.entity == SearchEntity.category;
    final companyFilters =
        filters.entity == null || filters.entity == SearchEntity.company;
    return [
      AdaptiveGrid(
        children: [
          if (!category) ...[
            WorkspaceSelect(
              key: const ValueKey('search-country-filter'),
              title: copy.local(
                'Country / HS jurisdiction',
                'الدولة / النطاق الجمركي',
              ),
              options: state.countries.map((item) => item.code),
              selected: filters.country,
              searchable: true,
              searchText: (code) {
                final country = state.countries.firstWhere(
                  (item) => item.code == code,
                );
                return '$code ${country.nameEn} ${country.nameAr}';
              },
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
              key: const ValueKey('search-sector-filter'),
              title: copy.local('Industry sector', 'القطاع الصناعي'),
              options: widget.sectors.map((item) => item.id),
              selected: filters.sector,
              searchable: true,
              searchText: (id) {
                final sector = widget.sectors.firstWhere(
                  (item) => item.id == id,
                );
                return '$id ${sector.titleEn} ${sector.titleAr}';
              },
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
                labelText: copy.local('Company activity', 'نشاط الشركة'),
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
    ];
  }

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
