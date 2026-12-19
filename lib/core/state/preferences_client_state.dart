import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../localization/app_copy.dart';
import '../../features/journeys/data/package_preferences.dart';
import '../../features/journeys/domain/commercial_models.dart';
import '../../features/search/domain/search_repository.dart';
import 'client_state_repository.dart';

class PreferencesClientState implements ClientStateRepository {
  PreferencesClientState(this._preferences) {
    _workspace = _Workspace(this, _guestKey, null, {});
  }

  static const _deviceKey = 'index.client.device';
  static const _guestKey = 'index.client.guest';
  static const _accountKey = 'index.client.account';
  static final _accountId = RegExp(
    r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  );
  final SharedPreferencesAsync _preferences;
  final _changes = StreamController<void>.broadcast();
  Future<void> _pending = Future.value();
  late _Workspace _workspace;
  String? _account;
  int _revision = 0;
  bool _initialized = false;

  @override
  AppLanguage language = AppLanguage.english;
  @override
  ThemePreference themePreference = ThemePreference.system;
  @override
  WorkspacePreferences get workspace => _workspace;
  @override
  Stream<void> get workspaceChanges => _changes.stream;

  Future<void> initialize(String? account) async {
    await loadDevicePreferences();
    await activateAccount(account);
  }

  Future<void> loadDevicePreferences() async {
    final device = await _read(_deviceKey);
    language =
        _enum(AppLanguage.values, device['language']) ?? AppLanguage.english;
    themePreference =
        _enum(ThemePreference.values, device['theme']) ??
        ThemePreference.system;
  }

  Future<void> activateAccount(String? account) {
    final id = account != null && _accountId.hasMatch(account) ? account : null;
    final revision = ++_revision;
    return _enqueue(() async {
      if (revision != _revision || (_initialized && _account == id)) return;
      final saved = await _read(_accountKey);
      if (revision != _revision) return;
      if (id == null) {
        if (!_initialized || saved['owner'] == _account) {
          await _remove(_accountKey);
        }
      } else if (saved['owner'] != id) {
        await _write(_accountKey, {'owner': id});
      }
      final values = id == null
          ? await _read(_guestKey)
          : saved['owner'] == id
          ? saved
          : const <String, Object?>{};
      if (revision != _revision) return;
      _workspace = _Workspace(
        this,
        id == null ? _guestKey : _accountKey,
        id,
        values,
      );
      _account = id;
      _initialized = true;
      _changes.add(null);
    });
  }

  @override
  Future<void> saveLanguage(AppLanguage value) {
    language = value;
    return _saveDevice();
  }

  @override
  Future<void> saveThemePreference(ThemePreference value) {
    themePreference = value;
    return _saveDevice();
  }

  Future<void> _saveDevice() => _enqueue(
    () => _write(_deviceKey, {
      'language': language.name,
      'theme': themePreference.name,
    }),
  );

  void _saveWorkspace(_Workspace workspace) {
    final revision = _revision;
    unawaited(
      _enqueue(() async {
        if (workspace.owner != null &&
            (await _read(workspace.key))['owner'] != workspace.owner) {
          return;
        }
        if (revision == _revision && identical(workspace, _workspace)) {
          await _write(workspace.key, workspace.encode());
        }
      }),
    );
  }

  Future<void> _enqueue(Future<void> Function() action) {
    return _pending = _pending.then((_) => action());
  }

  Future<Map<String, Object?>> _read(String key) async {
    try {
      final raw = await _preferences.getString(key);
      if (raw == null || raw.length > 16000) return {};
      final value = _map(jsonDecode(raw));
      return value['version'] == 1 ? value : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _write(String key, Map<String, Object?> values) async {
    try {
      await _preferences.setString(key, jsonEncode({'version': 1, ...values}));
    } catch (_) {
      // Preferences remain usable in memory when platform storage is unavailable.
    }
  }

  Future<void> _remove(String key) async {
    try {
      await _preferences.remove(key);
    } catch (_) {
      // Account envelopes are read only after matching a validated account ID.
    }
  }
}

Map<String, Object?> _map(Object? value) =>
    value is Map<String, Object?> ? value : const {};

T? _enum<T extends Enum>(List<T> values, Object? name) =>
    values.where((value) => value.name == name).firstOrNull;

String? _code(Object? value, RegExp pattern) =>
    value is String && pattern.hasMatch(value) ? value : null;

final _country = RegExp(r'^[A-Z]{2}$');
final _sector = RegExp(r'^SEC-0[1-8]$');
final _category = RegExp(r'^CAT-(?:0[1-9]|[12][0-9]|3[0-5])$');
const _preferenceKeys = {
  'profile-visible',
  'requests-visible',
  'quotation-alerts',
  'message-alerts',
};

class _Workspace implements WorkspacePreferences {
  _Workspace(this.store, this.key, this.owner, Map<String, Object?> saved) {
    final settings = _map(saved['preferences']);
    preferences = Map.unmodifiable({
      for (final key in _preferenceKeys)
        if (settings[key] case final bool value) key: value,
    });
    final filters = _map(saved['search']);
    search = SearchFilters(
      entity: _enum(SearchEntity.values, filters['entity']),
      country: _code(filters['country'], _country),
      sector: _code(filters['sector'], _sector),
      verification: _enum(SearchVerification.values, filters['verification']),
    );
    final list = _map(saved['directory']);
    if (list['kind'] case 'companies' || 'products') {
      directory = (
        kind: list['kind'] as String,
        country: _code(list['country'], _country),
        sector: _code(list['sector'], _sector),
        category: _code(list['category'], _category),
      );
    }
    final draft = _map(saved['quote']);
    if (draft.isNotEmpty) {
      quote = QuoteDraft(
        mode: _enum(FreightMode.values, draft['mode']),
        packages: draft['packages'] is String
            ? PackagePreferences.decode(draft['packages'] as String) ?? []
            : [],
        services: {
          if (draft['services'] case final List values)
            for (final value in values) ?_enum(FreightService.values, value),
        },
      );
    }
  }

  final PreferencesClientState store;
  final String key;
  final String? owner;
  @override
  late Map<String, bool> preferences;
  @override
  late SearchFilters search;
  @override
  DirectorySelection? directory;
  @override
  QuoteDraft? quote;

  @override
  void savePreferences(Map<String, bool> values) {
    preferences = Map.unmodifiable({
      for (final entry in values.entries)
        if (_preferenceKeys.contains(entry.key)) entry.key: entry.value,
    });
    store._saveWorkspace(this);
  }

  @override
  void saveSearch(SearchFilters filters) {
    search = SearchFilters(
      entity: filters.entity,
      country: _code(filters.country, _country),
      sector: _code(filters.sector, _sector),
      verification: filters.verification,
    );
    store._saveWorkspace(this);
  }

  @override
  void saveDirectory(DirectorySelection filters) {
    if (filters.kind != 'companies' && filters.kind != 'products') return;
    directory = (
      kind: filters.kind,
      country: _code(filters.country, _country),
      sector: _code(filters.sector, _sector),
      category: _code(filters.category, _category),
    );
    store._saveWorkspace(this);
  }

  @override
  void saveQuote(QuoteDraft draft) {
    quote = QuoteDraft(
      mode: draft.mode,
      packages: draft.packages,
      services: draft.services,
    );
    store._saveWorkspace(this);
  }

  Map<String, Object?> encode() => {
    if (owner != null) 'owner': owner,
    'preferences': preferences,
    'search': {
      'entity': search.entity?.name,
      'country': search.country,
      'sector': search.sector,
      'verification': search.verification?.name,
    },
    if (directory case final filters?)
      'directory': {
        'kind': filters.kind,
        'country': filters.country,
        'sector': filters.sector,
        'category': filters.category,
      },
    if (quote case final draft?)
      'quote': {
        'mode': draft.mode?.name,
        'packages': PackagePreferences.encode(draft.packages),
        'services': draft.services.map((service) => service.name).toList(),
      },
  };
}
