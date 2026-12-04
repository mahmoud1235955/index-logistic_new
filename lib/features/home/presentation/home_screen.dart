import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/state/app_view_state.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_state_panel.dart';
import '../../../core/widgets/index_search_field.dart';
import '../../../core/widgets/port_surface.dart';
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
import 'initial_tab_screen.dart';
import 'sector_details_screen.dart';
import 'sector_photo.dart';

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
  final _workspace = LocalWorkspace();

  AppLanguage get language => widget.language;
  VoidCallback get onToggleLanguage => widget.onToggleLanguage;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _workspace.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = AppCopy(language);
    return BlocBuilder<HomeCubit, HomeState>(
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
                appBar: mobile ? _mobileBar(context, copy) : null,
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
      2 => InitialTabScreen(
        title: copy.communityTab,
        description: copy.communityDescription,
        icon: Icons.groups_outlined,
        copy: copy,
        actionLabel: copy.discoverTab,
        onAction: () => context.read<HomeCubit>().selectTab(1),
        actions: [
          WorkspaceCard(
            key: const ValueKey('community-board-entry'),
            icon: Icons.groups_outlined,
            title: copy.local(
              'Browse commercial community preview',
              'تصفح معاينة المجتمع التجاري',
            ),
            onTap: () => openWorkspace(
              context,
              CommercialBoard(copy: copy, workspace: _workspace),
            ),
          ),
        ],
      ),
      3 => InitialTabScreen(
        title: copy.messagesTab,
        description: copy.messagesDescription,
        icon: Icons.forum_outlined,
        copy: copy,
        actionLabel: copy.homeLabel,
        onAction: () => context.read<HomeCubit>().selectTab(0),
        actions: [
          WorkspaceCard(
            key: const ValueKey('messages-preview-entry'),
            icon: Icons.forum_outlined,
            title: copy.local(
              'Open local conversations',
              'افتح المحادثات المحلية',
            ),
            onTap: () => openWorkspace(
              context,
              MessagesWorkspace(copy: copy, workspace: _workspace),
            ),
          ),
        ],
      ),
      _ => InitialTabScreen(
        title: copy.myAccountTab,
        description: copy.accountDescription,
        icon: Icons.person_outline_rounded,
        showVisitorMode: true,
        copy: copy,
        actionLabel: copy.homeLabel,
        onAction: () => context.read<HomeCubit>().selectTab(0),
        actions: [
          WorkspaceCard(
            key: const ValueKey('account-preview-entry'),
            icon: Icons.manage_accounts_outlined,
            title: copy.local('Open account workspace', 'افتح مساحة الحساب'),
            onTap: () => openWorkspace(
              context,
              AccountWorkspace(
                copy: copy,
                workspace: _workspace,
                onToggleLanguage: onToggleLanguage,
              ),
            ),
          ),
        ],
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
                _welcomeBanner(context, copy, mobile: mobile),
                const SizedBox(height: 22),
                _entryPoints(
                  context,
                  copy,
                  mobile: mobile,
                  tablet: tablet,
                  onDiscover: () => cubit.selectTab(1),
                ),
                TradeExplorerLinks(copy: copy, section: true),
                const SizedBox(height: 16),
                CatalogShortcut(
                  key: const ValueKey('home-catalog-shortcut'),
                  copy: copy,
                  workspace: (
                    session: _workspace,
                    sectors: state.sectors,
                    companies: state.featuredCompanies,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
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
                      ActionChip(
                        avatar: Icon(icon, size: 18),
                        label: Text(label),
                        onPressed: () => openTrade(context, copy, mode),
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
                    state.featuredCompanies,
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
                        onChanged: context.read<HomeCubit>().setSearchQuery,
                        onSubmitted: (_) => FocusScope.of(context).unfocus(),
                      ),
                    ],
                  ),
                ),
                TradeExplorerLinks(copy: copy, section: true),
                if (indexed) ...[
                  const SizedBox(height: 12),
                  IndexedSearchPanel(
                    copy: copy,
                    query: state.searchQuery,
                    sectors: state.sectors,
                    onClear: () => context.read<HomeCubit>().setSearchQuery(''),
                    workspace: (
                      session: _workspace,
                      sectors: state.sectors,
                      companies: state.featuredCompanies,
                    ),
                  ),
                ],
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

  PreferredSizeWidget _mobileBar(BuildContext context, AppCopy copy) => AppBar(
    backgroundColor: AppTokens.navyDeep,
    foregroundColor: AppTokens.white,
    surfaceTintColor: Colors.transparent,
    automaticallyImplyLeading: false,
    titleSpacing: 18,
    title: _brand(copy, compact: true, onDarkSurface: true),
    actions: [
      IconButton(
        tooltip: copy.searchHint,
        onPressed: () => _showSearch(context, copy),
        icon: const Icon(Icons.search_rounded),
      ),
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
                  _brand(copy, onDarkSurface: true),
                  for (var index = 0; index < labels.length; index++)
                    _navLink(
                      labels[index],
                      selectedTab == index,
                      () => cubit.selectTab(index),
                    ),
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

  Widget _brand(
    AppCopy copy, {
    bool compact = false,
    bool onDarkSurface = false,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: compact ? 36 : 40,
        height: compact ? 36 : 40,
        decoration: BoxDecoration(
          color: AppTokens.navy,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.route_rounded, color: Colors.white, size: 22),
      ),
      const SizedBox(width: 10),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            copy.brand,
            style: TextStyle(
              fontSize: 15,
              letterSpacing: 1.7,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: onDarkSurface ? AppTokens.white : AppTokens.navy,
            ),
          ),
          Text(
            copy.brandSub,
            style: TextStyle(
              fontSize: 9,
              letterSpacing: 1.8,
              height: 1.45,
              fontWeight: FontWeight.w700,
              color: onDarkSurface ? const Color(0xFFD7E1E8) : AppTokens.muted,
            ),
          ),
        ],
      ),
    ],
  );

  Widget _navLink(String label, bool selected, VoidCallback onPressed) =>
      TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: selected ? AppTokens.gold : AppTokens.onNavy,
          backgroundColor: selected ? AppTokens.navy : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      );

  Widget _welcomeBanner(
    BuildContext context,
    AppCopy copy, {
    required bool mobile,
  }) {
    final cubit = context.read<HomeCubit>();
    void openSearch() {
      FocusScope.of(context).unfocus();
      cubit.selectTab(1);
    }

    return PortSurface(
      radius: BorderRadius.circular(AppTokens.radiusLg),
      alignment: Alignment(copy.isArabic ? -.45 : .5, .35),
      scrim: LinearGradient(
        begin: AlignmentDirectional.centerStart,
        end: AlignmentDirectional.centerEnd,
        colors: mobile
            ? const [Color(0xED0A2035), Color(0x780A2035)]
            : const [Color(0xF50A2035), Color(0xC60A2035), Color(0x140A2035)],
      ),
      child: Padding(
        padding: EdgeInsets.all(mobile ? 18 : 40),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  copy.homeWelcomeTitle,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    color: AppTokens.white,
                    fontSize: mobile ? 29 : 48,
                    height: 1.13,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  copy.homeWelcomeBody,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: AppTokens.onNavy,
                    fontSize: 14,
                  ),
                ),
                SizedBox(height: mobile ? 14 : 22),
                IndexSearchField(
                  hint: copy.searchHint,
                  controller: _searchController,
                  onChanged: cubit.setSearchQuery,
                  onSubmitted: (_) => openSearch(),
                  onSearch: openSearch,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entryPoints(
    BuildContext context,
    AppCopy copy, {
    required bool mobile,
    required bool tablet,
    required VoidCallback onDiscover,
  }) {
    const points = HomeEntryPoint.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          title: copy.quickAccess,
          subtitle: copy.local(
            'Choose what you want to do.',
            'اختر ما تريد القيام به.',
          ),
          action: copy.seeAll,
          onAction: onDiscover,
        ),
        GridView.builder(
          key: const ValueKey('home-entry-points'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: points.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: mobile
                ? (MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 2 : 3)
                : (tablet || MediaQuery.textScalerOf(context).scale(1) > 1.3
                      ? 3
                      : 6),
            mainAxisExtent: _scaledCardHeight(context, mobile ? 96 : 104),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemBuilder: (context, index) {
            final point = points[index];
            return _entryPointCard(
              context,
              copy,
              point,
              onTap: () => _openEntryPoint(context, copy, point),
            );
          },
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
    color: AppTokens.white,
    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
    child: InkWell(
      key: ValueKey('entry-${point.name}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          border: Border.all(color: AppTokens.line),
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: point == HomeEntryPoint.leopard
                    ? const Color(0xFFFFF3DC)
                    : AppTokens.blueSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                _entryIcon(point),
                color: point == HomeEntryPoint.community
                    ? AppTokens.green
                    : AppTokens.navy,
                size: 25,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              copy.entryPointTitle(point),
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontSize: 14, height: 1.25),
              maxLines: MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 3 : 2,
              overflow: TextOverflow.ellipsis,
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
          crossAxisCount: mobile ? 2 : 4,
          mainAxisExtent: _scaledCardHeight(context, mobile ? 142 : 158),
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
    color: AppTokens.white,
    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
    child: InkWell(
      key: ValueKey('sector-${sector.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: Ink(
        decoration: BoxDecoration(
          border: Border.all(color: AppTokens.line),
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppTokens.radiusMd),
                ),
                child: SectorPhoto(sectorId: sector.id),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(9),
              child: Row(
                children: [
                  Icon(sector.icon, size: 20, color: AppTokens.navy),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      arabic ? sector.titleAr : sector.titleEn,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 13,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 17),
                ],
              ),
            ),
          ],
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
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => SectorDetailsScreen(
          sector: sector,
          companies: companies,
          copy: copy,
          onBrowseCompanies: live
              ? () => openWorkspace(
                  routeContext,
                  DirectoryWorkspace(
                    copy: copy,
                    workspace: _workspace,
                    sectors: sectors,
                    companies: const [],
                    sectorsFirst: true,
                    initialSector: sector.id,
                  ),
                )
              : null,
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
            _brand(copy, onDarkSurface: true),
            Text(
              copy.footer,
              style: const TextStyle(color: Color(0xFFDAE5EC), fontSize: 13),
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
        icon: const Icon(Icons.home_outlined),
        selectedIcon: const Icon(Icons.home_rounded),
        label: copy.homeTab,
      ),
      NavigationDestination(
        icon: const Icon(Icons.explore_outlined),
        selectedIcon: const Icon(Icons.explore_rounded),
        label: copy.discoverTab,
      ),
      NavigationDestination(
        icon: const Icon(Icons.groups_outlined),
        selectedIcon: const Icon(Icons.groups_rounded),
        label: copy.communityTab,
      ),
      NavigationDestination(
        icon: const Icon(Icons.forum_outlined),
        selectedIcon: const Icon(Icons.forum_rounded),
        label: copy.messagesTab,
      ),
      NavigationDestination(
        icon: const Icon(Icons.person_outline_rounded),
        selectedIcon: const Icon(Icons.person_rounded),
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

  Future<void> _showSearch(BuildContext context, AppCopy copy) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => _SearchSheet(
          copy: copy,
          initialQuery: context.read<HomeCubit>().state.searchQuery,
          onChanged: context.read<HomeCubit>().setSearchQuery,
          onSearch: (query) {
            context.read<HomeCubit>().setSearchQuery(query);
            context.read<HomeCubit>().selectTab(1);
            Navigator.of(sheetContext).pop();
          },
        ),
      );

  double _scaledCardHeight(BuildContext context, double baseHeight) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return baseHeight * scale;
  }
}

class _SearchSheet extends StatefulWidget {
  const _SearchSheet({
    required this.copy,
    required this.initialQuery,
    required this.onChanged,
    required this.onSearch,
  });

  final AppCopy copy;
  final String initialQuery;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSearch;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      24,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IndexSearchField(
          hint: widget.copy.searchHint,
          controller: _controller,
          onChanged: (value) {
            widget.onChanged(value);
          },
          onSubmitted: widget.onSearch,
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => widget.onSearch(_controller.text),
            icon: const Icon(Icons.search_rounded),
            label: Text(widget.copy.discoverTab),
          ),
        ),
      ],
    ),
  );
}
