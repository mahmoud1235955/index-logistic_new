import '../localization/app_copy.dart';
import '../../features/journeys/domain/commercial_models.dart';
import '../../features/search/domain/search_repository.dart';

enum ThemePreference { light, dark, system }

typedef DirectorySelection = ({
  String kind,
  String? country,
  String? sector,
  String? category,
});

abstract interface class WorkspacePreferences {
  Map<String, bool> get preferences;
  SearchFilters get search;
  DirectorySelection? get directory;
  QuoteDraft? get quote;
  void savePreferences(Map<String, bool> values);
  void saveSearch(SearchFilters filters);
  void saveDirectory(DirectorySelection filters);
  void saveQuote(QuoteDraft draft);
}

abstract interface class ClientStateRepository {
  AppLanguage get language;
  ThemePreference get themePreference;
  WorkspacePreferences get workspace;
  Stream<void> get workspaceChanges;
  Future<void> saveLanguage(AppLanguage language);
  Future<void> saveThemePreference(ThemePreference theme);
}
