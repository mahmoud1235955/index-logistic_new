import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/state/app_view_state.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_state_panel.dart';
import '../../../core/widgets/index_search_field.dart';
import '../../../core/widgets/section_heading.dart';
import '../../catalog/presentation/catalog_screen.dart';
import '../../journeys/domain/local_workspace.dart';
import '../../journeys/presentation/account_workspace.dart';
import '../../journeys/presentation/commercial_board.dart';
import '../../journeys/presentation/directory_workspace.dart';
import '../../journeys/presentation/global_trade_explorer.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../../search/domain/search_repository.dart';
import '../../search/presentation/indexed_search_panel.dart';
import '../../vehicle/presentation/vehicle_screen.dart';
import '../../trade/domain/shipment.dart';
import '../../trade/presentation/trade_screen.dart';
import '../../../features/directory/domain/company.dart';
import '../../../features/directory/domain/directory_repository.dart';
import '../../../features/directory/presentation/company_card.dart';
import '../../../features/directory/presentation/company_details_screen.dart';
import '../domain/home_entry_point.dart';
import '../domain/sector.dart';
import 'cubit/home_cubit.dart';
import 'cubit/home_state.dart';
import 'entry_point_preview_screen.dart';
import 'home_browser_history.dart';
import '../../../app/cubit/app_cubit.dart';
import '../../access/domain/auth_repository.dart';
import '../../monetization/domain/commercial_repository.dart';
import '../../monetization/presentation/notification_screen.dart';
import '../../../core/widgets/adaptive_content.dart';
import 'sector_details_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.language,
    required this.onToggleLanguage,
  });

  final AppLanguage language;
  final VoidCallback onToggleLanguage;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _searchController;
  final _searchFocus = FocusNode();
  late final LocalWorkspace _workspace;
  int? _browserTab;
  HomeBrowserHistoryState? _history;

  AppLanguage get language => widget.language;
  VoidCallback get onToggleLanguage => widget.onToggleLanguage;

  @override
  void initState() {
    super.initState();
    _workspace = LocalWorkspace(
      persistence: context.read<AppCubit?>()?.persistence?.workspace,
    );
    _searchController = TextEditingController();
    if (kIsWeb) {
      _history = HomeBrowserHistory.maybeOf(context);
      _history?.onTabHistory = _restoreBrowserTab;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await SystemNavigator.selectMultiEntryHistory();
        if (mounted) {
          await _writeBrowserTab(
            context.read<HomeCubit>().state.selectedTab,
            replace: true,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _workspace.close();
    if (_history?.onTabHistory == _restoreBrowserTab) {
      _history?.onTabHistory = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = AppCopy(language);
    return BlocConsumer<HomeCubit, HomeState>(
      listenWhen: (before, after) => before.selectedTab != after.selectedTab,
      listener: (context, state) {
        if (!kIsWeb) return;
        final fromHistory = _browserTab == state.selectedTab;
        _browserTab = null;
        if (!fromHistory) _writeBrowserTab(state.selectedTab);
      },
      builder: (context, homeState) {
        if (_searchController.text != homeState.searchQuery) {
          _searchController.value = TextEditingValue(
            text: homeState.searchQuery,
            selection: TextSelection.collapsed(
              offset: homeState.searchQuery.length,
            ),
          );
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final mobile = constraints.maxWidth < 760;
            final tablet = constraints.maxWidth < 1080;
            return PopScope<Object?>(
              canPop: homeState.selectedTab == 0,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && homeState.selectedTab != 0) {
                  context.read<HomeCubit>().selectTab(0);
                }
              },
              child: Scaffold(
                appBar: mobile
                    ? _mobileBar(context, copy, homeState.selectedTab)
                    : null,
                body: Column(
                  children: [
                    if (!mobile)
                      _desktopHeader(
                        context,
                        copy,
                        tablet,
                        homeState.selectedTab,
                      ),
                    Expanded(
                      child: _tabContent(
                        context,
                        copy,
                        homeState,
                        mobile: mobile,
                        tablet: tablet,
                      ),
                    ),
                  ],
                ),
                bottomNavigationBar: mobile
                    ? _mobileNavigation(context, copy, homeState.selectedTab)
                    : null,
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _writeBrowserTab(int tab, {bool replace = false}) =>
      SystemNavigator.routeInformationUpdated(
        uri: Uri.parse(ModalRoute.of(context)?.settings.name ?? '/home'),
        state: {'indexLogisticsTab': tab},
        replace: replace,
      );

  Future<bool> _restoreBrowserTab(RouteInformation information) async {
    final state = information.state;
    if (!mounted ||
        state is! Map ||
        !const {'/', '/home'}.contains(information.uri.path)) {
      return false;
    }
    final requested = state['indexLogisticsTab'];
    if (requested is! int || requested < 0 || requested > 4) return false;
    final signedOut = context.read<AuthRepository?>()?.profile == null;
    final tab = signedOut && requested >= 3 ? 0 : requested;
    final cubit = context.read<HomeCubit>();
    if (ModalRoute.of(context)?.isCurrent == false) {
      if (signedOut) return false;
      await Navigator.of(context).maybePop();
      if (!mounted) return true;
    }
    if (tab != cubit.state.selectedTab) {
      _browserTab = tab;
      cubit.selectTab(tab);
    }
    return true;
  }

  Widget _tabContent(
    BuildContext context,
    AppCopy copy,
    HomeState state, {
    required bool mobile,
    required bool tablet,
  }) {
    return switch (state.selectedTab) {
      0 => _homePage(context, copy, state, mobile: mobile, tablet: tablet),
      1 => _discoverPage(context, copy, state, mobile: mobile, tablet: tablet),
      2 => CommercialBoard(copy: copy, workspace: _workspace, embedded: true),
      3 => MessagesWorkspace(copy: copy, workspace: _workspace, embedded: true),
      _ => AccountWorkspace(
        copy: copy,
        workspace: _workspace,
        onToggleLanguage: onToggleLanguage,
        embedded: true,
      ),
    };
  }

  Widget _homePage(
    BuildContext context,
    AppCopy copy,
    HomeState state, {
    required bool mobile,
    required bool tablet,
  }) {
    final cubit = context.read<HomeCubit>();
    return CustomScrollView(
      key: const ValueKey('home-page-scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: _contentFrame(
            mobile: mobile,
            tablet: tablet,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 18),
                _welcomeBanner(context, copy, state, mobile: mobile),
                const SizedBox(height: 22),
                _entryPoints(
                  context,
                  copy,
                  mobile: mobile,
                  onDiscover: () => cubit.selectTab(1),
                ),
                TradeExplorerLinks(copy: copy, section: true),
                const SizedBox(height: 16),
                ContentPanel(
                  title: copy.local('35 logistics services', '٣٥ خدمة لوجستية'),
                  icon: Icons.view_list_outlined,
                  children: [
                    CatalogShortcut(
                      key: const ValueKey('home-catalog-shortcut'),
                      copy: copy,
                      workspace: (
                        session: _workspace,
                        sectors: state.sectors,
                        companies: state.featuredCompanies,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ContentPanel(
                  title: copy.local('Smart calculators', 'الحاسبات الذكية'),
                  children: [
                    AdaptiveGrid(
                      children: [
                        for (final (mode, label, icon) in [
                          (
                            TradeMode.landed,
                            copy.local('Landed cost', 'تكلفة الوصول'),
                            Icons.calculate_outlined,
                          ),
                          (
                            TradeMode.export,
                            copy.local('Export pricing', 'تسعير التصدير'),
                            Icons.price_check_outlined,
                          ),
                          (
                            TradeMode.freight,
                            copy.local('Freight estimate', 'تقدير تكلفة الشحن'),
                            Icons.local_shipping_outlined,
                          ),
                        ])
                          WorkspaceCard(
                            icon: icon,
                            title: label,
                            onTap: () => openTrade(context, copy, mode),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (state.status == HomeStatus.loaded) ...[
                  _sectors(
                    context,
                    copy,
                    state.sectors,
                    mobile: mobile,
                    onSectorSelected: (sector) => _openSector(
                      context,
                      copy,
                      sector,
                      state.featuredCompanies,
                    ),
                    onSeeAll: () => cubit.selectTab(1),
                  ),
                  const SizedBox(height: 24),
                  _companies(
                    context,
                    copy,
                    state.featuredCompanies
                        .where(
                          (company) =>
                              company.id != null &&
                              company.trustStatus != CompanyTrustStatus.sample,
                        )
                        .toList(),
                    mobile: mobile,
                    tablet: tablet,
                    onSeeAll: () {
                      cubit.setSearchQuery('');
                      cubit.selectTab(1);
                    },
                  ),
                ] else
                  _homeStatusContent(context, state, copy),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(child: _footer(context, copy)),
      ],
    );
  }

  Widget _discoverPage(
    BuildContext context,
    AppCopy copy,
    HomeState state, {
    required bool mobile,
    required bool tablet,
  }) {
    final indexed = context.read<SearchRepository?>() != null;
    final query = state.searchQuery.trim().toLowerCase();
    final sectors = state.sectors.where((sector) {
      return query.isEmpty ||
          sector.titleEn.toLowerCase().contains(query) ||
          sector.titleAr.contains(state.searchQuery.trim());
    }).toList();
    final companies = state.featuredCompanies.where((company) {
      return query.isEmpty ||
          company.name.toLowerCase().contains(query) ||
          (company.nameAr?.contains(query) ?? false) ||
          company.businessActivity.toLowerCase().contains(query) ||
          (company.productCategory?.toLowerCase().contains(query) ?? false) ||
          (company.country?.toLowerCase().contains(query) ?? false) ||
          company.location.toLowerCase().contains(query);
    }).toList();

    return CustomScrollView(
      key: const ValueKey('discover-page-scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: _contentFrame(
            mobile: mobile,
            tablet: tablet,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 24),
                Container(
                  padding: EdgeInsets.all(mobile ? 18 : 26),
                  decoration: BoxDecoration(
                    color: AppTokens.navy,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        copy.discoverTab,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(color: AppTokens.white),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        indexed
                            ? copy.local(
                                'Search the public directory, products, HS codes and services.',
                                'ابحث في دليل الشركات العام والمنتجات والرموز الجمركية والخدمات.',
                              )
                            : copy.discoverDescription,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: AppTokens.onNavy,
                        ),
                      ),
                      const SizedBox(height: 14),
                      IndexSearchField(
                        hint: copy.searchHint,
                        controller: _searchController,
                        focusNode: _searchFocus,
                        onChanged: context.read<HomeCubit>().setSearchQuery,
                        onSubmitted: (_) => FocusScope.of(context).unfocus(),
                      ),
                    ],
                  ),
                ),
                if (indexed) ...[
                  const SizedBox(height: 12),
                  IndexedSearchPanel(
                    copy: copy,
                    query: state.searchQuery,
                    sectors: state.sectors,
                    onClear: () => context.read<HomeCubit>().setSearchQuery(''),
                    persistence: _workspace.persistence,
                    workspace: (
                      session: _workspace,
                      sectors: state.sectors,
                      companies: state.featuredCompanies,
                    ),
                  ),
                ],
                TradeExplorerLinks(copy: copy, section: true),
                const SizedBox(height: 16),
                if (indexed)
                  Semantics(
                    header: true,
                    child: Text(
                      copy.local('Browse the catalog', 'تصفح الدليل'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                CatalogShortcut(
                  key: const ValueKey('discover-catalog-shortcut'),
                  copy: copy,
                  workspace: (
                    session: _workspace,
                    sectors: state.sectors,
                    companies: state.featuredCompanies,
                  ),
                ),
                if (state.status == HomeStatus.loaded) ...[
                  const SizedBox(height: 12),
                  WorkspaceLink(
                    key: const ValueKey('sector-filter-entry'),
                    label: copy.local(
                      'Industry sector filters',
                      'مرشحات قطاعات الصناعة',
                    ),
                    onTap: () => openWorkspace(
                      context,
                      DirectoryWorkspace(
                        copy: copy,
                        workspace: _workspace,
                        sectors: state.sectors,
                        companies: state.featuredCompanies,
                        sectorsFirst: true,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 28),
                if (!indexed || query.isEmpty) ...[
                  if (state.status != HomeStatus.loaded)
                    _homeStatusContent(context, state, copy)
                  else ...[
                    if (sectors.isNotEmpty)
                      _sectors(
                        context,
                        copy,
                        sectors,
                        mobile: mobile,
                        onSectorSelected: (sector) => _openSector(
                          context,
                          copy,
                          sector,
                          state.featuredCompanies,
                        ),
                        onSeeAll: () =>
                            context.read<HomeCubit>().setSearchQuery(''),
                      ),
                    if (companies.isNotEmpty) ...[
                      const SizedBox(height: 32),
                      _companies(
                        context,
                        copy,
                        companies,
                        mobile: mobile,
                        tablet: tablet,
                        onSeeAll: () =>
                            context.read<HomeCubit>().setSearchQuery(''),
                      ),
                    ],
                    if (sectors.isEmpty && companies.isEmpty)
                      AppStatePanel(
                        state: AppViewState.empty,
                        copy: copy,
                        message: copy.noResults,
                        actionLabel: copy.clearSearch,
                        onAction: () =>
                            context.read<HomeCubit>().setSearchQuery(''),
                      ),
                  ],
                ],
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(child: _footer(context, copy)),
      ],
    );
  }

  PreferredSizeWidget _mobileBar(
    BuildContext context,
    AppCopy copy,
    int selectedTab,
  ) => AppBar(
    toolbarHeight: MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 72 : 56,
    backgroundColor: AppTokens.navyDeep,
    foregroundColor: AppTokens.white,
    surfaceTintColor: Colors.transparent,
    automaticallyImplyLeading: false,
    titleSpacing: 18,
    title: _brand(copy, compact: true),
    actions: [
      ..._headerActions(context, copy, selectedTab),
      IconButton(
        tooltip: copy.languageButton,
        onPressed: onToggleLanguage,
        icon: const Icon(Icons.language_rounded),
      ),
      const SizedBox(width: 8),
    ],
  );

  Widget _desktopHeader(
    BuildContext context,
    AppCopy copy,
    bool tablet,
    int selectedTab,
  ) {
    final cubit = context.read<HomeCubit>();
    final labels = [
      copy.homeTab,
      copy.discoverTab,
      copy.communityTab,
      copy.messagesTab,
      copy.myAccountTab,
    ];
    return Container(
      color: AppTokens.navyDeep,
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppTokens.maxContentWidth,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tablet ? 20 : 40,
                vertical: 10,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  _brand(copy),
                  for (var index = 0; index < labels.length; index++)
                    _navLink(
                      labels[index],
                      AppIcons.navigation[index],
                      selectedTab == index,
                      () => cubit.selectTab(index),
                    ),
                  ..._headerActions(context, copy, selectedTab),
                  TextButton(
                    onPressed: onToggleLanguage,
                    style: TextButton.styleFrom(
                      foregroundColor: AppTokens.white,
                    ),
                    child: Text(copy.languageButton),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _brand(AppCopy copy, {bool compact = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text.rich(
        const TextSpan(
          children: [
            TextSpan(text: 'INDEX '),
            TextSpan(
              text: 'LOGISTICS',
              style: TextStyle(color: AppTokens.gold),
            ),
          ],
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: AppTokens.white,
          fontWeight: FontWeight.w800,
          fontSize: compact ? 18 : 24,
        ),
      ),
      Text(
        copy.tradeMapSubtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppTokens.onNavy, fontSize: 11),
      ),
    ],
  );

  Widget _navLink(
    String label,
    IconData icon,
    bool selected,
    VoidCallback onPressed,
  ) => TextButton.icon(
    icon: Icon(icon, size: 18),
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: selected ? AppTokens.navy : AppTokens.onNavy,
      backgroundColor: selected ? AppTokens.gold : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    ),
    label: Text(
      label,
      style: TextStyle(
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    ),
  );

  Widget _welcomeBanner(
    BuildContext context,
    AppCopy copy,
    HomeState state, {
    required bool mobile,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppTokens.of(context).greenSoft,
      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
    ),
    child: Padding(
      padding: EdgeInsets.all(mobile ? 20 : 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              copy.homeWelcomeTitle,
              style: Theme.of(
                context,
              ).textTheme.displaySmall?.copyWith(fontSize: mobile ? 24 : 36),
            ),
          ),
          const SizedBox(height: AppTokens.space2),
          Text(
            copy.homeWelcomeBody,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: AppTokens.space4),
          Wrap(
            spacing: AppTokens.space2,
            runSpacing: AppTokens.space2,
            children: [
              FilledButton.icon(
                onPressed: () => openWorkspace(
                  context,
                  CatalogScreen(
                    copy: copy,
                    workspace: (
                      session: _workspace,
                      sectors: state.sectors,
                      companies: state.featuredCompanies,
                    ),
                  ),
                ),
                icon: const Icon(Icons.view_list_outlined),
                label: Text(copy.browseServices),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppTokens.of(context).surface,
                ),
                onPressed: () =>
                    _openEntryPoint(context, copy, HomeEntryPoint.exporter),
                child: Text(copy.tryExporterJourney),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _entryPoints(
    BuildContext context,
    AppCopy copy, {
    required bool mobile,
    required VoidCallback onDiscover,
  }) {
    const points = HomeEntryPoint.values;
    final columns = mobile ? 2 : 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          title: copy.quickAccess,
          action: copy.seeAll,
          onAction: onDiscover,
        ),
        Column(
          key: const ValueKey('home-entry-points'),
          spacing: 12,
          children: [
            for (var offset = 0; offset < points.length; offset += columns)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    for (final point in points.skip(offset).take(columns))
                      Expanded(
                        child: _entryPointCard(
                          context,
                          copy,
                          point,
                          onTap: () => _openEntryPoint(context, copy, point),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _entryPointCard(
    BuildContext context,
    AppCopy copy,
    HomeEntryPoint point, {
    required VoidCallback onTap,
  }) => Material(
    color: point == HomeEntryPoint.exporter || point == HomeEntryPoint.importer
        ? AppTokens.of(context).goldSoft
        : AppTokens.of(context).surface,
    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
    child: InkWell(
      key: ValueKey('entry-${point.name}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          border: Border.all(color: AppTokens.of(context).line),
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color:
                    point == HomeEntryPoint.exporter ||
                        point == HomeEntryPoint.importer
                    ? AppTokens.of(context).selection
                    : AppTokens.of(context).blueSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                _entryIcon(point),
                color: point == HomeEntryPoint.community
                    ? AppTokens.of(context).green
                    : AppTokens.of(context).navy,
                size: 29,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              copy.entryPointTitle(point),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontSize: 14,
                height: 1.25,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              copy.entryPointSummary(point),
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(height: 1.2),
            ),
          ],
        ),
      ),
    ),
  );

  IconData _entryIcon(HomeEntryPoint point) => switch (point) {
    HomeEntryPoint.exporter => Icons.outbound_outlined,
    HomeEntryPoint.importer => Icons.input_rounded,
    HomeEntryPoint.vehicles => Icons.directions_car_outlined,
    HomeEntryPoint.jobs => Icons.work_outline_rounded,
    HomeEntryPoint.community => Icons.groups_outlined,
    HomeEntryPoint.leopard => Icons.local_shipping_outlined,
  };

  void _openEntryPoint(
    BuildContext context,
    AppCopy copy,
    HomeEntryPoint point,
  ) {
    final cubit = context.read<HomeCubit>();
    if (point == HomeEntryPoint.community) {
      cubit.selectTab(2);
      return;
    }
    if (point == HomeEntryPoint.vehicles) {
      openVehicleImport(context, copy);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryPointPreviewScreen(
          entryPoint: point,
          copy: copy,
          workspace: _workspace,
          sectors: cubit.state.sectors,
          companies: cubit.state.featuredCompanies,
          onExploreSectors: () {
            Navigator.of(context).pop();
            cubit.selectTab(1);
          },
        ),
      ),
    );
  }

  Widget _sectors(
    BuildContext context,
    AppCopy copy,
    List<Sector> sectors, {
    required bool mobile,
    required ValueChanged<Sector> onSectorSelected,
    required VoidCallback onSeeAll,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeading(
        title: copy.sectorsTitle,
        subtitle: copy.sectorsSubtitle,
        action: copy.seeAll,
        onAction: onSeeAll,
      ),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: sectors.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount:
              mobile || MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 2 : 4,
          mainAxisExtent: _scaledCardHeight(context, mobile ? 90 : 104),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemBuilder: (context, index) {
          final sector = sectors[index];
          return _sectorCard(
            context,
            sector,
            copy.isArabic,
            onTap: () => onSectorSelected(sector),
          );
        },
      ),
    ],
  );

  Widget _sectorCard(
    BuildContext context,
    Sector sector,
    bool arabic, {
    required VoidCallback onTap,
  }) => Material(
    color: AppTokens.of(context).surface,
    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
    child: InkWell(
      key: ValueKey('sector-${sector.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: Ink(
        decoration: BoxDecoration(
          border: Border.all(color: AppTokens.of(context).line),
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.space3),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTokens.of(context).greenSoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.space2),
                  child: Icon(
                    AppIcons.sectors[sector.id] ?? Icons.category_outlined,
                    color: AppTokens.of(context).green,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.space2),
              Expanded(
                child: Text(
                  arabic ? sector.titleAr : sector.titleEn,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _companies(
    BuildContext context,
    AppCopy copy,
    List<Company> companies, {
    required bool mobile,
    required bool tablet,
    required VoidCallback onSeeAll,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeading(
        title: copy.featuredTitle,
        subtitle: context.read<DirectoryRepository?>() == null
            ? copy.featuredSubtitle
            : copy.local(
                'Published directory profiles.',
                'ملفات الدليل المنشورة.',
              ),
        action: copy.seeAll,
        onAction: onSeeAll,
      ),
      if (companies.isEmpty)
        AppStatePanel(
          state: AppViewState.empty,
          copy: copy,
          message: context.read<DirectoryRepository?>() == null
              ? copy.noCompanies
              : copy.local(
                  'No published companies yet.',
                  'لا توجد شركات منشورة بعد.',
                ),
          actionLabel: copy.seeAll,
          onAction: onSeeAll,
        )
      else
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: companies
              .map(
                (company) => SizedBox(
                  width: mobile
                      ? double.infinity
                      : tablet
                      ? 320
                      : 340,
                  child: CompanyCard(
                    company: company,
                    copy: copy,
                    onPrimaryAction: () => _openCompany(context, copy, company),
                  ),
                ),
              )
              .toList(),
        ),
    ],
  );

  void _openCompany(BuildContext context, AppCopy copy, Company company) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CompanyDetailsScreen(company: company, copy: copy),
      ),
    );
  }

  void _openSector(
    BuildContext context,
    AppCopy copy,
    Sector sector,
    List<Company> companies,
  ) {
    final live = context.read<DirectoryRepository?>() != null;
    final sectors = context.read<HomeCubit>().state.sectors;
    if (live) {
      openWorkspace(
        context,
        DirectoryWorkspace(
          copy: copy,
          workspace: _workspace,
          sectors: sectors,
          companies: const [],
          sectorsFirst: true,
          initialSector: sector.id,
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SectorDetailsScreen(
          sector: sector,
          companies: companies,
          copy: copy,
          onHome: () {
            Navigator.of(context).pop();
            context.read<HomeCubit>().selectTab(0);
          },
        ),
      ),
    );
  }

  Widget _homeStatusContent(
    BuildContext context,
    HomeState state,
    AppCopy copy,
  ) {
    final homeCubit = context.read<HomeCubit>();
    final viewState = switch (state.status) {
      HomeStatus.initial || HomeStatus.loading => AppViewState.loading,
      HomeStatus.empty => AppViewState.empty,
      HomeStatus.error => AppViewState.error,
      HomeStatus.offline => AppViewState.offline,
      HomeStatus.expired => AppViewState.expired,
      HomeStatus.permissionDenied => AppViewState.permissionDenied,
      HomeStatus.loaded => null,
    };
    if (viewState == null) return const SizedBox.shrink();

    final canRetry = switch (viewState) {
      AppViewState.error || AppViewState.offline => true,
      _ => false,
    };
    final canChangeDestination =
        viewState == AppViewState.expired ||
        viewState == AppViewState.permissionDenied ||
        viewState == AppViewState.empty;
    final destinationTab = state.selectedTab == 0 ? 1 : 0;
    final live = context.read<DirectoryRepository?>() != null;
    final message = live
        ? switch (viewState) {
            AppViewState.loading => copy.local(
              'Loading trade sectors and the public directory.',
              'جارٍ تحميل قطاعات التجارة ودليل الشركات العام.',
            ),
            AppViewState.error => copy.local(
              'We couldn’t load the directory. Try again.',
              'تعذّر تحميل الدليل. أعد المحاولة.',
            ),
            AppViewState.empty => copy.local(
              'No public records are available yet.',
              'لا توجد سجلات عامة حتى الآن.',
            ),
            _ => null,
          }
        : (viewState == AppViewState.empty ? copy.homeEmpty : null);
    return AppStatePanel(
      state: viewState,
      copy: copy,
      message: message,
      actionLabel: canChangeDestination
          ? destinationTab == 1
                ? copy.exploreSectors
                : copy.homeLabel
          : null,
      onAction: canRetry
          ? homeCubit.loadHome
          : canChangeDestination
          ? () => homeCubit.selectTab(destinationTab)
          : null,
    );
  }

  Widget _footer(BuildContext context, AppCopy copy) => Container(
    color: AppTokens.navyDeep,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppTokens.maxContentWidth),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 10,
          children: [
            _brand(copy),
            Text(
              copy.footer,
              style: const TextStyle(color: AppTokens.onNavy, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _mobileNavigation(
    BuildContext context,
    AppCopy copy,
    int selectedTab,
  ) => NavigationBar(
    selectedIndex: selectedTab,
    onDestinationSelected: context.read<HomeCubit>().selectTab,
    destinations: [
      NavigationDestination(
        icon: Icon(AppIcons.navigation[0]),
        label: copy.homeTab,
      ),
      NavigationDestination(
        icon: Icon(AppIcons.navigation[1]),
        label: copy.discoverTab,
      ),
      NavigationDestination(
        icon: Icon(AppIcons.navigation[2]),
        label: copy.communityTab,
      ),
      NavigationDestination(
        icon: Icon(AppIcons.navigation[3]),
        label: copy.messagesTab,
      ),
      NavigationDestination(
        icon: Icon(AppIcons.navigation[4]),
        label: copy.myAccountTab,
      ),
    ],
  );

  Widget _contentFrame({
    required bool mobile,
    required bool tablet,
    required Widget child,
  }) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppTokens.maxContentWidth),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: mobile
              ? 16
              : tablet
              ? 24
              : 40,
        ),
        child: child,
      ),
    ),
  );

  List<Widget> _headerActions(
    BuildContext context,
    AppCopy copy,
    int selectedTab,
  ) => [
    if (selectedTab != 1)
      IconButton(
        key: const ValueKey('global-search'),
        color: AppTokens.white,
        tooltip: copy.local('Search', 'البحث'),
        onPressed: () {
          context.read<HomeCubit>().selectTab(1);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _searchFocus.requestFocus();
          });
        },
        icon: const Icon(Icons.search_rounded),
      ),
    if (context.read<CommercialRepository?>() != null)
      IconButton(
        key: const ValueKey('global-notifications'),
        color: AppTokens.white,
        tooltip: copy.local('Notifications', 'الإشعارات'),
        onPressed: () => openWorkspace(context, NotificationScreen(copy: copy)),
        icon: const Icon(Icons.notifications_none_rounded),
      ),
  ];

  double _scaledCardHeight(BuildContext context, double baseHeight) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return baseHeight * scale;
  }
}
