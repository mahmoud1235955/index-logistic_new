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
       ));
  final CommunityRepository repository;
  final String screen;
  Map<String, String> _filters;

  Map<String, String> get filters => Map.unmodifiable(_filters);

  Future<void> load() => _run();
  Future<void> filter(Map<String, String> values) async {
    if (state.busy) return;
    _filters = Map.of(values);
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
      rows: old.rows,
      details: old.details,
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
            : await repository.read(screen);
        final values = result['data'];
        if (values is List) {
          final received = values.cast<CommunityRecord>();
          final unique = <Object?, CommunityRecord>{
            for (final row in [
              ...(append ? old.rows : <CommunityRecord>[]),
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
        emit((
          busy: false,
          rows: screen == 'posts' ? old.rows : [],
          details: {},
          next: old.next,
          error: error is AuthFailure ? error.code : 'UNAVAILABLE',
          saved: saved,
        ));
      }
    }
  }
}
