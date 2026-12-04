import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/network/request_id.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../access/domain/auth_repository.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../../monetization/domain/commercial_repository.dart';
import '../../monetization/presentation/billing_screen.dart';
import '../domain/community_repository.dart';
import 'community_cubit.dart';

const _kinds = [
  'offer',
  'purchase',
  'freight',
  'opportunity',
  'insight',
  'question',
  'job',
];

String _directionLabel(AppCopy copy, String direction) => direction == 'import'
    ? copy.local('Import purchase request', 'طلب شراء للاستيراد')
    : copy.local('Export purchase request', 'طلب شراء للتصدير');

String _kindLabel(AppCopy copy, String kind) => switch (kind) {
  'offer' => copy.local('Offer', 'عرض'),
  'purchase' => copy.local('Purchase request', 'طلب شراء'),
  'freight' => copy.local('Freight request', 'طلب شحن'),
  'opportunity' => copy.local('Business opportunity', 'فرصة عمل تجاري'),
  'insight' => copy.local('Professional insight', 'معلومة مهنية'),
  'question' => copy.local('Question', 'سؤال'),
  'job' => copy.local('Job', 'وظيفة'),
  _ => kind,
};

class CommunityScreen extends StatelessWidget {
  const CommunityScreen({
    super.key,
    required this.copy,
    this.screen = 'posts',
    this.initialKind,
    this.initialFilters = const {},
  });
  final AppCopy copy;
  final String screen;
  final String? initialKind;
  final Map<String, String> initialFilters;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CommunityCubit(
      context.read<CommunityRepository>(),
      screen,
      kind: initialKind,
      initialFilters: initialFilters,
    )..load(),
    child: _CommunityView(
      copy: copy,
      screen: screen,
      initialKind: initialKind,
      initialFilters: initialFilters,
    ),
  );
}

class _CommunityView extends StatefulWidget {
  const _CommunityView({
    required this.copy,
    required this.screen,
    this.initialKind,
    required this.initialFilters,
  });
  final AppCopy copy;
  final String screen;
  final String? initialKind;
  final Map<String, String> initialFilters;

  @override
  State<_CommunityView> createState() => _CommunityViewState();
}

class _CommunityViewState extends State<_CommunityView> {
  final _product = TextEditingController(),
      _country = TextEditingController(),
      _sector = TextEditingController(),
      _message = TextEditingController();
  String? _kind;
  String? _pendingMessageText, _pendingMessageId;
  bool? _posting, _contact;
  AppCopy get copy => widget.copy;
  String get screen => widget.screen;

  String _messageId(String text) {
    if (_pendingMessageText == text && _pendingMessageId != null) {
      return _pendingMessageId!;
    }
    _pendingMessageText = text;
    return _pendingMessageId = createRequestId();
  }

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
    _product.text = widget.initialFilters['product'] ?? '';
    _country.text = widget.initialFilters['country'] ?? '';
    _sector.text = widget.initialFilters['sector'] ?? '';
  }

  @override
  void dispose() {
    for (final controller in [_product, _country, _sector, _message]) {
      controller.dispose();
    }
    super.dispose();
  }

  String get _title => switch (screen) {
    'posts' =>
      widget.initialKind == 'job'
          ? copy.local('Jobs', 'الوظائف')
          : copy.local('Community board', 'لوحة المجتمع'),
    'contacts' => copy.local('Contact requests', 'طلبات التواصل'),
    'consent' => copy.local('Community consent', 'الموافقات للمجتمع'),
    'reports' => copy.local('My reports and appeals', 'بلاغاتي وتظلماتي'),
    'my-posts' => copy.local('My community posts', 'منشوراتي'),
    'review/reports' => copy.local('Review reports', 'مراجعة البلاغات'),
    'review/appeals' => copy.local('Review appeals', 'مراجعة التظلمات'),
    'review/retention' => copy.local('Evidence retention', 'الاحتفاظ بالأدلة'),
    _ => copy.local('Conversation', 'المحادثة'),
  };

  String _stateLabel(String state) => switch (state) {
    'pending' => copy.local('Pending', 'قيد الانتظار'),
    'accepted' => copy.local('Accepted', 'مقبول'),
    'declined' => copy.local('Declined', 'مرفوض'),
    'open' => copy.local('Open', 'مفتوح'),
    'dismissed' => copy.local('Dismissed', 'تم رفض البلاغ'),
    'actioned' => copy.local('Content hidden', 'تم إخفاء المحتوى'),
    'appealed' => copy.local('Appeal under review', 'التظلم قيد المراجعة'),
    'upheld' => copy.local('Decision upheld', 'تم تأييد القرار'),
    'overturned' => copy.local('Decision overturned', 'تم إلغاء القرار'),
    _ => copy.unavailable,
  };

  void _open(String target) =>
      openWorkspace(context, CommunityScreen(copy: copy, screen: target));

  Future<void> _requestContact(
    CommunityCubit cubit,
    CommunityRecord row,
  ) async {
    final path = 'posts/${row['id']}/contact';
    if (row['protectedImporter'] != true) {
      await cubit.mutate(path, {});
      return;
    }
    final result = await cubit.repository
        .read('supplier-organizations')
        .catchError((Object _) => <String, Object?>{});
    final organizations = (result['data'] as List? ?? [])
        .cast<CommunityRecord>();
    if (!mounted) return;
    if (organizations.length < 2) {
      await cubit.mutate(path, {});
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(
          copy.local('Choose the supplier organization', 'اختر مؤسسة المورد'),
        ),
        children: [
          for (final org in organizations)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, org['id']),
              child: Text(org['name'] as String),
            ),
        ],
      ),
    );
    if (choice != null) {
      await cubit.mutate(path, {'supplierOrganizationId': choice});
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<CommunityCubit, CommunityState>(
    builder: (context, state) {
      final cubit = context.read<CommunityCubit>();
      final locked = state.details['locked'] == true;
      return WorkspacePage(
        title: _title,
        header: screen == 'posts' || screen == 'contacts'
            ? WorkspaceHeader(
                title: _title,
                icon: screen == 'posts'
                    ? Icons.groups_outlined
                    : Icons.forum_outlined,
              )
            : null,
        children: [
          if (screen == 'posts')
            WorkspaceNotice(
              copy: copy,
              message: copy.local(
                'Local community. Published posts are publicly readable. Keep private contact and personal data out of posts.',
                'مجتمع محلي. المنشورات المنشورة متاحة للعامة. لا تضع بيانات اتصال خاصة أو بيانات شخصية في المنشورات.',
              ),
            ),
          if (state.busy) const LinearProgressIndicator(),
          if (state.error != null)
            Text(switch (state.error) {
              'COMMUNITY_LOCAL_ONLY' => copy.local(
                'Community services are unavailable in this environment.',
                'خدمات المجتمع غير متاحة في هذه البيئة.',
              ),
              'AUTH_REQUIRED' || 'INVALID_SESSION' => copy.local(
                'Sign in to continue.',
                'سجل الدخول للمتابعة.',
              ),
              'COMMUNITY_CONSENT_REQUIRED' => copy.local(
                'The required consent is missing.',
                'الموافقة المطلوبة غير متاحة.',
              ),
              'CONTACT_UNAVAILABLE' || 'CONTACT_NOT_ACCEPTED' => copy.local(
                'This conversation is unavailable.',
                'هذه المحادثة غير متاحة.',
              ),
              'COMMUNITY_REVIEW_REQUIRED' ||
              'INDEPENDENT_REVIEW_REQUIRED' => copy.local(
                'An independent authorized reviewer is required.',
                'يلزم مراجع مستقل ومخوّل.',
              ),
              _ => copy.local(
                'The request could not be completed.',
                'تعذر إكمال الطلب.',
              ),
            }),
          if (state.saved)
            Text(
              copy.local(
                'Action recorded by the server.',
                'تم تسجيل الإجراء على الخادم.',
              ),
            ),
          TextButton(
            onPressed: state.busy ? null : cubit.load,
            child: Text(copy.local('Refresh', 'تحديث')),
          ),
          if (screen == 'posts' && state.error != 'COMMUNITY_LOCAL_ONLY')
            ..._board(cubit, state),
          if (screen == 'consent' && state.details['version'] is String) ...[
            CheckboxListTile(
              value: _posting ?? state.details['posting'] == true,
              onChanged: state.busy
                  ? null
                  : (v) => setState(() => _posting = v),
              title: Text(
                copy.local('Allow my public posts', 'السماح بمنشوراتي العامة'),
              ),
            ),
            CheckboxListTile(
              value: _contact ?? state.details['contact'] == true,
              onChanged: state.busy
                  ? null
                  : (v) => setState(() => _contact = v),
              title: Text(
                copy.local(
                  'Allow contact requests and private messages',
                  'السماح بطلبات التواصل والرسائل الخاصة',
                ),
              ),
            ),
            FilledButton(
              onPressed: state.busy
                  ? null
                  : () => cubit.mutate('consent', {
                      'version': state.details['version'],
                      'posting': _posting ?? state.details['posting'],
                      'contact': _contact ?? state.details['contact'],
                    }, replace: true),
              child: Text(copy.local('Save consent', 'حفظ الموافقات')),
            ),
          ],
          if (screen.endsWith('/messages') && !locked)
            Wrap(
              spacing: 8,
              children: [
                if (state.next != null)
                  TextButton(
                    onPressed: state.busy
                        ? null
                        : () => cubit.viewMessages(state.next),
                    child: Text(copy.local('Older messages', 'الرسائل الأقدم')),
                  ),
                if (cubit.viewingOlderMessages)
                  TextButton(
                    onPressed: state.busy
                        ? null
                        : () => cubit.viewMessages(null),
                    child: Text(copy.local('Latest messages', 'أحدث الرسائل')),
                  ),
              ],
            ),
          if (state.details['importerProfile']
              case final CommercialRecord profile)
            ContentPanel(
              title: copy.local(
                'Authorized importer details',
                'بيانات المستورد المصرح بها',
              ),
              children: [
                if (profile[copy.isArabic ? 'nameAr' : 'nameEn']
                    case final String name)
                  Text(name),
                for (final key in ['contactEmail', 'contactPhone', 'website'])
                  if (profile[key] case final String value)
                    SelectableText(value),
              ],
            ),
          if (screen != 'consent' &&
              !locked &&
              state.rows.isEmpty &&
              !state.busy &&
              state.error == null)
            Text(
              copy.local(
                'No records in this view.',
                'لا توجد سجلات في هذا العرض.',
              ),
            ),
          for (final row in state.rows)
            if (screen == 'posts' || screen == 'my-posts')
              _post(cubit, state, row)
            else if (screen == 'contacts')
              _contactCard(cubit, state, row)
            else if (screen.endsWith('/messages'))
              _messageCard(cubit, state, row)
            else
              _reportCard(cubit, state, row),
          if (locked) ...[
            WorkspaceNotice(
              copy: copy,
              message: copy.local(
                'Conversation locked. A supplier subscription restores eligible messages.',
                'المحادثة مقفلة. يتيح اشتراك المورد قراءة الرسائل المصرح بها.',
              ),
            ),
            if (context.read<CommercialRepository?>() != null &&
                state.details['plan'] != null)
              FilledButton(
                onPressed: () =>
                    openWorkspace(context, BillingScreen(copy: copy)),
                child: Text(
                  copy.local(
                    'Subscribe · ${billingAmount(state.details['plan'] as CommercialRecord)} per month',
                    'اشترك · ${billingAmount(state.details['plan'] as CommercialRecord)} شهريًا',
                  ),
                ),
              ),
          ] else if (state.details['entitled'] == false)
            if (state.details['freeRepliesRemaining'] case final int remaining)
              Text(
                copy.local(
                  'Free importer replies remaining: $remaining',
                  'ردود المستورد المجانية المتبقية: $remaining',
                ),
              ),
          if (screen.endsWith('/messages') &&
              state.error == null &&
              !locked) ...[
            TextField(
              controller: _message,
              maxLength: 1500,
              minLines: 1,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: copy.local('Private message', 'رسالة خاصة'),
              ),
            ),
            FilledButton(
              onPressed: state.busy
                  ? null
                  : () async {
                      final value = _message.text.trim();
                      if (value.isEmpty) return;
                      await cubit.mutate(screen, {
                        'text': value,
                        'clientMessageId': _messageId(value),
                      });
                      if (mounted && cubit.state.saved) {
                        _message.clear();
                        _pendingMessageId = null;
                      }
                    },
              child: Text(copy.local('Send message', 'إرسال رسالة')),
            ),
          ],
        ],
      );
    },
  );

  Iterable<Widget> _board(CommunityCubit cubit, CommunityState state) sync* {
    yield Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        TextButton(
          onPressed: () => _open('consent'),
          child: Text(copy.local('Consent', 'الموافقات')),
        ),
        TextButton(
          onPressed: () => _open('my-posts'),
          child: Text(copy.local('My posts', 'منشوراتي')),
        ),
        TextButton(
          onPressed: () => _open('contacts'),
          child: Text(copy.local('Contact requests', 'طلبات التواصل')),
        ),
        TextButton(
          onPressed: () => _open('reports'),
          child: Text(copy.local('Reports and appeals', 'البلاغات والتظلمات')),
        ),
      ],
    );
    yield AdaptiveGrid(
      children: [
        if (widget.initialKind == null)
          WorkspaceSelect(
            title: copy.local('Record type', 'نوع السجل'),
            options: _kinds,
            selected: _kind,
            copy: copy,
            canClear: true,
            label: (value) => _kindLabel(copy, value),
            onChanged: (value) => setState(() => _kind = value),
          ),
        TextField(
          controller: _product,
          maxLength: 120,
          decoration: InputDecoration(
            labelText: copy.local('Product', 'المنتج'),
            counterText: '',
          ),
        ),
        TextField(
          controller: _country,
          maxLength: 2,
          decoration: InputDecoration(
            labelText: copy.local('Country code', 'رمز الدولة'),
            counterText: '',
          ),
        ),
        TextField(
          controller: _sector,
          maxLength: 6,
          decoration: InputDecoration(
            labelText: copy.local('Sector code', 'رمز القطاع'),
            counterText: '',
          ),
        ),
      ],
    );
    yield Wrap(
      spacing: 8,
      children: [
        OutlinedButton(
          onPressed: state.busy
              ? null
              : () => cubit.filter({
                  'kind': ?_kind,
                  if (_product.text.trim().isNotEmpty)
                    'product': _product.text.trim(),
                  if (_country.text.trim().isNotEmpty)
                    'country': _country.text.trim().toUpperCase(),
                  if (_sector.text.trim().isNotEmpty)
                    'sector': _sector.text.trim().toUpperCase(),
                  if (widget.initialFilters['post'] case final String post)
                    'post': post,
                }),
          child: Text(copy.local('Find matches', 'البحث عن مطابقات')),
        ),
        OutlinedButton(
          onPressed: state.busy ? null : () => _compose(cubit),
          child: Text(copy.local('Create public post', 'إنشاء منشور عام')),
        ),
        if (state.next != null)
          TextButton(
            onPressed: state.busy ? null : cubit.more,
            child: Text(copy.local('Load more', 'تحميل المزيد')),
          ),
      ],
    );
  }

  Widget _post(
    CommunityCubit cubit,
    CommunityState state,
    CommunityRecord row,
  ) => ContentPanel(
    title:
        row['title'] as String? ??
        copy.local('Protected importer', 'مستورد محمي'),
    children: [
      Text(_kindLabel(copy, row['kind'] as String)),
      if (row['tradeDirection'] case final String direction)
        Text(_directionLabel(copy, direction)),
      if (row['description'] case final String description) Text(description),
      if (row['protectedImporter'] == true)
        ExcludeSemantics(
          child: Row(
            children: [
              const Icon(Icons.lock_outline),
              const SizedBox(width: 12),
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const SizedBox(width: 92, height: 12),
                ),
              ),
            ],
          ),
        ),
      for (final key in ['product', 'countryCode', 'sectorId', 'workMode'])
        if (row[key] is String) Text(row[key] as String),
      if (row['quantity'] != null) Text('${row['quantity']} ${row['unit']}'),
      if (screen == 'posts' && row['tradeDirection'] != null)
        TextButton(
          onPressed: () => openWorkspace(
            context,
            CommunityScreen(
              copy: copy,
              initialKind: 'offer',
              initialFilters: {
                'product': row['product'] as String,
                'country': row['countryCode'] as String,
              },
            ),
          ),
          child: Text(
            copy.local('Find matching offers', 'ابحث عن عروض مطابقة'),
          ),
        ),
      if (row['expiresAt'] is String)
        Text(
          "${copy.local('Closes', 'ينتهي')} ${(row['expiresAt'] as String).split('T').first}",
        ),
      if ((row['matchedBy'] as List?)?.isNotEmpty == true)
        Text(
          copy.local('Matched by ', 'تطابق حسب ') +
              (row['matchedBy'] as List)
                  .map(
                    (field) => switch (field) {
                      'country' => copy.local('country', 'الدولة'),
                      'sector' => copy.local('sector', 'القطاع'),
                      _ => copy.local('product', 'المنتج'),
                    },
                  )
                  .join(' · '),
        ),
      if (!state.busy && screen == 'posts')
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => _requestContact(cubit, row),
              child: Text(copy.local('Request contact', 'طلب تواصل')),
            ),
            TextButton(
              onPressed: () => _report(cubit, 'post', row['id'] as String),
              child: Text(copy.local('Report', 'إبلاغ')),
            ),
          ],
        ),
      if (!state.busy && screen == 'my-posts')
        TextButton(
          onPressed: () => _confirm(
            copy.local('Withdraw post?', 'سحب المنشور؟'),
            () => cubit.mutate('posts/${row['id']}/withdraw', {}),
          ),
          child: Text(copy.local('Withdraw', 'سحب')),
        ),
    ],
  );

  Widget _contactCard(
    CommunityCubit cubit,
    CommunityState state,
    CommunityRecord row,
  ) => ContentPanel(
    title:
        row['name'] as String? ??
        (row['incoming'] == true
            ? copy.local('Incoming request', 'طلب وارد')
            : copy.local('Outgoing request', 'طلب صادر')),
    children: [
      Text(_stateLabel(row['state'] as String)),
      if (row['createdAt'] is String)
        Text((row['createdAt'] as String).split('T').first),
      if (!state.busy)
        Wrap(
          spacing: 8,
          children: [
            if (row['state'] == 'pending' && row['incoming'] == true)
              for (final accept in [true, false])
                TextButton(
                  onPressed: () => cubit.mutate(
                    'contacts/${row['id']}/response',
                    {'accept': accept},
                  ),
                  child: Text(
                    accept
                        ? copy.local('Accept', 'قبول')
                        : copy.local('Decline', 'رفض'),
                  ),
                ),
            if (row['state'] == 'accepted')
              TextButton(
                onPressed: () => _open('contacts/${row['id']}/messages'),
                child: Text(copy.local('Open messages', 'فتح الرسائل')),
              ),
            TextButton(
              onPressed: () => _confirm(
                copy.local('Block contact?', 'حظر جهة التواصل؟'),
                () => cubit.mutate('contacts/${row['id']}/block', {}),
              ),
              child: Text(copy.local('Block', 'حظر')),
            ),
          ],
        ),
    ],
  );

  Widget _messageCard(
    CommunityCubit cubit,
    CommunityState state,
    CommunityRecord row,
  ) => ContentPanel(
    highlight: row['mine'] == true,
    title: row['mine'] == true
        ? copy.local('You', 'أنت')
        : copy.local('Other member', 'العضو الآخر'),
    children: [
      Text(row['text'] as String),
      if (!state.busy && row['mine'] != true)
        TextButton(
          onPressed: () => _report(cubit, 'message', row['id'] as String),
          child: Text(copy.local('Report message', 'إبلاغ عن الرسالة')),
        ),
    ],
  );

  Widget _reportCard(
    CommunityCubit cubit,
    CommunityState state,
    CommunityRecord row,
  ) => ContentPanel(
    title: row['targetType'] == 'message'
        ? copy.local('Message report', 'بلاغ عن رسالة')
        : copy.local('Post report', 'بلاغ عن منشور'),
    children: [
      Text(_stateLabel(row['state'] as String)),
      Text(_reason(row['reason'] as String)),
      if (row['createdAt'] is String)
        Text((row['createdAt'] as String).split('T').first),
      if (!state.busy && screen == 'reports' && row['canAppeal'] == true)
        TextButton(
          onPressed: () => _confirm(
            copy.local('Submit appeal?', 'إرسال التظلم؟'),
            () => cubit.mutate('reports/${row['id']}/appeal', {}),
          ),
          child: Text(copy.local('Appeal', 'تظلم')),
        ),
      if (screen == 'review/retention') ...[
        if (row['snapshotRetainUntil'] case final String date)
          Text(date.split('T').first),
        if (!state.busy)
          Wrap(
            spacing: 8,
            children: [
              for (final (action, label) in [
                if (row['snapshotLegalHold'] == true)
                  (
                    'release',
                    copy.local('Release legal hold', 'رفع التعليق القانوني'),
                  )
                else
                  ('hold', copy.local('Place legal hold', 'فرض تعليق قانوني')),
                (
                  'purge',
                  copy.local('Purge expired evidence', 'حذف الأدلة المنتهية'),
                ),
              ])
                TextButton(
                  onPressed: () => _confirm(
                    label,
                    () => cubit.mutate(
                      'review/${row['id']}/retention/$action',
                      {},
                    ),
                  ),
                  child: Text(label),
                ),
            ],
          ),
      ],
      if (!state.busy &&
          screen.startsWith('review/') &&
          screen != 'review/retention')
        TextButton(
          onPressed: () => cubit.inspect('$screen/${row['id']}'),
          child: Text(
            copy.local('Open protected evidence', 'فتح الأدلة المحمية'),
          ),
        ),
      if (state.details['id'] == row['id'] &&
          state.details['snapshot'] is Map) ...[
        for (final key in ['title', 'description', 'text'])
          if ((state.details['snapshot'] as Map)[key] is String)
            SelectableText((state.details['snapshot'] as Map)[key] as String),
        if (!state.busy)
          Wrap(
            spacing: 8,
            children: [
              for (final action
                  in screen == 'review/appeals'
                      ? ['uphold', 'overturn']
                      : ['hide', 'dismiss'])
                TextButton(
                  onPressed: () => _confirm(
                    _decisionLabel(action),
                    () => cubit.mutate('review/${row['id']}/decision', {
                      'action': action,
                    }),
                  ),
                  child: Text(_decisionLabel(action)),
                ),
            ],
          ),
      ],
    ],
  );

  String _decisionLabel(String value) => switch (value) {
    'hide' => copy.local('Hide content', 'إخفاء المحتوى'),
    'dismiss' => copy.local('Dismiss report', 'رفض البلاغ'),
    'uphold' => copy.local('Uphold decision', 'تأييد القرار'),
    _ => copy.local('Overturn decision', 'إلغاء القرار'),
  };

  String _reason(String value) => switch (value) {
    'spam' => copy.local('Spam', 'محتوى مزعج'),
    'impersonation' => copy.local('Impersonation', 'انتحال الهوية'),
    'harassment' => copy.local('Harassment', 'مضايقة'),
    'privacy' => copy.local('Privacy', 'الخصوصية'),
    _ => copy.local('Other', 'أخرى'),
  };

  Future<void> _report(CommunityCubit cubit, String type, String id) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(copy.local('Report reason', 'سبب البلاغ')),
        children: [
          for (final reason in [
            'spam',
            'impersonation',
            'harassment',
            'privacy',
            'other',
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, reason),
              child: Text(_reason(reason)),
            ),
        ],
      ),
    );
    if (mounted && reason != null) {
      await cubit.mutate('reports', {
        'targetType': type,
        'targetId': id,
        'reason': reason,
      });
    }
  }

  Future<void> _confirm(String title, Future<void> Function() action) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(copy.local('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.local('Confirm', 'تأكيد')),
          ),
        ],
      ),
    );
    if (mounted && result == true) await action();
  }

  Future<void> _compose(CommunityCubit cubit) async {
    try {
      final result = await cubit.repository.read('organizations');
      if (!mounted) return;
      final payload = await showDialog<CommunityRecord>(
        context: context,
        builder: (_) => _PostForm(
          copy: copy,
          organizations: (result['data'] as List).cast<CommunityRecord>(),
          initialKind: widget.initialKind,
        ),
      );
      if (mounted && payload != null) await cubit.mutate('posts', payload);
    } catch (error) {
      if (!mounted) return;
      final message = error is AuthFailure && error.code == 'AUTH_REQUIRED'
          ? copy.local('Sign in to post.', 'سجل الدخول للنشر.')
          : copy.local(
              'Organizations could not be loaded.',
              'تعذر تحميل المؤسسات.',
            );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

class _PostForm extends StatefulWidget {
  const _PostForm({
    required this.copy,
    required this.organizations,
    this.initialKind,
  });
  final AppCopy copy;
  final List<CommunityRecord> organizations;
  final String? initialKind;

  @override
  State<_PostForm> createState() => _PostFormState();
}

class _PostFormState extends State<_PostForm> {
  final _form = GlobalKey<FormState>();
  final _fields = {
    for (final key in [
      'title',
      'description',
      'product',
      'countryCode',
      'sectorId',
      'quantity',
      'unit',
      'days',
    ])
      key: TextEditingController(),
  };
  late String _kind = widget.initialKind ?? 'opportunity';
  String _workMode = 'onsite';
  String _direction = 'import';
  String? _organization;
  AppCopy get copy => widget.copy;

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget _field(String key, String label, int max, {bool required = false}) =>
      TextFormField(
        controller: _fields[key],
        maxLength: max,
        maxLines: key == 'description' ? 4 : 1,
        decoration: InputDecoration(labelText: label, counterText: ''),
        validator: (input) {
          final value = input?.trim() ?? '';
          if (required && value.isEmpty) return copy.local('Required', 'مطلوب');
          if (key == 'days') {
            final days = int.tryParse(value);
            if (days == null || days < 1 || days > 365) {
              return copy.local(
                'Use 1 to 365 days',
                'استخدم من 1 إلى 365 يوماً',
              );
            }
          }
          return null;
        },
      );

  bool get _needsExpiry => const [
    'offer',
    'purchase',
    'freight',
    'opportunity',
    'job',
  ].contains(_kind);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(copy.local('Create public post', 'إنشاء منشور عام')),
    content: SingleChildScrollView(
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.organizations.isEmpty)
              Text(
                copy.local(
                  'An organization owner or admin is required to post.',
                  'يلزم أن تكون مالكاً أو مديراً للمؤسسة للنشر.',
                ),
              )
            else ...[
              WorkspaceSelect(
                title: copy.local('Organization', 'المؤسسة'),
                options: widget.organizations.map((row) => row['id'] as String),
                selected: _organization,
                copy: copy,
                label: (id) =>
                    widget.organizations.firstWhere(
                          (row) => row['id'] == id,
                        )['name']
                        as String,
                onChanged: (id) => setState(() => _organization = id),
              ),
              if (widget.initialKind == null)
                WorkspaceSelect(
                  title: copy.local('Record type', 'نوع السجل'),
                  options: _kinds,
                  selected: _kind,
                  copy: copy,
                  label: (value) => _kindLabel(copy, value),
                  onChanged: (value) {
                    if (value != null) setState(() => _kind = value);
                  },
                ),
              _field(
                'title',
                copy.local('Title', 'العنوان'),
                120,
                required: true,
              ),
              _field(
                'description',
                copy.local('Public description', 'الوصف العام'),
                1500,
                required: true,
              ),
              if (_kind == 'purchase')
                WorkspaceSelect(
                  title: copy.local('Trade direction', 'اتجاه التجارة'),
                  options: const ['import', 'export'],
                  selected: _direction,
                  copy: copy,
                  label: (value) => _directionLabel(copy, value),
                  onChanged: (value) {
                    if (value != null) setState(() => _direction = value);
                  },
                ),
              _field(
                'product',
                copy.local('Product', 'المنتج'),
                120,
                required: _kind == 'purchase',
              ),
              _field(
                'countryCode',
                copy.local('Country code', 'رمز الدولة'),
                2,
                required: _kind == 'purchase',
              ),
              _field('sectorId', copy.local('Sector code', 'رمز القطاع'), 6),
              _field(
                'quantity',
                copy.local('Quantity', 'الكمية'),
                16,
                required: _kind == 'purchase',
              ),
              _field(
                'unit',
                copy.local('Unit', 'الوحدة'),
                25,
                required: _kind == 'purchase',
              ),
              if (_kind == 'job')
                WorkspaceSelect(
                  title: copy.local('Work mode', 'نمط العمل'),
                  options: const ['onsite', 'remote', 'hybrid'],
                  selected: _workMode,
                  copy: copy,
                  label: (value) => switch (value) {
                    'remote' => copy.local('Remote', 'عن بُعد'),
                    'hybrid' => copy.local('Hybrid', 'هجين'),
                    _ => copy.local('On-site', 'حضوري'),
                  },
                  onChanged: (value) {
                    if (value != null) setState(() => _workMode = value);
                  },
                ),
              if (_needsExpiry)
                _field(
                  'days',
                  copy.local('Days until expiry', 'عدد الأيام حتى الانتهاء'),
                  3,
                  required: true,
                ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(copy.local('Cancel', 'إلغاء')),
      ),
      FilledButton(
        onPressed: _organization == null
            ? null
            : () {
                if (!(_form.currentState?.validate() ?? false)) return;
                Navigator.pop(context, <String, Object?>{
                  'organizationId': _organization,
                  'kind': _kind,
                  if (_kind == 'purchase') 'tradeDirection': _direction,
                  for (final entry in _fields.entries)
                    if (entry.key != 'days' &&
                        entry.value.text.trim().isNotEmpty)
                      entry.key: ['countryCode', 'sectorId'].contains(entry.key)
                          ? entry.value.text.trim().toUpperCase()
                          : entry.value.text.trim(),
                  if (_kind == 'job') 'workMode': _workMode,
                  if (_needsExpiry)
                    'expiresAt': DateTime.now()
                        .toUtc()
                        .add(
                          Duration(
                            days: int.parse(_fields['days']!.text.trim()),
                          ),
                        )
                        .toIso8601String(),
                });
              },
        child: Text(copy.local('Publish', 'نشر')),
      ),
    ],
  );
}
