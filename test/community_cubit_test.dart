import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/features/access/domain/auth_repository.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/community/presentation/community_cubit.dart';

class _Repository implements CommunityRepository {
  bool blocked = false;
  bool failPosts = false;
  bool includeExpired = false;
  bool expiredCursor = false;

  @override
  Future<CommunityRecord> posts(Map<String, String> filters) async {
    if (failPosts) throw const AuthFailure('COMMUNITY_UNAVAILABLE');
    return {
      'data': [
        {'id': 'post', 'kind': filters['kind']},
        if (includeExpired)
          {'id': 'expired', 'expiresAt': '2000-01-01T00:00:00Z'},
      ],
      'nextCursor': filters.containsKey('after') ? null : 'post',
    };
  }

  @override
  Future<CommunityRecord> read(String path) async {
    if (blocked) throw const AuthFailure('CONTACT_UNAVAILABLE');
    if (expiredCursor && path.contains('?before=')) {
      throw const AuthFailure('MESSAGE_CURSOR_UNAVAILABLE');
    }
    return {
      'data': [
        {'id': 'message', 'text': 'Private fixture'},
      ],
    };
  }

  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) async => {};
}

void main() {
  test(
    'expired thread cursor clears content and retries from the latest page',
    () async {
      final repository = _Repository();
      final cubit = CommunityCubit(repository, 'contacts/thread/messages');
      addTearDown(cubit.close);
      await cubit.load();
      repository.expiredCursor = true;
      await cubit.viewMessages('old');
      expect(cubit.viewingOlderMessages, isFalse);
      expect(cubit.state.rows, isEmpty);
      expect(cubit.state.next, isNull);
      await cubit.load();
      expect(cubit.state.rows.single['text'], 'Private fixture');
    },
  );
  test(
    'expired feed entries and results from a failed filter are cleared',
    () async {
      final repository = _Repository()..includeExpired = true;
      final cubit = CommunityCubit(repository, 'posts');
      addTearDown(cubit.close);
      await cubit.load();
      expect(cubit.state.rows.single['id'], 'post');
      repository.failPosts = true;
      await cubit.filter({'kind': 'offer'});
      expect(cubit.state.error, 'COMMUNITY_UNAVAILABLE');
      expect(cubit.state.rows, isEmpty);
      expect(cubit.state.next, isNull);
      repository.failPosts = false;
      await cubit.load();
      expect(cubit.state.rows.single['kind'], 'offer');
    },
  );
  test('community board applies kind and deduplicates the next page', () async {
    final cubit = CommunityCubit(_Repository(), 'posts', kind: 'job');
    addTearDown(cubit.close);
    await cubit.load();
    expect(cubit.state.rows.single['kind'], 'job');
    await cubit.more();
    expect(cubit.state.rows, hasLength(1));
    expect(cubit.state.next, isNull);
  });

  test('revoked thread access clears previously loaded messages', () async {
    final repository = _Repository();
    final cubit = CommunityCubit(repository, 'contacts/thread/messages');
    addTearDown(cubit.close);
    await cubit.load();
    expect(cubit.state.rows.single['text'], 'Private fixture');
    repository.blocked = true;
    await cubit.load();
    expect(cubit.state.rows, isEmpty);
    expect(cubit.state.details, isEmpty);
    expect(cubit.state.error, 'CONTACT_UNAVAILABLE');
  });
}
