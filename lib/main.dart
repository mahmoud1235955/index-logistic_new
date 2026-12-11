import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'app.dart';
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
  const api = String.fromEnvironment(
    'INDEX_API_URL',
    defaultValue: 'http://127.0.0.1:3000/api/v1/',
  );
  final url = Uri.parse(api.endsWith('/') ? api : '$api/');
  final client = http.Client();
  final auth = HttpAuthRepository(
    url,
    client,
    browserSession: supportsBrowserSession(url),
  );
  if (auth.browserSession) await auth.restoreBrowserSession();
  final directory = HttpDirectoryRepository(url, client);
  final calculators = CalculatorApi(url, client);
  runApp(
    IndexLogisticsApp(
      showSplash: auth.profile == null,
      authRepository: auth,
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
