import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/functional_testing.dart';
import 'core/state/client_state_repository.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/cubit/app_cubit.dart';
import 'app/cubit/app_state.dart';
import 'core/localization/app_copy.dart';
import 'core/theme/app_theme.dart';
import 'features/access/presentation/splash_screen.dart';
import 'features/access/presentation/welcome_screen.dart';
import 'features/access/domain/auth_repository.dart';
import 'features/access/domain/access_flow.dart';
import 'features/access/presentation/auth_preview_screen.dart';
import 'features/catalog/domain/service_category.dart';
import 'features/claims/domain/claim_repository.dart';
import 'features/claims/domain/evidence_repository.dart';
import 'features/community/domain/community_repository.dart';
import 'features/monetization/domain/commercial_repository.dart';
import 'features/journeys/domain/freight_repository.dart';
import 'features/journeys/domain/reference_lookup.dart';
import 'features/journeys/domain/account_saved_repository.dart';
import 'features/trade/domain/tariff_provider.dart';
import 'features/trade/data/http_tariffs.dart';
import 'features/vehicle/domain/country_rule_provider.dart';
import 'features/search/domain/search_repository.dart';
import 'features/directory/domain/directory_repository.dart';
import 'features/directory/domain/trade_explorer_repository.dart';
import 'features/home/data/home_mock_data.dart';
import 'features/home/domain/home_repository.dart';
import 'features/home/presentation/cubit/home_cubit.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/home/presentation/home_browser_history.dart';

class IndexLogisticsApp extends StatelessWidget {
  const IndexLogisticsApp({
    super.key,
    this.homeRepository,
    this.showSplash = false,
    this.startup,
    this.authRepository,
    this.categoryRepository,
    this.directoryRepository,
    this.searchRepository,
    this.claimRepository,
    this.evidenceRepository,
    this.communityRepository,
    this.commercialRepository,
    this.freightRepository,
    this.accountSavedRepository,
    this.tariffProvider,
    this.calculatorApi,
    this.vehicleRuleProvider,
    this.referenceProvider,
    this.persistence,
  });

  final HomeRepository? homeRepository;
  final bool showSplash;
  final Future<void>? startup;
  final AuthRepository? authRepository;
  final CategoryRepository? categoryRepository;
  final DirectoryRepository? directoryRepository;
  final SearchRepository? searchRepository;
  final ClaimRepository? claimRepository;
  final EvidenceRepository? evidenceRepository;
  final CommunityRepository? communityRepository;
  final CommercialRepository? commercialRepository;
  final FreightRepository? freightRepository;
  final AccountSavedRepository? accountSavedRepository;
  final TariffProvider? tariffProvider;
  final CalculatorApi? calculatorApi;
  final ReferenceProvider? referenceProvider;
  final CountryRuleProvider? vehicleRuleProvider;
  final ClientStateRepository? persistence;

  @override
  Widget build(BuildContext context) {
    Widget app = BlocProvider(
      create: (_) => AppCubit(persistence),
      child: _IndexLogisticsAppView(
        homeRepository: homeRepository,
        showSplash: showSplash,
        startup: startup,
      ),
    );
    final repository = authRepository;
    if (referenceProvider case final references?) {
      app = RepositoryProvider<ReferenceProvider>.value(
        value: references,
        child: app,
      );
    }
    if (repository != null) {
      app = RepositoryProvider<AuthRepository>.value(
        value: repository,
        child: app,
      );
    }
    final catalog = categoryRepository;
    if (accountSavedRepository case final saved?) {
      app = RepositoryProvider<AccountSavedRepository>.value(
        value: saved,
        child: app,
      );
    }
    if (catalog != null) {
      app = RepositoryProvider<CategoryRepository>.value(
        value: catalog,
        child: app,
      );
    }
    final directory = directoryRepository;
    if (directory != null) {
      app = RepositoryProvider<DirectoryRepository>.value(
        value: directory,
        child: app,
      );
    }
    if (directory case final TradeExplorerRepository explorer
        when !kReleaseMode ||
            (functionalTesting &&
                const bool.fromEnvironment('INDEX_TRADE_EXPLORER'))) {
      app = RepositoryProvider<TradeExplorerRepository>.value(
        value: explorer,
        child: app,
      );
    }
    final search = searchRepository;
    if (search != null) {
      app = RepositoryProvider<SearchRepository>.value(
        value: search,
        child: app,
      );
    }
    final claims = claimRepository;
    if (claims != null) {
      app = RepositoryProvider<ClaimRepository>.value(
        value: claims,
        child: app,
      );
    }
    final evidence = evidenceRepository;
    if (evidence != null) {
      app = RepositoryProvider<EvidenceRepository>.value(
        value: evidence,
        child: app,
      );
    }
    final community = communityRepository;
    if (community != null) {
      app = RepositoryProvider<CommunityRepository>.value(
        value: community,
        child: app,
      );
    }
    if (commercialRepository case final commercial?) {
      app = RepositoryProvider<CommercialRepository>.value(
        value: commercial,
        child: app,
      );
    }
    final freight = freightRepository;
    if (freight != null) {
      app = RepositoryProvider<FreightRepository>.value(
        value: freight,
        child: app,
      );
    }
    final tariffs = tariffProvider;
    if (calculatorApi case final api?) {
      app = RepositoryProvider<CalculatorApi>.value(value: api, child: app);
    }
    if (tariffs != null) {
      app = RepositoryProvider<TariffProvider>.value(
        value: tariffs,
        child: app,
      );
    }
    if (kIsWeb) app = HomeBrowserHistory(child: app);
    final vehicle = vehicleRuleProvider;
    return vehicle == null
        ? app
        : RepositoryProvider<CountryRuleProvider>.value(
            value: vehicle,
            child: app,
          );
  }
}

class _IndexLogisticsAppView extends StatelessWidget {
  const _IndexLogisticsAppView({
    required this.homeRepository,
    required this.showSplash,
    required this.startup,
  });

  final HomeRepository? homeRepository;
  final bool showSplash;
  final Future<void>? startup;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppCubit, AppState>(
      builder: (context, state) {
        final language = state.language;
        final isArabic = language == AppLanguage.arabic;
        return MaterialApp(
          title: 'Index Logistics',
          debugShowCheckedModeBanner: false,
          theme: IndexTheme.light,
          darkTheme: IndexTheme.dark,
          themeMode: switch (state.theme) {
            ThemePreference.light => ThemeMode.light,
            ThemePreference.dark => ThemeMode.dark,
            ThemePreference.system => ThemeMode.system,
          },
          locale: language.locale,
          supportedLocales: const [
            AppLanguage.english,
            AppLanguage.arabic,
          ].map((language) => language.locale),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) {
            final content = Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: functionalTesting
                  ? Column(
                      children: [
                        Material(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          child: SafeArea(
                            bottom: false,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Center(
                                child: Text(
                                  isArabic
                                      ? 'بيئة الاختبار الوظيفي · بيانات اصطناعية'
                                      : 'Functional testing environment · Synthetic data',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(child: child ?? const SizedBox.shrink()),
                      ],
                    )
                  : child ?? const SizedBox.shrink(),
            );
            return startup == null
                ? content
                : StartupGate(
                    startup: startup!,
                    language: language,
                    onReady: context.read<AppCubit>().restoreDevicePreferences,
                    child: content,
                  );
          },
          routes: {
            '/home': (_) => _HomeDestination(homeRepository: homeRepository),
            '/signed-out': (_) => const AuthPreviewScreen(
              initialStep: AccessStep.signIn,
              signedOutRoot: true,
            ),
          },
          onUnknownRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => _HomeDestination(homeRepository: homeRepository),
          ),
          home: Builder(
            builder: (context) =>
                showSplash && context.read<AuthRepository?>()?.profile == null
                ? const WelcomeScreen()
                : _HomeDestination(homeRepository: homeRepository),
          ),
        );
      },
    );
  }
}

class _HomeDestination extends StatelessWidget {
  const _HomeDestination({required this.homeRepository});

  final HomeRepository? homeRepository;

  @override
  Widget build(BuildContext context) => BlocBuilder<AppCubit, AppState>(
    builder: (context, state) => BlocProvider(
      key: ValueKey(state.scope),
      create: (_) =>
          HomeCubit(homeRepository ?? const HomeMockData())..loadHome(),
      child: HomeScreen(
        language: state.language,
        onToggleLanguage: context.read<AppCubit>().toggleLanguage,
      ),
    ),
  );
}
