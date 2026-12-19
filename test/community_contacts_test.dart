import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/community/data/http_community_repository.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/community/presentation/community_screen.dart';

class _ContactApi {
  String status = 'pending';
  int revision = 1;
  final blocks = <String?>{};
  final messages = <({String sender, String text})>[];

  http.Response serve(http.Request request) {
    final path = request.url.path;
    http.Response json(Object data, [int status = 200]) =>
        http.Response(jsonEncode(data), status);
    if (path == '/api/v1/auth/login') {
      final sender =
          (jsonDecode(request.body) as Map)['email'] == 'sender@example.test';
      return json({
        'accessToken': sender ? 'test-sender' : 'test-recipient',
        'refreshToken': 'fixture',
      });
    }
    final auth = request.headers['Authorization'];
    expect(auth, anyOf('Bearer test-sender', 'Bearer test-recipient'));
    final sender = auth == 'Bearer test-sender';
    if (path == '/api/v1/me') {
      return json({
        'name': 'Tester',
        'email': sender ? 'sender@example.test' : 'recipient@example.test',
      });
    }
    if (path == '/api/v1/community/contacts') {
      return json({
        'data': [
          if (status != 'closed')
            {
              'id': 'contact',
              'state': status,
              'direction': sender ? 'outgoing' : 'incoming',
              'epoch': revision,
              'name': sender ? 'Recipient fixture' : 'Sender fixture',
              'createdAt': '2026-12-18T10:00:00.000Z',
            },
        ],
      });
    }
    if (path.endsWith('/block')) {
      blocks.add(auth);
      status = 'closed';
      return http.Response('', 204);
    }
    if (path == '/api/v1/community/blocked-accounts') {
      return json({
        'data': [
          if (blocks.contains(auth)) {'id': 'contact'},
        ],
      });
    }
    if (path == '/api/v1/community/blocked-accounts/contact/unblock') {
      expect(request.method, 'POST');
      expect(blocks.remove(auth), isTrue);
      return http.Response('', 204);
    }
    if (path.endsWith('/cancel') || path.endsWith('/response')) {
      final body = jsonDecode(request.body) as Map;
      expect(body['epoch'], revision);
      expect(status, 'pending');
      expect(sender, path.endsWith('/cancel'));
      status = sender
          ? 'closed'
          : body['accept'] == true
          ? 'accepted'
          : 'declined';
      return json({'id': 'contact', 'state': status});
    }
    expect(path, '/api/v1/community/contacts/contact/messages');
    expect(status, 'accepted');
    if (request.method == 'POST') {
      messages.add((
        sender: auth!,
        text: (jsonDecode(request.body) as Map)['text'] as String,
      ));
      return json({'id': 'message-${messages.length}'}, 201);
    }
    return json({
      'data': [
        for (final message in messages)
          {
            'id': message.text,
            'text': message.text,
            'mine': message.sender == auth,
            'createdAt': '2026-12-18T10:00:00.000Z',
          },
      ],
    });
  }
}

void main() {
  testWidgets(
    'two authenticated views show role-specific actions and refresh into messaging',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1200);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _ContactApi();
      final client = MockClient((request) async => api.serve(request));
      addTearDown(client.close);
      Future<HttpAuthRepository> signIn(String name) async {
        final auth = HttpAuthRepository(
          Uri.parse('http://localhost/api/v1/'),
          client,
        );
        await auth.signIn('$name@example.test', 'fixture-password');
        return auth;
      }

      final sender = await signIn('sender');
      final recipient = await signIn('recipient');
      Future<void> show(
        HttpAuthRepository auth, {
        bool arabic = false,
        String screen = 'contacts',
      }) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          RepositoryProvider<CommunityRepository>.value(
            value: HttpCommunityRepository(auth),
            child: MaterialApp(
              home: Directionality(
                textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
                child: CommunityScreen(
                  copy: AppCopy(
                    arabic ? AppLanguage.arabic : AppLanguage.english,
                  ),
                  screen: screen,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await show(sender);
      expect(find.text('Outgoing requests'), findsOneWidget);
      expect(find.text('Recipient fixture'), findsOneWidget);
      expect(find.byType(CircleAvatar), findsOneWidget);
      expect(find.text('Accept'), findsNothing);
      expect(find.text('Block'), findsOneWidget);
      await tap('Cancel request');
      await tap('Confirm');
      expect(api.status, 'closed');
      expect(find.text('Open messages'), findsNothing);

      api.status = 'pending';
      api.revision++;
      await show(recipient, arabic: true);
      final incoming = find.text('الطلبات الواردة');
      expect(incoming, findsOneWidget);
      expect(Directionality.of(tester.element(incoming)), TextDirection.rtl);
      expect(find.text('إلغاء الطلب'), findsNothing);
      expect(find.text('Sender fixture'), findsOneWidget);
      expect(find.text('رفض'), findsOneWidget);
      await tap('قبول');
      expect(api.status, 'accepted');
      await tap('فتح الرسائل');
      await tester.enterText(
        find.byType(TextField).last,
        'Reply from recipient',
      );
      await tap('إرسال رسالة');
      expect(api.messages.single.sender, 'Bearer test-recipient');

      await show(sender);
      expect(find.text('Conversations'), findsOneWidget);
      await tap('Open messages');
      expect(find.text('Reply from recipient'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Reply from sender');
      await tap('Send message');
      expect(api.messages.last.sender, 'Bearer test-sender');

      api.status = 'pending';
      api.revision++;
      await show(sender);
      expect(find.text('Cancel request'), findsOneWidget);
      api.status = 'declined';
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.textContaining('Declined'), findsOneWidget);
      expect(find.text('Cancel request'), findsNothing);
      expect(find.text('Open messages'), findsNothing);

      await tap('Block');
      await tap('Confirm');
      await show(recipient, screen: 'blocked-accounts');
      expect(find.text('No blocked accounts.'), findsOneWidget);
      await show(sender, arabic: true, screen: 'blocked-accounts');
      expect(find.text('عضو في المجتمع'), findsOneWidget);
      await tap('إلغاء الحظر');
      expect(api.blocks, hasLength(1));
      await tap('تأكيد');
      expect(api.blocks, isEmpty);
      expect(find.text('لا توجد حسابات محظورة.'), findsOneWidget);
      await show(sender);
      expect(find.text('Open messages'), findsNothing);
    },
  );
}
