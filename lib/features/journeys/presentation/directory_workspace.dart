import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../directory/domain/company.dart';
import '../../directory/domain/directory_repository.dart';
import '../../directory/domain/trade_explorer_repository.dart';
import '../../directory/presentation/company_details_screen.dart';
import '../../home/domain/sector.dart';
import '../domain/local_workspace.dart';
import 'quote_workspace.dart';
import 'global_trade_explorer.dart';
import 'workspace_widgets.dart';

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
  }) : super(
         DirectoryState(DirectoryFilter(kind: kind, sector: initialSector)),
       );

  final DirectoryRepository? repository;
  final String? category;
  Timer? _debounce;
  int _request = 0;

  void kind(DirectoryKind kind) => _update(
    DirectoryFilter(
      kind: kind,
      query: state.filter.query,
      sector: state.filter.sector,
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
      final foundCountries =
          countries.isNotEmpty || filter.kind == DirectoryKind.products
          ? countries
          : await api.getCountries();
      if (isClosed || request != _request) return;
      if (filter.kind == DirectoryKind.companies) {
        final page = await api.getCompanies(
          query: query,
          sector: filter.sector,
          country: filter.country,
          category: category,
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
    this.sectorsFirst = false,
    this.initialSector,
  });
  final AppCopy copy;
  final LocalWorkspace workspace;
  final List<Sector> sectors;
  final List<Company> companies;
  final bool? exporter;
  final bool sectorsFirst;
  final String? initialSector;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => DirectoryCubit(
      sectorsFirst ? DirectoryKind.companies : DirectoryKind.products,
      repository: context.read<DirectoryRepository?>(),
      category: exporter == null
          ? null
          : exporter!
          ? 'CAT-02'
          : 'CAT-01',
      initialSector: initialSector,
    )..reload(),
    child: BlocBuilder<DirectoryCubit, DirectoryState>(
      builder: (context, state) {
        final cubit = context.read<DirectoryCubit>();
        final live = cubit.repository != null;
        final filter = state.filter;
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
              if (live ||
                  filter.matches(
                    '${company.name} ${company.businessActivity} ${company.businessActivityAr ?? ''} ${company.productCategory ?? ''} ${company.productCategoryAr ?? ''}',
                    company.country,
                    company.sectorId,
                    company.productCategory,
                  ))
                WorkspaceCard(
                  title: company.localizedName(copy.isArabic),
                  icon: Icons.business_outlined,
                  subtitle: copy.isArabic
                      ? company.businessActivityAr ?? company.businessActivity
                      : company.businessActivity,
                  onTap: () => _company(context, company),
                ),
        ];
        final title = sectorsFirst && exporter == null
            ? copy.local('Industry sector filters', 'مرشحات قطاعات الصناعة')
            : copy.local('Commercial discovery', 'الاكتشاف التجاري');
        return WorkspacePage(
          title: title,
          header: WorkspaceHeader(title: title, icon: Icons.business_outlined),
          children: [
            TradeExplorerLinks(
              copy: copy,
              flow: exporter == null
                  ? null
                  : exporter!
                  ? TradeFlow.export
                  : TradeFlow.import,
            ),
            if (live)
              ContentPanel(
                children: [
                  Text(
                    copy.local(
                      'Published directory records. Company activity does not establish documented trade.',
                      'سجلات الدليل المنشورة. نشاط الشركة لا يُثبت عمليات تجارة موثقة.',
                    ),
                  ),
                ],
              )
            else
              WorkspaceNotice(
                copy: copy,
                message: copy.local(
                  'Sample profiles represent potential contacts. Sample product codes are for search practice.',
                  'تمثل الملفات التوضيحية جهات اتصال محتملة. رموز المنتجات مخصصة لتجربة البحث.',
                ),
              ),
            if (exporter != null)
              ContentPanel(
                title: exporter!
                    ? copy.local(
                        'Exporter profile preview',
                        'معاينة ملف المصدر',
                      )
                    : copy.local(
                        'Importer profile preview',
                        'معاينة ملف المستورد',
                      ),
                children: [
                  Text(
                    copy.local(
                      'Browse potential trading partners and product categories.',
                      'تصفح الشركاء التجاريين المحتملين وفئات المنتجات.',
                    ),
                  ),
                ],
              ),
            TextField(
              key: const ValueKey('workspace-directory-search'),
              onChanged: cubit.query,
              decoration: InputDecoration(
                labelText: live
                    ? copy.local(
                        'Product, company or HS code',
                        'منتج أو شركة أو رمز جمركي',
                      )
                    : copy.local(
                        'Product, company or sample HS code',
                        'منتج أو شركة أو رمز جمركي توضيحي',
                      ),
              ),
            ),
            AdaptiveGrid(
              children: [
                WorkspaceSelect(
                  title: copy.local('Record type', 'نوع السجل'),
                  options: DirectoryKind.values,
                  selected: filter.kind,
                  copy: copy,
                  label: (kind) => kind == DirectoryKind.products
                      ? copy.local('Products', 'المنتجات')
                      : copy.local('Companies', 'الشركات'),
                  onChanged: (value) => cubit.kind(value!),
                ),
                WorkspaceSelect(
                  title: copy.local('Industry sector', 'قطاع الصناعة'),
                  options: sectors.map((sector) => sector.id),
                  selected: filter.sector,
                  copy: copy,
                  canClear: true,
                  label: (id) {
                    final sector = sectors.firstWhere(
                      (sector) => sector.id == id,
                    );
                    return copy.local(sector.titleEn, sector.titleAr);
                  },
                  onChanged: (value) =>
                      cubit.filters(filter.country, value, filter.category),
                ),
                if (!live || !products)
                  WorkspaceSelect(
                    title: copy.countryLabel,
                    options: countries,
                    selected: filter.country,
                    copy: copy,
                    canClear: true,
                    label: (code) {
                      if (!live) return _country(code);
                      final match = state.countries.firstWhere(
                        (item) => item.code == code,
                      );
                      return copy.local(match.nameEn, match.nameAr);
                    },
                    onChanged: (value) =>
                        cubit.filters(value, filter.sector, filter.category),
                  ),
                if (!live)
                  WorkspaceSelect(
                    title: copy.local('Product category', 'فئة المنتج'),
                    options: categories,
                    selected: filter.category,
                    copy: copy,
                    canClear: true,
                    label: (value) => value,
                    onChanged: (value) =>
                        cubit.filters(filter.country, filter.sector, value),
                  ),
              ],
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
              ContentPanel(children: [Text(copy.noResults)]),
            ...rows,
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
  }) {
    final item = (
      kind: SavedKind.product,
      id: product.id,
      english: product.english,
      arabic: product.arabic,
    );
    openWorkspace(
      context,
      WorkspacePage(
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
              label: copy.local(
                'Prepare quotation request',
                'جهّز طلب عرض سعر',
              ),
              onTap: () => openWorkspace(
                context,
                QuoteWorkspace(copy: copy, workspace: workspace),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _company(BuildContext context, Company company) {
    final item = (
      kind: SavedKind.company,
      id: company.id ?? company.name,
      english: company.name,
      arabic: company.nameAr ?? company.name,
    );
    openWorkspace(
      context,
      WorkspacePage(
        title: company.localizedName(copy.isArabic),
        children: [
          if (company.id == null) WorkspaceNotice(copy: copy),
          WorkspaceLink(
            label: copy.local('Company profile', 'ملف الشركة'),
            onTap: () => openWorkspace(
              context,
              CompanyDetailsScreen(company: company, copy: copy),
            ),
          ),
          SaveWorkspaceButton(copy: copy, workspace: workspace, item: item),
          Builder(
            builder: (context) => WorkspaceLink(
              label: copy.local('Contact preview', 'معاينة التواصل'),
              onTap: () => guestPreview(
                context,
                copy,
                copy.local('Contact preview', 'معاينة التواصل'),
              ),
            ),
          ),
          Builder(
            builder: (context) => WorkspaceLink(
              label: copy.local(
                'Prepare quotation request',
                'جهّز طلب عرض سعر',
              ),
              onTap: () => openWorkspace(
                context,
                QuoteWorkspace(copy: copy, workspace: workspace),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SaveWorkspaceButton extends StatelessWidget {
  const SaveWorkspaceButton({
    super.key,
    required this.copy,
    required this.workspace,
    required this.item,
  });
  final AppCopy copy;
  final LocalWorkspace workspace;
  final SavedItem item;
  @override
  Widget build(BuildContext context) =>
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
  Widget build(
    BuildContext context,
  ) => BlocBuilder<LocalWorkspace, WorkspaceState>(
    bloc: workspace,
    builder: (context, state) => WorkspacePage(
      title: copy.local('Saved items', 'المحفوظات'),
      children: [
        WorkspaceNotice(
          copy: copy,
          message: copy.local(
            'Available during this app session.',
            'متاحة خلال جلسة التطبيق الحالية.',
          ),
        ),
        if (state.saved.isEmpty)
          Text(copy.local('No saved items yet.', 'لا توجد عناصر محفوظة بعد.')),
        for (final item in state.saved)
          ContentPanel(
            title: copy.local(item.english, item.arabic),
            children: [
              SaveWorkspaceButton(copy: copy, workspace: workspace, item: item),
            ],
          ),
      ],
    ),
  );
}
