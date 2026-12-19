import 'package:equatable/equatable.dart';

import '../../core/localization/app_copy.dart';
import '../../core/state/client_state_repository.dart';

class AppState extends Equatable {
  const AppState({
    this.language = AppLanguage.english,
    this.scope = 0,
    this.theme = ThemePreference.system,
  });

  final AppLanguage language;
  final int scope;
  final ThemePreference theme;

  AppState copyWith({
    AppLanguage? language,
    int? scope,
    ThemePreference? theme,
  }) => AppState(
    language: language ?? this.language,
    scope: scope ?? this.scope,
    theme: theme ?? this.theme,
  );

  @override
  List<Object> get props => [language, scope, theme];
}
