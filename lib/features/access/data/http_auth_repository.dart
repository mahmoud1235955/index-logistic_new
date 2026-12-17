import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../domain/access_flow.dart';
import '../domain/auth_repository.dart';
import 'browser_session.dart';

class HttpAuthRepository
    implements AuthRepository, StaffMfaRepository, BusinessAccountRepository {
  HttpAuthRepository(this.baseUrl, this.client, {this.browserSession = false});

  final Uri baseUrl;
  final http.Client client;
  final bool browserSession;
  String? _access;
  String? _refresh;
  Future<void>? _rotation;

  @override
  AuthProfile? profile;

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? data,
    String? access,
    bool useBrowserSession = false,
  }) {
    final request = _jsonRequest(method, baseUrl.resolve(path), data);
    if (browserSession && useBrowserSession) {
      request.headers['X-Index-Browser-Session'] = '1';
    }
    return _sendRequest(request, access);
  }

  Future<T> _withSessionLock<T>(Future<T> Function() action) =>
      browserSession ? lockBrowserSession(action) : action();

  Future<void> restoreBrowserSession() async {
    if (!browserSession) return;
    try {
      await _rotate(restoring: true);
      _readProfile(await _authorized('GET', 'me'));
    } on AuthFailure {
      _clear();
    }
  }

  http.Request _jsonRequest(
    String method,
    Uri url,
    Map<String, Object?>? data,
  ) {
    final request = http.Request(method, url);
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(data);
    }
    return request;
  }

  Future<Map<String, dynamic>> _sendRequest(
    http.BaseRequest request,
    String? access, {
    bool wrapList = false,
  }) async {
    try {
      if (access != null) request.headers['Authorization'] = 'Bearer $access';
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 204) return const {};
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final body = wrapList && decoded is List<dynamic>
          ? <String, dynamic>{'data': decoded}
          : decoded as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AuthFailure(body['errorCode'] as String? ?? 'UNAVAILABLE');
      }
      return body;
    } on AuthFailure {
      rethrow;
    } on Exception {
      throw const AuthFailure('UNAVAILABLE');
    } on TypeError {
      throw const AuthFailure('UNAVAILABLE');
    }
  }

  @override
  Future<void> register(String name, String email, String password) async {
    await _send(
      'POST',
      'auth/register',
      data: {'name': name, 'email': email, 'password': password},
    );
  }

  @override
  Future<void> verify(String code, String password) async {
    await _send(
      'POST',
      'auth/verify-email',
      data: {'code': code, 'password': password},
    );
  }

  @override
  Future<AuthProfile> signIn(String email, String password) =>
      _signIn(email, password);

  @override
  Future<AuthProfile> signInWithCode(
    String email,
    String password,
    String code,
  ) => _signIn(email, password, code);

  Future<AuthProfile> _signIn(
    String email,
    String password, [
    String? staffCode,
  ]) async {
    await _withSessionLock(() async {
      final tokens = await _send(
        'POST',
        'auth/login',
        data: {'email': email, 'password': password, 'staffCode': ?staffCode},
        useBrowserSession: true,
      );
      _setTokens(tokens);
    });
    try {
      return _readProfile(await _authorized('GET', 'me'));
    } catch (_) {
      try {
        await signOut();
      } on AuthFailure {
        _clear();
      }
      rethrow;
    }
  }

  @override
  Future<void> requestReset(String email) async {
    await _send('POST', 'auth/forgot-password', data: {'email': email});
  }

  @override
  Future<void> reset(String code, String password) async {
    await _withSessionLock(() async {
      await _send(
        'POST',
        'auth/reset-password',
        data: {'code': code, 'password': password},
        useBrowserSession: true,
      );
      _clear();
    });
  }

  @override
  Future<AuthProfile> saveProfile(String name, AccountType type) async =>
      _readProfile(
        await _authorized('PATCH', 'me', {
          'name': name,
          'accountType': type.name,
        }),
      );

  @override
  Future<void> signOut() async {
    if (_access == null) throw const AuthFailure('AUTH_REQUIRED');
    try {
      await beforeSignOut?.call();
    } catch (_) {
      // The server session must still be revoked when device cleanup fails.
    }
    await _withSessionLock(() async {
      await _send(
        'POST',
        'auth/logout',
        data: _refreshBody(),
        useBrowserSession: true,
      );
      _clear();
    });
  }

  Future<void> Function()? beforeSignOut;

  Future<Map<String, dynamic>> _authorized(
    String method,
    String path, [
    Map<String, String>? data,
  ]) => requestWithSession(path, (url) => _jsonRequest(method, url, data));

  Future<Map<String, dynamic>> requestWithSession(
    String path,
    http.BaseRequest Function(Uri url) build,
  ) => _sessionRequest(path, build, _sendRequest);

  Stream<String> eventLinesWithSession(String path) async* {
    final response = await _sessionRequest(
      path,
      (url) =>
          http.Request('GET', url)..headers['Accept'] = 'text/event-stream',
      (request, access) async {
        request.headers['Authorization'] = 'Bearer $access';
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200 &&
            (response.headers['content-type'] ?? '').startsWith(
              'text/event-stream',
            )) {
          return response;
        }
        await response.stream.drain<void>().timeout(const Duration(seconds: 8));
        throw AuthFailure(
          response.statusCode == 401 ? 'INVALID_SESSION' : 'UNAVAILABLE',
        );
      },
    );
    yield* response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());
  }

  Future<Uint8List> privateBytesWithSession(
    String path,
    Map<String, String>? data, {
    String mime = 'application/octet-stream',
  }) => _sessionRequest(
    path,
    (url) => data == null
        ? http.Request('GET', url)
        : _jsonRequest('POST', url, data),
    (request, access) async {
      try {
        request.headers['Authorization'] = 'Bearer $access';
        final response = await client
            .send(request)
            .then(http.Response.fromStream)
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) {
          final error = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
          throw AuthFailure(error['errorCode'] as String? ?? 'UNAVAILABLE');
        }
        if (!(response.headers['content-type'] ?? '').startsWith(mime)) {
          throw const AuthFailure('UNAVAILABLE');
        }
        return response.bodyBytes;
      } on AuthFailure {
        rethrow;
      } catch (_) {
        throw const AuthFailure('UNAVAILABLE');
      }
    },
  );

  Future<T> _sessionRequest<T>(
    String path,
    http.BaseRequest Function(Uri url) build,
    Future<T> Function(http.BaseRequest request, String access) send,
  ) async {
    final url = baseUrl.resolve(path);
    final sent = _access;
    if (sent == null) throw const AuthFailure('AUTH_REQUIRED');
    try {
      return await send(build(url), sent);
    } on AuthFailure catch (error) {
      if (error.code != 'INVALID_SESSION') rethrow;
      if (_access == sent) {
        await (_rotation ??= _rotate().whenComplete(() => _rotation = null));
      }
      final refreshed = _access;
      if (refreshed == null) throw const AuthFailure('AUTH_REQUIRED');
      return send(build(url), refreshed);
    }
  }

  @override
  Future<({List<AccountOption> countries, List<AccountOption> sectors})>
  profileOptions() async {
    final response = await _authorized('GET', 'me/profile-options');
    List<AccountOption> options(String key, String idKey) =>
        (response[key] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map(
              (row) => (
                id: row[idKey] as String,
                nameEn: row['nameEn'] as String,
                nameAr: row['nameAr'] as String,
              ),
            )
            .toList(growable: false);
    return (
      countries: options('countries', 'code'),
      sectors: options('sectors', 'id'),
    );
  }

  @override
  Future<AuthProfile> saveBusinessProfile(AuthProfile profile) async =>
      _readProfile(
        await requestWithSession(
          'me',
          (url) => _jsonRequest('PATCH', url, {
            'name': profile.name,
            'accountType': profile.accountType?.name,
            'accountKind': profile.accountKind!,
            'profileCountryCode': profile.countryCode,
            'jobTitle': profile.jobTitle,
            'businessActivity': profile.businessActivity,
            'businessSectorIds': profile.sectorIds,
          }),
        ),
      );

  Future<List<Map<String, dynamic>>> _accountRows(String path) async =>
      (await _sessionRequest(
        path,
        (url) => http.Request('GET', url),
        (request, access) => _sendRequest(request, access, wrapList: true),
      ))['data'].cast<Map<String, dynamic>>();

  @override
  Future<List<AccountOrganization>> organizations() async =>
      (await _accountRows('organizations'))
          .map((row) {
            final organization = row['organization'] as Map<String, dynamic>;
            return (
              id: organization['id'] as String,
              name: organization['name'] as String,
              role: row['role'] as String,
            );
          })
          .toList(growable: false);

  @override
  Future<List<AccountMember>> organizationMembers(String id) async =>
      (await _accountRows('organizations/$id/members'))
          .map(
            (row) => (
              id: row['userId'] as String,
              name: (row['user'] as Map)['name'] as String,
              role: row['role'] as String,
              manageable: row['manageable'] == true,
            ),
          )
          .toList(growable: false);

  @override
  Future<void> createOrganization(String name) async {
    await _authorized('POST', 'organizations', {'name': name});
  }

  @override
  Future<void> renameOrganization(String id, String name) async {
    await _authorized('PATCH', 'organizations/$id', {'name': name});
  }

  @override
  Future<void> addOrganizationMember(
    String id,
    String email,
    String role,
  ) async {
    await _authorized('POST', 'organizations/$id/members', {
      'email': email,
      'role': role,
    });
  }

  @override
  Future<void> removeOrganizationMember(String id, String memberId) async {
    await _authorized('DELETE', 'organizations/$id/members/$memberId');
  }

  Map<String, String> _refreshBody() {
    if (browserSession) return const {};
    final refresh = _refresh;
    if (refresh == null) throw const AuthFailure('AUTH_REQUIRED');
    return {'refreshToken': refresh};
  }

  Future<void> _rotate({bool restoring = false}) => _withSessionLock(() async {
    if (!restoring && _access == null) {
      throw const AuthFailure('AUTH_REQUIRED');
    }
    try {
      _setTokens(
        await _send(
          'POST',
          'auth/refresh',
          data: _refreshBody(),
          useBrowserSession: true,
        ),
      );
    } on AuthFailure catch (error) {
      if (error.code == 'INVALID_SESSION') _clear();
      rethrow;
    }
  });

  void _setTokens(Map<String, dynamic> data) {
    final access = data['accessToken'];
    final refresh = data['refreshToken'];
    if (access is! String ||
        access.isEmpty ||
        (!browserSession && (refresh is! String || refresh.isEmpty))) {
      throw const AuthFailure('UNAVAILABLE');
    }
    _access = access;
    _refresh = browserSession ? null : refresh as String;
  }

  AuthProfile _readProfile(Map<String, dynamic> data) {
    final name = data['name'];
    final email = data['email'];
    if (name is! String || email is! String) {
      throw const AuthFailure('UNAVAILABLE');
    }
    return profile = AuthProfile(
      name: name,
      email: email,
      accountKind: data['accountKind'] as String?,
      countryCode: data['profileCountryCode'] as String?,
      jobTitle: data['jobTitle'] as String?,
      businessActivity: data['businessActivity'] as String?,
      sectorIds: (data['businessSectorIds'] as List<dynamic>? ?? [])
          .cast<String>(),
      accountType: AccountType.values
          .where((type) => type.name == data['accountType'])
          .firstOrNull,
    );
  }

  void _clear() {
    _access = null;
    _refresh = null;
    profile = null;
  }
}
