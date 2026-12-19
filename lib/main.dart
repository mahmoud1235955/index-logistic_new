import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/state/preferences_client_state.dart';
import 'features/access/data/browser_session.dart';
import 'features/access/data/http_auth_repository.dart';
import 'features/claims/data/http_claim_repository.dart';
import 'features/claims/data/http_evidence_repository.dart';
import 'features/community/data/http_community_repository.dart';
import 'features/monetization/data/http_commercial_repository.dart';
import 'features/journeys/data/http_freight_repository.dart';
import 'features/journeys/data/http_reference_provider.dart';
import 'features/journeys/data/http_account_saved_repository.dart';
import 'features/trade/data/http_tariffs.dart';
import 'features/vehicle/data/http_vehicle_rules.dart';
import 'features/directory/data/http_directory_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const api = String.fromEnvironment(
    'INDEX_API_URL',
    defaultValue: 'http://127.0.0.1:3000/api/v1/',
  );
  final url = Uri.parse(api.endsWith('/') ? api : '$api/');
  final client = http.Client();
  final nativeStorage =
      !kIsWeb &&
          url.scheme == 'https' &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)
      ? const FlutterSecureStorage(
          iOptions: IOSOptions(
            accessibility: KeychainAccessibility.unlocked_this_device,
          ),
        )
      : null;
  final sessionKey = 'index-logistics-refresh:$url';
  final auth = HttpAuthRepository(
    url,
    client,
    browserSession: supportsBrowserSession(url),
    nativeSessionStore: nativeStorage == null
        ? null
        : (
            read: () => nativeStorage.read(key: sessionKey),
            write: (token) =>
                nativeStorage.write(key: sessionKey, value: token),
            delete: () => nativeStorage.delete(key: sessionKey),
          ),
  );
  final persistence = PreferencesClientState(SharedPreferencesAsync());
  final startup =
      () async {
        await Future.wait([
          persistence.loadDevicePreferences(),
          if (auth.browserSession)
            auth.restoreBrowserSession()
          else if (nativeStorage != null)
            auth.restoreNativeSession(),
        ]);
        await persistence.activateAccount(auth.profile?.id);
        auth.onSessionChanged = persistence.activateAccount;
      }().catchError((Object _) {
        debugPrint(
          'Index Logistics startup restoration could not be completed.',
        );
        auth.onSessionChanged = persistence.activateAccount;
      });
  final directory = HttpDirectoryRepository(url, client);
  final calculators = CalculatorApi(url, client);
  runApp(
    IndexLogisticsApp(
      showSplash: true,
      startup: startup,
      authRepository: auth,
      persistence: persistence,
      claimRepository: HttpClaimRepository(auth),
      evidenceRepository: HttpEvidenceRepository(auth),
      communityRepository: HttpCommunityRepository(auth),
      commercialRepository: HttpCommercialRepository(auth),
      freightRepository: HttpFreightRepository(auth),
      accountSavedRepository: HttpAccountSavedRepository(auth),
      tariffProvider: HttpTariffs(calculators),
      calculatorApi: calculators,
      vehicleRuleProvider: HttpVehicleRules(calculators),
      referenceProvider: HttpReferenceProvider(url, client),
      homeRepository: directory,
      categoryRepository: directory,
      directoryRepository: directory,
      searchRepository: directory,
    ),
  );
}
