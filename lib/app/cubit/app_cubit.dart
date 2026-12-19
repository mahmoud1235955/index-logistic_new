import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/localization/app_copy.dart';
import '../../core/state/client_state_repository.dart';
import 'app_state.dart';

class AppCubit extends Cubit<AppState> {
  AppCubit([this.persistence])
    : super(
        AppState(
          language: persistence?.language ?? AppLanguage.english,
          theme: persistence?.themePreference ?? ThemePreference.system,
        ),
      ) {
    _workspaceChanges = persistence?.workspaceChanges.listen((_) {
      emit(state.copyWith(scope: state.scope + 1));
    });
  }

  final ClientStateRepository? persistence;
  StreamSubscription<void>? _workspaceChanges;

  void restoreDevicePreferences() {
    emit(
      state.copyWith(
        language: persistence?.language,
        theme: persistence?.themePreference,
      ),
    );
  }

  void toggleLanguage() {
    final language = state.language == AppLanguage.english
        ? AppLanguage.arabic
        : AppLanguage.english;
    emit(state.copyWith(language: language));
    unawaited(persistence?.saveLanguage(language));
  }

  void setTheme(ThemePreference theme) {
    if (theme == state.theme) return;
    emit(state.copyWith(theme: theme));
    unawaited(persistence?.saveThemePreference(theme));
  }

  @override
  Future<void> close() async {
    await _workspaceChanges?.cancel();
    await super.close();
  }
}
