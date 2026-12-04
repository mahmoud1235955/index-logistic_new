import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../access/domain/auth_repository.dart';
import '../domain/commercial_repository.dart';

typedef CommercialState = ({CommercialRecord data, bool busy, String? error});

class CommercialCubit extends Cubit<CommercialState> {
  CommercialCubit(this.repository, this.path, {bool refresh = false})
    : super((data: {}, busy: false, error: null)) {
    if (refresh) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) => load());
    }
    if (repository case final NotificationUpdates updates
        when path == 'notifications') {
      _updates = updates.unreadUpdates().listen((unread) {
        if (unread != state.data['unread']) unawaited(load());
      }, onError: (Object _) {});
    }
  }

  final CommercialRepository repository;
  final String path;
  Timer? _timer;
  StreamSubscription<int>? _updates;

  Future<void> load() => _run();

  Future<CommercialRecord?> change(
    String method,
    String target,
    CommercialRecord data,
  ) => _run(() => repository.write(method, target, data));

  Future<CommercialRecord?> _run([
    Future<CommercialRecord> Function()? change,
  ]) async {
    if (isClosed || state.busy) return null;
    emit((data: state.data, busy: true, error: null));
    try {
      final result = await change?.call();
      final data = await repository.read(path);
      if (!isClosed) emit((data: data, busy: false, error: null));
      return result;
    } catch (error) {
      if (!isClosed) {
        emit((
          data: {},
          busy: false,
          error: error is AuthFailure ? error.code : 'UNAVAILABLE',
        ));
      }
      return null;
    }
  }

  @override
  Future<void> close() async {
    _timer?.cancel();
    final cancelled = _updates?.cancel();
    await super.close();
    await cancelled;
  }
}
