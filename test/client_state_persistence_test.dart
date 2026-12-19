import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/app/cubit/app_cubit.dart';
import 'package:index_logistic/app.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/core/state/client_state_repository.dart';
import 'package:index_logistic/core/state/preferences_client_state.dart';
import 'package:index_logistic/core/theme/app_theme.dart';
import 'package:index_logistic/core/theme/app_tokens.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/access/domain/auth_repository.dart';
import 'package:index_logistic/features/journeys/domain/commercial_models.dart';
import 'package:index_logistic/features/journeys/domain/local_workspace.dart';
import 'package:index_logistic/features/search/domain/search_repository.dart';
import 'package:index_logistic/features/home/presentation/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const firstId = '00000000-0000-4000-a000-000000000001';
const secondId = '00000000-0000-4000-a000-000000000002';
const accountKey = 'index.client.account';
const deviceKey = 'index.client.device';

class _MemoryPreferences implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'Appearance switches immediately, follows System and restores after restart',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 900);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final disk = _MemoryPreferences();
      final preferences = PreferencesClientState(disk);
      await preferences.initialize(null);
      await tester.pumpWidget(IndexLogisticsApp(persistence: preferences));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My Account'));
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('Appearance')),
        alignment: .45,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();

      Brightness appearance() =>
          Theme.of(tester.element(find.text('Dark'))).brightness;
      for (final (choice, expected) in [
        ('Dark', Brightness.dark),
        ('Light', Brightness.light),
        ('System', Brightness.light),
      ]) {
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
        expect(appearance(), expected);
      }
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(appearance(), Brightness.dark);
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      await preferences.saveLanguage(AppLanguage.arabic);
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      tester.view.physicalSize = const Size(1280, 900);
      final restored = PreferencesClientState(disk);
      await restored.initialize(null);
      expect(restored.themePreference, ThemePreference.dark);
      await tester.pumpWidget(IndexLogisticsApp(persistence: restored));
      await tester.pumpAndSettle();
      final home = tester.element(find.byType(HomeScreen));
      expect(Theme.of(home).brightness, Brightness.dark);
      expect(Directionality.of(home), TextDirection.rtl);
      expect(tester.takeException(), isNull);
    },
  );

  test('theme text and brand controls have readable contrast', () {
    double contrast(Color a, Color b) {
      final first = a.computeLuminance();
      final second = b.computeLuminance();
      return first > second
          ? (first + .05) / (second + .05)
          : (second + .05) / (first + .05);
    }

    for (final theme in [IndexTheme.light, IndexTheme.dark]) {
      final colors = AppTokens.colors(theme.brightness);
      final scheme = theme.colorScheme;
      for (final (text, background) in [
        (colors.ink, colors.surface),
        (colors.muted, colors.canvas),
        (colors.ink, colors.selection),
        (colors.green, colors.greenSoft),
        (scheme.onPrimary, scheme.primary),
        (AppTokens.white, AppTokens.navy),
      ]) {
        expect(contrast(text, background), greaterThanOrEqualTo(4.5));
      }
    }
  });
  test(
    'validated restart restores permitted state and logout removes account data',
    () async {
      final disk = _MemoryPreferences();
      String? secureToken;
      var revoked = false;
      final requests = <String>[];
      final client = MockClient((request) async {
        final path = request.url.path;
        requests.add(path);
        if (path.endsWith('/logout')) {
          revoked = true;
          return http.Response('', 204);
        }
        if (path.endsWith('/refresh') && revoked) {
          return http.Response('{"errorCode":"INVALID_SESSION"}', 401);
        }
        if (path.endsWith('/login') || path.endsWith('/refresh')) {
          return http.Response(
            '{"accessToken":"private-access","refreshToken":"private-refresh"}',
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'id': firstId,
            'name': 'First',
            'email': 'first@example.test',
          }),
          200,
        );
      });
      addTearDown(client.close);
      HttpAuthRepository open() => HttpAuthRepository(
        Uri.parse('https://example.test/api/v1/'),
        client,
        nativeSessionStore: (
          read: () async => secureToken,
          write: (value) async {
            secureToken = value;
          },
          delete: () async {
            secureToken = null;
          },
        ),
      );
      final original = open();
      final preferences = PreferencesClientState(disk);
      await preferences.initialize(null);
      final app = AppCubit(preferences);
      addTearDown(app.close);
      app.toggleLanguage();
      preferences.workspace.savePreferences({'message-alerts': true});
      original.onSessionChanged = preferences.activateAccount;
      await original.signIn('first@example.test', 'private-password');
      final workspace = LocalWorkspace(persistence: preferences.workspace);
      addTearDown(workspace.close);
      expect(workspace.state.preferences, isEmpty);
      workspace.preference('quotation-alerts', true);
      workspace.saveQuote(
        QuoteDraft(
          mode: FreightMode.sea,
          fields: {QuoteField.cargo: 'private cargo details'},
        ),
      );
      preferences.workspace.saveSearch(
        const SearchFilters(
          country: 'EG',
          entity: SearchEntity.company,
          query: 'private search terms',
          activity: 'private search activity',
        ),
      );
      preferences.workspace.saveDirectory((
        kind: 'companies',
        country: 'EG',
        sector: 'SEC-02',
        category: 'CAT-04',
      ));
      await preferences.saveThemePreference(ThemePreference.system);
      expect(disk.values.values.join(), isNot(contains('private')));
      expect(secureToken, 'private-refresh');

      final restarted = open();
      await restarted.restoreNativeSession();
      expect(requests.sublist(requests.length - 2), [
        '/api/v1/auth/refresh',
        '/api/v1/me',
      ]);
      final restored = PreferencesClientState(disk);
      await restored.initialize(restarted.profile?.id);
      expect(restored.language, AppLanguage.arabic);
      expect(restored.workspace.preferences, {'quotation-alerts': true});
      expect(restored.workspace.search.country, 'EG');
      expect(restored.workspace.search.query, isEmpty);
      expect(restored.workspace.directory?.category, 'CAT-04');
      expect(restored.workspace.quote?.mode, FreightMode.sea);
      expect(restored.workspace.quote?.fields, isEmpty);

      final stale = restored.workspace;
      restarted.onSessionChanged = restored.activateAccount;
      await restarted.signOut();
      stale.savePreferences({'quotation-alerts': false});
      await restored.saveThemePreference(ThemePreference.dark);
      expect(disk.values.containsKey(accountKey), isFalse);
      expect(restored.workspace.preferences, {'message-alerts': true});
      expect(restored.language, AppLanguage.arabic);
      expect(secureToken, isNull);

      // A revoked token and a stale disk snapshot cannot restore the account.
      secureToken = 'private-refresh';
      disk.values[accountKey] = jsonEncode({'version': 1, 'owner': firstId});
      final expired = open();
      await expired.restoreNativeSession();
      final afterExpiry = PreferencesClientState(disk);
      await afterExpiry.initialize(expired.profile?.id);
      expect(expired.profile, isNull);
      expect(disk.values.containsKey(accountKey), isFalse);
      expect(afterExpiry.workspace.preferences, {'message-alerts': true});
      expect(afterExpiry.themePreference, ThemePreference.dark);
    },
  );

  test(
    'another account and corrupt or outdated settings use safe defaults',
    () async {
      final disk = _MemoryPreferences();
      disk.values[deviceKey] =
          '{"version":0,"language":"arabic","theme":"dark"}';
      disk.values[accountKey] = '{malformed';
      final store = PreferencesClientState(disk);
      await store.initialize(firstId);
      expect(store.language, AppLanguage.english);
      expect(store.themePreference, ThemePreference.system);
      final first = store.workspace;
      first.savePreferences({'message-alerts': true});
      await store.saveLanguage(AppLanguage.english);
      await store.activateAccount(secondId);
      first.savePreferences({'quotation-alerts': true});
      await store.saveLanguage(AppLanguage.english);
      final restarted = PreferencesClientState(disk);
      await restarted.initialize(secondId);
      expect(restarted.workspace.preferences, isEmpty);
      expect(disk.values[accountKey], contains(secondId));
      expect(disk.values[accountKey], isNot(contains(firstId)));
    },
  );

  test(
    'browser rotation rejects a cookie belonging to another account',
    () async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/login')) {
          return http.Response('{"accessToken":"first"}', 200);
        }
        if (request.url.path.endsWith('/refresh')) {
          expect(request.headers['X-Index-Browser-Session'], '1');
          return http.Response('{"accessToken":"second"}', 200);
        }
        if (request.url.path.endsWith('/me')) {
          final id = request.headers['Authorization'] == 'Bearer first'
              ? firstId
              : secondId;
          return http.Response(
            jsonEncode({
              'id': id,
              'name': 'Fixture',
              'email': 'fixture@example.test',
            }),
            200,
          );
        }
        expect(request.headers['Authorization'], 'Bearer first');
        return http.Response('{"errorCode":"INVALID_SESSION"}', 401);
      });
      addTearDown(client.close);
      final auth = HttpAuthRepository(
        Uri.parse('https://example.test/api/v1/'),
        client,
        browserSession: true,
      );
      await auth.signIn('fixture@example.test', 'fixture-password');
      await expectLater(
        auth.requestWithSession(
          'organizations',
          (uri) => http.Request('GET', uri),
        ),
        throwsA(isA<AuthFailure>()),
      );
      expect(auth.profile, isNull);
    },
  );
}
