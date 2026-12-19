import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/state/client_state_repository.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../catalog/domain/service_category.dart';
import '../../community/domain/community_repository.dart';
import '../../community/presentation/community_screen.dart';
import '../../directory/domain/company.dart';
import '../../directory/domain/directory_repository.dart';
import '../../directory/domain/trade_explorer_repository.dart';
import '../../directory/presentation/company_details_screen.dart';
import '../../directory/presentation/company_directory_facts.dart';
import '../../home/domain/sector.dart';
import '../../search/domain/search_repository.dart';
import '../domain/commercial_models.dart';
import '../domain/local_workspace.dart';
import 'quote_workspace.dart';
import 'global_trade_explorer.dart';
import 'workspace_widgets.dart';
import 'account_saved_records.dart';

enum DirectoryKind { products, companies }

const _products = <DirectoryProduct>[
  (
    id: 'sample-berries',
    english: 'Sample strawberry product',
    arabic: 'منتج فراولة توضيحي',
    country: 'Egypt',
    sector: 'SEC-01',
    category: 'Fruit',
    hs: 'DEMO-HS-01',
  ),
  (
    id: 'sample-cotton',
    english: 'Sample cotton fabric',
    arabic: 'نسيج قطني توضيحي',
    country: 'Egypt',
    sector: 'SEC-02',
    category: 'Textiles',
    hs: 'DEMO-HS-02',
  ),
  (
    id: 'sample-furniture',
    english: 'Sample wooden furniture',
    arabic: 'أثاث خشبي توضيحي',
    country: 'Jordan',
    sector: 'SEC-08',
    category: 'Furniture',
    hs: 'DEMO-HS-08',
  ),
];

class DirectoryFilter {
  const DirectoryFilter({
    this.kind = DirectoryKind.products,
    this.query = '',
    this.country,
    this.sector,
    this.category,
  });
  final DirectoryKind kind;
  final String query;
  final String? country, sector, category;

  bool matches(
    String name,
    String? country,
    String? sector,
    String? category,
  ) =>
      (this.country == null || country == this.country) &&
      (this.sector == null || sector == this.sector) &&
      (this.category == null || category == this.category) &&
      name.toLowerCase().contains(query.trim().toLowerCase());
}

class DirectoryState {
  const DirectoryState(
    this.filter, {
    this.companies = const [],
    this.products = const [],
    this.countries = const [],
    this.next,
    this.loading = false,
    this.failed = false,
  });

  final DirectoryFilter filter;
  final List<Company> companies;
  final List<DirectoryProduct> products;
  final List<DirectoryCountry> countries;
  final String? next;
  final bool loading, failed;
}

class DirectoryCubit extends Cubit<DirectoryState> {
  DirectoryCubit(
    DirectoryKind kind, {
    this.repository,
    this.category,
    String? initialSector,
    this.persistence,
  }) : super(
         DirectoryState(
           DirectoryFilter(
             kind:
                 DirectoryKind.values
                     .where(
                       (value) => value.name == persistence?.directory?.kind,
                     )
                     .firstOrNull ??
                 kind,
             sector: initialSector ?? persistence?.directory?.sector,
             country: persistence?.directory?.country,
             category: persistence?.directory?.category,
           ),
         ),
       );

  final DirectoryRepository? repository;
  final String? category;
  final WorkspacePreferences? persistence;
  Timer? _debounce;
  int _request = 0;

  void kind(DirectoryKind kind) => _update(
    DirectoryFilter(
      kind: kind,
      query: state.filter.query,
      sector: state.filter.sector,
      country: state.filter.country,
    ),
  );
  void query(String query) => _update(
    DirectoryFilter(
      kind: state.filter.kind,
      query: query,
      country: state.filter.country,
      sector: state.filter.sector,
      category: state.filter.category,
    ),
    debounce: true,
  );
  void filters(String? country, String? sector, String? category) => _update(
    DirectoryFilter(
      kind: state.filter.kind,
      query: state.filter.query,
      country: country,
      sector: sector,
      category: category,
    ),
  );

  void reload() => _update(state.filter);

  void loadMore() {
    if (state.next != null && !state.loading) {
      unawaited(_load(++_request, state.filter, previous: state));
    }
  }

  void _update(DirectoryFilter filter, {bool debounce = false}) {
    final previous = state.filter;
    if (previous.kind != filter.kind ||
        previous.country != filter.country ||
        previous.sector != filter.sector ||
        previous.category != filter.category) {
      persistence?.saveDirectory((
        kind: filter.kind.name,
        country: filter.country,
        sector: filter.sector,
        category: filter.category,
      ));
    }
    _debounce?.cancel();
    final request = ++_request;
    emit(
      DirectoryState(
        filter,
        countries: state.countries,
        loading: repository != null,
      ),
    );
    if (repository == null) return;
    if (debounce) {
      _debounce = Timer(
        const Duration(milliseconds: 250),
        () => unawaited(_load(request, filter)),
      );
    } else {
      unawaited(_load(request, filter));
    }
  }

  Future<void> _load(
    int request,
    DirectoryFilter filter, {
    DirectoryState? previous,
  }) async {
    final countries = state.countries;
    if (previous != null) {
      emit(
        DirectoryState(
          filter,
          companies: previous.companies,
          products: previous.products,
          countries: countries,
          next: previous.next,
          loading: true,
        ),
      );
    }
    try {
      final api = repository!;
      final query = filter.query.trim();
      final foundCountries = countries.isNotEmpty
          ? countries
          : await api.getCountries();
      if (isClosed || request != _request) return;
      if (filter.kind == DirectoryKind.companies) {
        final page = await api.getCompanies(
          query: query,
          sector: filter.sector,
          country: filter.country,
          category: category ?? filter.category,
          after: previous?.next,
        );
        if (isClosed || request != _request) return;
        emit(
          DirectoryState(
            filter,
            countries: foundCountries,
            next: page.next,
            companies: [...?previous?.companies, ...page.items],
          ),
        );
      } else {
        final page = await api.getProducts(
          query: query,
          sector: filter.sector,
          country: filter.country,
          after: previous?.next,
        );
        if (isClosed || request != _request) return;
        emit(
          DirectoryState(
            filter,
            countries: foundCountries,
            next: page.next,
            products: [...?previous?.products, ...page.items],
          ),
        );
      }
    } catch (_) {
      if (isClosed || request != _request) return;
      emit(
        DirectoryState(
          filter,
          countries: countries,
          failed: true,
          companies: previous?.companies ?? const [],
          products: previous?.products ?? const [],
          next: previous?.next,
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _debounce?.cancel();
    return super.close();
  }
}

class DirectoryWorkspace extends StatelessWidget {
  const DirectoryWorkspace({
    super.key,
    required this.copy,
    required this.workspace,
    required this.sectors,
    required this.companies,
    this.exporter,
    this.companyCategory,
    this.providerCategory,
    this.sectorsFirst = false,
    this.initialSector,
  });
  final AppCopy copy;
  final LocalWorkspace workspace;
  final List<Sector> sectors;
  final List<Company> companies;
  final bool? exporter;
  final String? companyCategory;
  final ServiceCategory? providerCategory;
  final bool sectorsFirst;
  final String? initialSector;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => DirectoryCubit(
      sectorsFirst ||
              exporter != null ||
              providerCategory != null ||
              context.read<DirectoryRepository?>() != null
          ? DirectoryKind.companies
          : DirectoryKind.products,
      repository: context.read<DirectoryRepository?>(),
      category:
          providerCategory?.id ??
          companyCategory ??
          (exporter == null ? null : (exporter! ? 'CAT-02' : 'CAT-01')),
      initialSector: initialSector,
      persistence:
          providerCategory == null &&
              companyCategory == null &&
              exporter == null &&
              initialSector == null &&
              !sectorsFirst
          ? workspace.persistence
          : null,
    )..reload(),
    child: BlocBuilder<DirectoryCubit, DirectoryState>(
      builder: (context, state) {
        final cubit = context.read<DirectoryCubit>();
        final live = cubit.repository != null;
        final filter = state.filter;
        final provider = providerCategory;
        final products = filter.kind == DirectoryKind.products;
        final countries = live
            ? state.countries.map((item) => item.code).toList()
            : (<String>{
                for (final item in _products) ?item.country,
                for (final company in companies) ?company.country,
              }.toList()..sort());
        final categories = products
            ? {for (final item in _products) ?item.category}
            : {for (final company in companies) ?company.productCategory};
        final rows = [
          if (products)
            for (final item in live ? state.products : _products)
              if (live ||
                  filter.matches(
                    '${item.english} ${item.arabic} ${item.hs} ${item.category}',
                    item.country,
                    item.sector,
                    item.category,
                  ))
                WorkspaceCard(
                  title: copy.local(item.english, item.arabic),
                  icon: Icons.inventory_2_outlined,
                  subtitle: item.hs.isEmpty ? null : item.hs,
                  onTap: () => _product(context, item, live: live),
                ),
          if (!products)
            for (final company in live ? state.companies : companies)
              if ((provider == null ||
                      company.categoryIds.contains(provider.id)) &&
                  (live ||
                      filter.matches(
                        '${company.name} ${company.businessActivity} ${company.businessActivityAr ?? ''} ${company.productCategory ?? ''} ${company.productCategoryAr ?? ''}',
                        company.country,
                        company.sectorId,
                        company.productCategory,
                      )))
                ContentPanel(
                  title: company.localizedName(copy.isArabic),
                  children: [
                    CompanyDirectoryFacts(company: company, copy: copy),
                    WorkspaceLink(
                      label: copy.local(
                        'Open company profile',
                        'افتح ملف الشركة',
                      ),
                      onTap: () => _company(context, company),
                    ),
                  ],
                ),
        ];
        final suppliers = state.companies
            .where(
              (company) =>
                  company.id != null && company.categoryIds.contains('CAT-02'),
            )
            .toList();
        final title = provider != null
            ? copy.local(provider.nameEn, provider.nameAr)
            : switch (exporter) {
                true => copy.journeyTitle(exporter: true),
                false => copy.journeyTitle(exporter: false),
                null => copy.local('Commercial directory', 'الدليل التجاري'),
              };
        final sectorTitle = sectors
            .where((item) => item.id == filter.sector)
            .map((item) => copy.local(item.titleEn, item.titleAr))
            .firstOrNull;
        final sectorSelect = WorkspaceSelect(
          title: copy.local('Industry sector', 'قطاع الصناعة'),
          options: sectors.map((sector) => sector.id),
          selected: filter.sector,
          copy: copy,
          canClear: true,
          searchable: true,
          label: (id) {
            final sector = sectors.firstWhere((item) => item.id == id);
            return copy.local(sector.titleEn, sector.titleAr);
          },
          onChanged: (value) =>
              cubit.filters(filter.country, value, filter.category),
        );
        final countrySelect = WorkspaceSelect(
          title: switch (exporter) {
            true => copy.local('Target market', 'السوق المستهدف'),
            false => copy.local('Supply country', 'بلد التوريد'),
            null => copy.countryLabel,
          },
          options: countries,
          selected: filter.country,
          copy: copy,
          canClear: true,
          searchable: true,
          label: (code) {
            if (!live) return _country(code);
            final match = state.countries.firstWhere(
              (item) => item.code == code,
            );
            return copy.local(match.nameEn, match.nameAr);
          },
          searchText: (code) {
            if (!live) return code;
            final match = state.countries.firstWhere(
              (item) => item.code == code,
            );
            return '$code ${match.nameEn} ${match.nameAr}';
          },
          onChanged: (value) =>
              cubit.filters(value, filter.sector, filter.category),
        );
        final searchField = TextField(
          key: const ValueKey('workspace-directory-search'),
          onChanged: cubit.query,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: exporter != null
                ? copy.local('Product or HS code', 'المنتج أو الرمز الجمركي')
                : provider != null
                ? copy.local(
                    'Provider name or activity',
                    'اسم مقدم الخدمة أو النشاط',
                  )
                : live
                ? copy.local(
                    'Product, company or HS code',
                    'منتج أو شركة أو رمز جمركي',
                  )
                : copy.local(
                    'Product, company or sample HS code',
                    'منتج أو شركة أو رمز جمركي توضيحي',
                  ),
          ),
        );
        final resultsHeading = GlobalKey();
        final steps = [
          copy.local('Sector', 'القطاع'),
          copy.local('Product', 'المنتج'),
          exporter == true
              ? copy.local('Target market', 'السوق المستهدف')
              : copy.local('Supply country', 'بلد التوريد'),
          copy.local('Results', 'النتائج'),
        ];
        final currentStep = filter.sector == null
            ? 0
            : filter.query.trim().isEmpty
            ? 1
            : filter.country == null
            ? 2
            : 3;
        return WorkspacePage(
          title: title,
          header: WorkspaceHeader(
            title: title,
            description: sectorTitle,
            icon: Icons.business_outlined,
            compact: true,
          ),
          children: [
            if (!live) WorkspaceNotice(copy: copy),
            if (exporter == null) searchField,
            if (exporter == null && provider == null)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final kind in DirectoryKind.values)
                    ChoiceChip(
                      selected: filter.kind == kind,
                      label: Text(
                        kind == DirectoryKind.products
                            ? copy.local('Products', 'المنتجات')
                            : copy.local('Companies', 'الشركات'),
                      ),
                      onSelected: (_) {
                        if (filter.kind != kind) cubit.kind(kind);
                      },
                    ),
                ],
              ),
            if (exporter != null)
              ContentPanel(
                icon: exporter == true
                    ? Icons.outbox_outlined
                    : Icons.inventory_2_outlined,
                title: exporter == true
                    ? copy.local(
                        'Explore export markets',
                        'استكشف أسواق التصدير',
                      )
                    : copy.local(
                        'Find eligible suppliers',
                        'ابحث عن الموردين المؤهلين',
                      ),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final (index, label) in steps.indexed)
                        Semantics(
                          selected: index == currentStep,
                          child: Chip(
                            label: Text('${index + 1} · $label'),
                            backgroundColor: index == currentStep
                                ? AppTokens.of(context).selection
                                : AppTokens.of(context).blueSoft,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AdaptiveGrid(
                    children: [sectorSelect, searchField, countrySelect],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(
                      key: const ValueKey('journey-view-results'),
                      onPressed: () {
                        FocusScope.of(context).unfocus();
                        if (resultsHeading.currentContext case final target?) {
                          Scrollable.ensureVisible(
                            target,
                            duration: const Duration(milliseconds: 200),
                          );
                        }
                      },
                      icon: const Icon(Icons.search),
                      label: Text(
                        exporter == true
                            ? copy.local(
                                'View market results',
                                'اعرض نتائج الأسواق',
                              )
                            : copy.local(
                                'View supplier results',
                                'اعرض نتائج الموردين',
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            if (exporter == null || !live)
              ExpansionTile(
                key: const PageStorageKey('directory-filters'),
                title: Text(
                  copy.local('Advanced filters', 'عوامل التصفية المتقدمة'),
                ),
                children: [
                  AdaptiveGrid(
                    children: [
                      if (exporter == null) ...[sectorSelect, countrySelect],
                      if (live &&
                          !products &&
                          exporter == null &&
                          provider == null)
                        WorkspaceSelect(
                          title: copy.local('Company activity', 'نشاط الشركة'),
                          options: _companyActivities.keys,
                          selected: filter.category,
                          copy: copy,
                          canClear: true,
                          label: (id) {
                            final (english, arabic) = _companyActivities[id]!;
                            return copy.local(english, arabic);
                          },
                          onChanged: (value) => cubit.filters(
                            filter.country,
                            filter.sector,
                            value,
                          ),
                        ),
                      if (!live && provider == null)
                        WorkspaceSelect(
                          title: copy.local('Product category', 'فئة المنتج'),
                          options: categories,
                          selected: filter.category,
                          copy: copy,
                          canClear: true,
                          label: (value) => value,
                          onChanged: (value) => cubit.filters(
                            filter.country,
                            filter.sector,
                            value,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            if (exporter != null)
              Semantics(
                key: resultsHeading,
                header: true,
                child: Text(
                  exporter == true
                      ? copy.local(
                          'Export market results',
                          'نتائج أسواق التصدير',
                        )
                      : copy.local('Supplier results', 'نتائج الموردين'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            if (exporter == true &&
                live &&
                context.read<CommunityRepository?>() != null)
              WorkspaceLink(
                icon: Icons.forum_outlined,
                label: copy.local(
                  'Browse Community purchase requests',
                  'تصفح طلبات الشراء في المجتمع',
                ),
                onTap: () {
                  final query = filter.query.trim();
                  final productName =
                      RegExp(r'[A-Za-z\u0621-\u064A]').hasMatch(query) &&
                      !RegExp(
                        r'^(?:DEMO[- ]+)?HS(?:[- .:]|$)',
                        caseSensitive: false,
                      ).hasMatch(query);
                  openWorkspace(
                    context,
                    CommunityScreen(
                      copy: copy,
                      initialKind: 'purchase',
                      initialFilters: {
                        'country': ?filter.country,
                        'sector': ?filter.sector,
                        if (productName) 'product': query,
                      },
                    ),
                  );
                },
              ),
            if (!state.loading && !state.failed && rows.isNotEmpty)
              Text(
                copy.local(
                  '${rows.length} results loaded',
                  'تم تحميل ${rows.length} نتيجة',
                ),
              ),
            if (state.loading) const LinearProgressIndicator(),
            if (state.failed)
              WorkspaceLink(
                label: copy.local(
                  'Directory unavailable. Retry',
                  'الدليل غير متاح. أعد المحاولة',
                ),
                onTap: state.next == null ? cubit.reload : cubit.loadMore,
              ),
            if (rows.isEmpty && !state.loading && !state.failed)
              ContentPanel(
                children: [
                  Text(
                    exporter == true && live
                        ? copy.local(
                            'No published results match your filters. This view does not establish reviewed demand in the selected market.',
                            'لا توجد نتائج منشورة تطابق عوامل التصفية. لا تثبت هذه النتائج وجود طلب مُراجع في السوق المختار.',
                          )
                        : provider == null
                        ? copy.noResults
                        : copy.local(
                            'No published providers match these filters.',
                            'لا يوجد مقدمو خدمة منشورون يطابقون هذه المرشحات.',
                          ),
                  ),
                ],
              ),
            if (provider == null && !products && suppliers.length >= 2)
              WorkspaceLink(
                label: copy.local('Compare suppliers', 'قارن الموردين'),
                onTap: () => openWorkspace(
                  context,
                  DirectorySupplierComparison(
                    companies: suppliers,
                    copy: copy,
                    openCompany: _company,
                  ),
                ),
              ),
            AdaptiveGrid(children: rows),
            if (state.next != null && !state.loading && !state.failed)
              WorkspaceLink(
                label: copy.local('Load more', 'تحميل المزيد'),
                onTap: cubit.loadMore,
              ),
            WorkspaceLink(
              label: copy.local(
                'Saved companies and products',
                'الشركات والمنتجات المحفوظة',
              ),
              onTap: () => openWorkspace(
                context,
                SavedWorkspace(copy: copy, workspace: workspace),
              ),
            ),
            if (live && provider == null)
              Text(
                copy.local(
                  'Directory listings describe published profiles. Independently reviewed trade evidence and national statistics are available in Global Trade Explorer.',
                  'تعرض نتائج الدليل الملفات المنشورة. تتوفر الأدلة التجارية المراجعة بشكل مستقل والإحصاءات الوطنية في مستكشف التجارة العالمية.',
                ),
              ),
            if (provider == null)
              TradeExplorerLinks(
                copy: copy,
                flow: exporter == null
                    ? null
                    : exporter!
                    ? TradeFlow.export
                    : TradeFlow.import,
              ),
          ],
        );
      },
    ),
  );

  String _country(String name) {
    for (final company in companies) {
      if (company.country == name && company.countryAr != null) {
        return copy.local(name, company.countryAr!);
      }
    }
    return switch (name) {
      'Egypt' => copy.local(name, 'مصر'),
      'Jordan' => copy.local(name, 'الأردن'),
      _ => name,
    };
  }

  void _product(
    BuildContext context,
    DirectoryProduct product, {
    required bool live,
  }) => openWorkspace(context, _productPage(product, live: live));

  Widget _productPage(DirectoryProduct product, {required bool live}) {
    final item = (
      kind: SavedKind.product,
      id: product.id,
      english: product.english,
      arabic: product.arabic,
    );
    return WorkspacePage(
      title: copy.local(product.english, product.arabic),
      children: [
        if (!live) WorkspaceNotice(copy: copy),
        ContentPanel(
          children: [
            if (product.country != null)
              LabelValue(copy.countryLabel, _country(product.country!)),
            if (product.category != null)
              LabelValue(
                copy.local('Product category', 'فئة المنتج'),
                product.category!,
              ),
            LabelValue(
              live
                  ? copy.local(
                      'Published HS references',
                      'المراجع الجمركية المنشورة',
                    )
                  : copy.local(
                      'Synthetic HS search key',
                      'رمز البحث الجمركي الاصطناعي',
                    ),
              product.hs.isEmpty ? copy.unavailable : product.hs,
            ),
          ],
        ),
        SaveWorkspaceButton(copy: copy, workspace: workspace, item: item),
        Builder(
          builder: (context) => WorkspaceLink(
            label: copy.local('Prepare quotation request', 'جهّز طلب عرض سعر'),
            onTap: () => openWorkspace(
              context,
              QuoteWorkspace(copy: copy, workspace: workspace),
            ),
          ),
        ),
      ],
    );
  }

  void _company(BuildContext context, Company company) {
    final categoryId = providerCategory?.id;
    final roadProvider = categoryId == 'CAT-08' || categoryId == 'CAT-11';
    final service = switch (categoryId) {
      'CAT-04' => FreightService.insurance,
      'CAT-05' => FreightService.inspection,
      'CAT-07' => FreightService.storage,
      'CAT-18' => FreightService.packaging,
      _ => null,
    };
    final item = (
      kind: SavedKind.company,
      id: company.id ?? company.name,
      english: company.name,
      arabic: company.nameAr ?? company.name,
    );
    openWorkspace(
      context,
      CompanyDetailsScreen(
        company: company,
        copy: copy,
        sectorNames: sectors
            .where((sector) => company.inSector(sector.id))
            .map((sector) => copy.local(sector.titleEn, sector.titleAr))
            .toList(),
        actions: [
          SaveWorkspaceButton(copy: copy, workspace: workspace, item: item),
          if (!company.isPublicProfile &&
              (roadProvider ||
                  service != null ||
                  categoryId == 'CAT-12' ||
                  categoryId == 'CAT-17') &&
              company.id != null &&
              company.trustStatus != CompanyTrustStatus.sample)
            Builder(
              builder: (context) => WorkspaceLink(
                icon: Icons.request_quote_outlined,
                label: copy.local(
                  'Prepare freight quotation draft',
                  'جهّز مسودة طلب عرض سعر للشحن',
                ),
                onTap: () => openWorkspace(
                  context,
                  QuoteWorkspace(
                    copy: copy,
                    workspace: workspace,
                    savedDraft: service != null
                        ? QuoteDraft(services: {service})
                        : roadProvider &&
                              workspace.state.quote?.mode != FreightMode.road
                        ? QuoteDraft(mode: FreightMode.road)
                        : null,
                    recipient: (
                      id: company.id!,
                      name: copy.local(
                        company.name,
                        company.nameAr ?? company.name,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
        onProduct: context.read<SearchRepository?>() == null
            ? null
            : (detailContext, productId) => openWorkspace(
                detailContext,
                _LinkedProduct(
                  copy: copy,
                  repository: context.read<SearchRepository>(),
                  productId: productId,
                  page: (product) => _productPage(product, live: true),
                ),
              ),
      ),
    );
  }
}

const _companyActivities = {
  'CAT-01': ('Importers', 'المستوردون'),
  'CAT-02': ('Exporters', 'المصدّرون'),
  'CAT-07': ('Warehousing', 'التخزين'),
  'CAT-08': ('Domestic transport', 'النقل الداخلي'),
  'CAT-09': ('Sea freight', 'الشحن البحري'),
  'CAT-10': ('Air cargo', 'الشحن الجوي'),
  'CAT-11': ('Road freight', 'الشحن البري'),
  'CAT-12': ('Freight forwarders', 'وكلاء الشحن'),
  'CAT-17': ('Customs clearance', 'التخليص الجمركي'),
};

class _LinkedProduct extends StatefulWidget {
  const _LinkedProduct({
    required this.copy,
    required this.repository,
    required this.productId,
    required this.page,
  });

  final AppCopy copy;
  final SearchRepository repository;
  final String productId;
  final Widget Function(DirectoryProduct) page;

  @override
  State<_LinkedProduct> createState() => _LinkedProductState();
}

class _LinkedProductState extends State<_LinkedProduct> {
  late var _load = widget.repository.searchProduct(widget.productId);

  @override
  Widget build(BuildContext context) => FutureBuilder<DirectoryProduct>(
    future: _load,
    builder: (context, snapshot) {
      if (snapshot.hasData) return widget.page(snapshot.requireData);
      return WorkspacePage(
        title: widget.copy.local('Product details', 'تفاصيل المنتج'),
        children: [
          if (snapshot.hasError)
            WorkspaceLink(
              label: widget.copy.local(
                'Product unavailable. Retry',
                'المنتج غير متاح. أعد المحاولة',
              ),
              onTap: () => setState(
                () => _load = widget.repository.searchProduct(widget.productId),
              ),
            )
          else
            const LinearProgressIndicator(),
        ],
      );
    },
  );
}

class SaveWorkspaceButton extends StatelessWidget {
  const SaveWorkspaceButton({
    super.key,
    required this.copy,
    required this.workspace,
    required this.item,
    this.sessionOnly = false,
  });
  final AppCopy copy;
  final LocalWorkspace workspace;
  final SavedItem item;
  final bool sessionOnly;
  @override
  Widget build(BuildContext context) =>
      (!sessionOnly
          ? AccountSavedRecords.available(context, copy, item: item)
          : null) ??
      BlocBuilder<LocalWorkspace, WorkspaceState>(
        bloc: workspace,
        builder: (context, state) => WorkspaceLink(
          label: workspace.saved(item)
              ? copy.local('Remove from saved', 'إزالة من المحفوظات')
              : copy.local('Save locally', 'حفظ محلي'),
          icon: workspace.saved(item)
              ? Icons.bookmark
              : Icons.bookmark_add_outlined,
          onTap: () => workspace.toggleSaved(item),
        ),
      );
}

class SavedWorkspace extends StatelessWidget {
  const SavedWorkspace({
    super.key,
    required this.copy,
    required this.workspace,
  });
  final AppCopy copy;
  final LocalWorkspace workspace;

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<LocalWorkspace, WorkspaceState>(
        bloc: workspace,
        builder: (context, state) => WorkspacePage(
          title: copy.local('Saved items', 'المحفوظات'),
          children: [
            ?AccountSavedRecords.available(context, copy),
            WorkspaceNotice(
              copy: copy,
              message: copy.local(
                'Available during this app session.',
                'متاحة خلال جلسة التطبيق الحالية.',
              ),
            ),
            if (state.saved.isEmpty)
              Text(
                copy.local('No saved items yet.', 'لا توجد عناصر محفوظة بعد.'),
              ),
            for (final item in state.saved)
              ContentPanel(
                title: copy.local(item.english, item.arabic),
                children: [
                  SaveWorkspaceButton(
                    copy: copy,
                    workspace: workspace,
                    item: item,
                    sessionOnly: true,
                  ),
                ],
              ),
          ],
        ),
      );
}
