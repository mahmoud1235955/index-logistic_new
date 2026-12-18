import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../access/domain/auth_repository.dart';
import '../domain/community_repository.dart';

typedef CommunityState = ({
  bool busy,
  List<CommunityRecord> rows,
  CommunityRecord details,
  String? next,
  String? error,
  bool saved,
});

class CommunityCubit extends Cubit<CommunityState> {
  CommunityCubit(
    this.repository,
    this.screen, {
    String? kind,
    Map<String, String> initialFilters = const {},
  }) : _filters = {'kind': ?kind, ...initialFilters},
       super((
         busy: false,
         rows: [],
         details: {},
         next: null,
         error: null,
         saved: false,
       )) {
    if (screen.endsWith('/messages')) {
      _refresh = Timer.periodic(const Duration(seconds: 5), (_) => load());
    }
    if (screen == 'contacts') {
      _refresh = Timer.periodic(const Duration(seconds: 10), (_) {
        if (state.error != 'AUTH_REQUIRED' &&
            state.error != 'INVALID_SESSION') {
          load();
        }
      });
    }
  }
  final CommunityRepository repository;
  final String screen;
  Map<String, String> _filters;
  Timer? _refresh;
  Timer? _expiry;
  String? _messageBefore;

  @override
  Future<void> close() {
    _refresh?.cancel();
    _expiry?.cancel();
    return super.close();
  }

  Map<String, String> get filters => Map.unmodifiable(_filters);
  bool get viewingOlderMessages => _messageBefore != null;

  DateTime? _postExpires(CommunityRecord row) => row['expiresAt'] is String
      ? DateTime.tryParse(row['expiresAt'] as String)
      : null;

  List<CommunityRecord> _openPosts(List<CommunityRecord> rows) {
    final now = DateTime.now();
    return rows
        .where((row) => _postExpires(row)?.isAfter(now) ?? true)
        .toList();
  }

  void _schedulePostExpiry(List<CommunityRecord> rows) {
    final dates = rows.map(_postExpires).nonNulls.toList()..sort();
    if (dates.isEmpty) return;
    _expiry = Timer(dates.first.difference(DateTime.now()), () {
      if (isClosed) return;
      final current = state;
      final rows = _openPosts(current.rows);
      emit((
        busy: current.busy,
        rows: rows,
        details: current.details,
        next: current.next,
        error: current.error,
        saved: current.saved,
      ));
      _schedulePostExpiry(rows);
    });
  }

  Future<void> viewMessages(String? before) async {
    if (state.busy) return;
    _messageBefore = before;
    await load();
  }

  Future<void> load() => _run();
  Future<void> filter(Map<String, String> values) async {
    if (state.busy) return;
    _filters = Map.of(values);
    if (screen == 'posts') {
      emit((
        busy: false,
        rows: [],
        details: {},
        next: null,
        error: null,
        saved: false,
      ));
    }
    await _run();
  }

  Future<void> more() async {
    if (!state.busy && state.next != null) await _run(append: true);
  }

  Future<void> mutate(
    String path,
    CommunityRecord data, {
    bool replace = false,
  }) => _run(command: () => repository.write(path, data, replace: replace));

  Future<void> inspect(String path) => _run(readDetails: path);

  Future<void> _run({
    Future<CommunityRecord> Function()? command,
    String? readDetails,
    bool append = false,
  }) async {
    if (state.busy || isClosed) return;
    final old = state;
    emit((
      busy: true,
      rows: old.details['entitled'] == true ? [] : old.rows,
      details: {...old.details}..remove('importerProfile'),
      next: old.next,
      error: null,
      saved: false,
    ));
    var saved = false;
    try {
      if (command != null) {
        await command();
        saved = true;
      }
      var data = <String, Object?>{};
      List<CommunityRecord> rows = old.rows;
      var next = old.next;
      if (readDetails != null) {
        data = await repository.read(readDetails);
      } else {
        final result = screen == 'posts'
            ? await repository.posts({
                ..._filters,
                if (append && old.next != null) 'after': old.next!,
              })
            : await repository.read(
                screen.contains('/comments') && append && old.next != null
                    ? '$screen${screen.contains('?') ? '&' : '?'}after=${Uri.encodeQueryComponent(old.next!)}'
                    : _messageBefore == null
                    ? screen
                    : '$screen?before=$_messageBefore',
              );
        final values = result['data'];
        if (values is List) {
          if (result['paywall'] case final Map<String, Object?> paywall) {
            data = paywall;
          } else if (result['attachmentsAllowed'] == true) {
            data = {'attachmentsAllowed': true};
          }
          final received = values.cast<CommunityRecord>();
          final unique = <Object?, CommunityRecord>{
            for (final row in [
              ...(append && !screen.contains('/comments')
                  ? old.rows
                  : <CommunityRecord>[]),
              ...received,
            ])
              row['id']: row,
          };
          rows = unique.values.toList();
        } else {
          data = result;
          rows = [];
        }
        next = result['nextCursor'] as String?;
      }
      if (!isClosed) {
        _expiry?.cancel();
        if (screen == 'posts') {
          rows = _openPosts(rows);
          _schedulePostExpiry(rows);
        }
        final profile = data['importerProfile'] as Map<String, Object?>?;
        final dates = [
          data['entitledUntil'],
          profile?['expiresAt'],
        ].whereType<String>().map(DateTime.tryParse).nonNulls.toList()..sort();
        if (dates.isNotEmpty) {
          final remaining = dates.first.difference(DateTime.now());
          if (remaining <= Duration.zero) {
            rows = [];
            data = {};
            next = null;
          } else {
            _expiry = Timer(remaining, () {
              if (isClosed) return;
              emit((
                busy: state.busy,
                rows: [],
                details: {},
                next: null,
                error: null,
                saved: false,
              ));
              unawaited(load());
            });
          }
        }
        emit((
          busy: false,
          rows: rows,
          details: data,
          next: next,
          error: null,
          saved: saved,
        ));
      }
    } catch (error) {
      if (!isClosed) {
        final code = error is AuthFailure ? error.code : 'UNAVAILABLE';
        if (code == 'MESSAGE_CURSOR_UNAVAILABLE') _messageBefore = null;
        emit((
          busy: false,
          rows: screen == 'posts' && (append || command != null)
              ? _openPosts(old.rows)
              : [],
          details: {},
          next: screen.endsWith('/messages') ? null : old.next,
          error: code,
          saved: saved,
        ));
      }
    }
  }
}
