import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/network/request_id.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../access/domain/auth_repository.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../../journeys/presentation/business_account_screen.dart';
import '../../directory/domain/directory_repository.dart';
import '../../directory/presentation/official_website.dart';
import '../../home/domain/home_repository.dart';
import '../../monetization/domain/commercial_repository.dart';
import '../../monetization/presentation/billing_screen.dart';
import '../domain/community_repository.dart';
import 'community_media_screens.dart';
import 'community_cubit.dart';

String _workModeLabel(AppCopy copy, String value) => switch (value) {
  'remote' => copy.local('Remote', 'عن بُعد'),
  'hybrid' => copy.local('Hybrid', 'هجين'),
  _ => copy.local('On-site', 'حضوري'),
};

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
    this.embedded = false,
    this.initialKind,
    this.initialFilters = const {},
  });
  final AppCopy copy;
  final String screen;
  final bool embedded;
  final String? initialKind;
  final Map<String, String> initialFilters;

  @override
  Widget build(BuildContext context) {
    if (!const {
          'posts',
          'my-posts',
          'contacts',
          'blocked-accounts',
          'reports',
          'consent',
        }.contains(screen) &&
        !RegExp(r'^contacts/[A-Za-z0-9_-]+/messages$').hasMatch(screen) &&
        !RegExp(
          r'^posts/[A-Za-z0-9-]+/comments(?:\?parent=[A-Za-z0-9-]+)?$',
        ).hasMatch(screen)) {
      return WorkspacePage(
        title: copy.communityTab,
        embedded: embedded,
        children: [Text(copy.unavailable)],
      );
    }
    return BlocProvider(
      create: (context) => CommunityCubit(
        context.read<CommunityRepository>(),
        screen,
        kind: initialKind,
        initialFilters: initialFilters,
      )..load(),
      child: _CommunityView(
        copy: copy,
        embedded: embedded,
        screen: screen,
        initialKind: initialKind,
        initialFilters: initialFilters,
      ),
    );
  }
}

class _CommunityView extends StatefulWidget {
  const _CommunityView({
    required this.copy,
    required this.screen,
    required this.embedded,
    this.initialKind,
    required this.initialFilters,
  });
  final AppCopy copy;
  final String screen;
  final bool embedded;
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
  String? _jobWorkMode;
  final _savedPosts = <String>{};
  final _mutedPosts = <String>{};
  final _followedSectors = <String>{};
  bool _savedOnly = false, _followedOnly = false;
  String? _pendingMessageText, _pendingMessageId;
  bool? _posting, _contact;
  CommunityRecord? _postAwaitingConsent;
  AppCopy get copy => widget.copy;
  String get screen => widget.screen;
  bool get _comments => screen.contains('/comments');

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
    _jobWorkMode = widget.initialFilters['workMode'];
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
    _ when _comments => copy.local('Public discussion', 'نقاش عام'),
    'posts' =>
      widget.initialKind == 'job'
          ? copy.local('Jobs', 'الوظائف')
          : copy.local('Community board', 'لوحة المجتمع'),
    'contacts' => copy.local('Contact requests', 'طلبات التواصل'),
    'blocked-accounts' => copy.local('Blocked Accounts', 'الحسابات المحظورة'),
    'consent' => copy.local('Community consent', 'الموافقات للمجتمع'),
    'reports' => copy.local('My reports and appeals', 'بلاغاتي وتظلماتي'),
    'my-posts' => copy.local('My community posts', 'منشوراتي'),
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
    final targetIsImporter = row['protectedImporter'] == true;
    final organizationKey = targetIsImporter
        ? 'supplierOrganizationId'
        : 'importerOrganizationId';
    final result = await cubit.repository
        .read(
          targetIsImporter
              ? 'supplier-organizations'
              : 'importer-organizations',
        )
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
          targetIsImporter
              ? copy.local(
                  'Choose the supplier organization',
                  'اختر مؤسسة المورد',
                )
              : copy.local(
                  'Choose the importer organization',
                  'اختر مؤسسة المستورد',
                ),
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
      await cubit.mutate(path, {organizationKey: choice});
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<CommunityCubit, CommunityState>(
    builder: (context, state) {
      final cubit = context.read<CommunityCubit>();
      final locked = state.details['locked'] == true;
      final rows = screen == 'posts'
          ? state.rows
                .where(
                  (row) =>
                      !_mutedPosts.contains(row['id']) &&
                      (!_savedOnly || _savedPosts.contains(row['id'])) &&
                      (!_followedOnly ||
                          _followedSectors.contains(row['sectorId'])),
                )
                .toList()
          : state.rows;
      return WorkspacePage(
        title: _title,
        embedded: widget.embedded,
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
              'INVALID_SESSION' => copy.local(
                'Your session expired. Sign in again.',
                'انتهت صلاحية جلستك. سجّل الدخول مرة أخرى.',
              ),
              'AUTH_REQUIRED' => copy.local(
                'Sign in to continue.',
                'سجل الدخول للمتابعة.',
              ),
              'INVALID_INPUT' when screen == 'posts' => copy.local(
                'Check the post fields, including quantity, unit and expiry, then try again.',
                'تحقق من حقول المنشور، بما فيها الكمية والوحدة وتاريخ الانتهاء، ثم حاول مجددًا.',
              ),
              'UNKNOWN_COUNTRY' => copy.local(
                'Select an available country for this post.',
                'اختر دولة متاحة لهذا المنشور.',
              ),
              'UNKNOWN_SECTOR' => copy.local(
                'Select an available sector for this post.',
                'اختر قطاعًا متاحًا لهذا المنشور.',
              ),
              'ORGANIZATION_NOT_FOUND' when screen == 'posts' => copy.local(
                'Select an organization where you are an owner or admin.',
                'اختر مؤسسة تكون فيها مالكًا أو مديرًا.',
              ),
              'PUBLIC_COMMENT_CONTACT_DETAILS' => copy.local(
                'Remove contact details from this public comment.',
                'احذف بيانات الاتصال من هذا التعليق العام.',
              ),
              'COMMENT_AUTHOR_UNAVAILABLE' ||
              'COMMENT_THREAD_UNAVAILABLE' ||
              'COMMENT_PARENT_UNAVAILABLE' => copy.local(
                'This public discussion is unavailable.',
                'هذا النقاش العام غير متاح.',
              ),
              'COMMUNITY_CONSENT_REQUIRED' => copy.local(
                screen == 'posts'
                    ? 'Accept the public posting terms before publishing.'
                    : 'The required consent is missing.',
                screen == 'posts'
                    ? 'وافق على شروط النشر العام قبل النشر.'
                    : 'الموافقة المطلوبة غير متاحة.',
              ),
              'CONTACT_UNAVAILABLE' || 'CONTACT_NOT_ACCEPTED' => copy.local(
                'This conversation is unavailable.',
                'هذه المحادثة غير متاحة.',
              ),
              'CONTACT_REQUEST_CHANGED' ||
              'RECIPIENT_REQUIRED' ||
              'REQUESTER_REQUIRED' => copy.local(
                'This request has changed. Refresh to see its current status.',
                'تغيّر هذا الطلب. حدّث القائمة لعرض حالته الحالية.',
              ),
              'COMMERCIAL_CONTACT_REQUIRED' ||
              'COMMERCIAL_CONTACT_UNAVAILABLE' => copy.local(
                'An eligible commercial contact is required.',
                'يلزم وجود تواصل تجاري مؤهل.',
              ),
              'FREE_CHAT_CONTACT_DETAILS' => copy.local(
                'Remove contact details to send this message.',
                'احذف بيانات الاتصال لإرسال هذه الرسالة.',
              ),
              'MESSAGE_CURSOR_UNAVAILABLE' => copy.local(
                'This message page expired. Reload the latest messages.',
                'انتهت صلاحية صفحة الرسائل. أعد تحميل أحدث الرسائل.',
              ),
              'SUBSCRIPTION_REQUIRED' => copy.local(
                'Refresh this conversation to check subscription access.',
                'حدّث هذه المحادثة للتحقق من صلاحية الاشتراك.',
              ),
              'COMMUNITY_REVIEW_REQUIRED' ||
              'INDEPENDENT_REVIEW_REQUIRED' => copy.local(
                'An independent authorized reviewer is required.',
                'يلزم مراجع مستقل ومخوّل.',
              ),
              _ when screen == 'blocked-accounts' => copy.local(
                'Blocked accounts could not be updated. Try again.',
                'تعذّر تحديث الحسابات المحظورة. حاول مرة أخرى.',
              ),
              _ => copy.local(
                'The request could not be completed.',
                'تعذر إكمال الطلب.',
              ),
            }),
          if (_postAwaitingConsent case final draft?)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                WorkspaceLink(
                  label: copy.local(
                    'Review posting terms and consent',
                    'راجع شروط النشر والموافقة عليها',
                  ),
                  onTap: () => _open('consent'),
                ),
                FilledButton(
                  onPressed: state.busy ? null : () => _publish(cubit, draft),
                  child: Text(
                    copy.local('Retry publishing', 'أعد محاولة النشر'),
                  ),
                ),
                TextButton(
                  onPressed: state.busy
                      ? null
                      : () => setState(() => _postAwaitingConsent = null),
                  child: Text(copy.local('Discard draft', 'تجاهل المسودة')),
                ),
              ],
            ),
          if (state.saved)
            Text(
              copy.local(
                'Action recorded by the server.',
                'تم تسجيل الإجراء على الخادم.',
              ),
            ),
          TextButton(
            onPressed: state.busy ? null : cubit.load,
            child: Text(
              state.error == null
                  ? copy.local('Refresh', 'تحديث')
                  : copy.local('Try again', 'أعد المحاولة'),
            ),
          ),
          if (screen == 'posts' && state.error != 'COMMUNITY_LOCAL_ONLY')
            ..._board(cubit, state),
          if (screen == 'consent' && state.details['version'] is String) ...[
            Text(copy.local('Community terms', 'شروط المجتمع')),
            Text(
              copy.local(
                'Public posts are visible to visitors. Share accurate information you are authorized to publish. Keep private contact details, protected importer information and confidential business information out of public posts. You can withdraw posting consent, which removes your posts from public view.',
                'المنشورات العامة مرئية للزوار. شارك معلومات دقيقة ومصرّحًا لك بنشرها. لا تضع بيانات اتصال خاصة أو معلومات مستوردين محمية أو معلومات تجارية سرية في المنشورات العامة. يمكنك سحب موافقة النشر، وعندها تُزال منشوراتك من العرض العام.',
              ),
            ),
            Text(
              copy.local(
                'Contact requests and private messages require separate consent. Withdrawing contact consent closes pending and accepted contact requests.',
                'تتطلب طلبات التواصل والرسائل الخاصة موافقة منفصلة. يؤدي سحب موافقة التواصل إلى إغلاق طلبات التواصل المعلّقة والمقبولة.',
              ),
            ),
            CheckboxListTile(
              value: _posting ?? state.details['posting'] == true,
              onChanged: state.busy
                  ? null
                  : (v) => setState(() => _posting = v),
              title: Text(
                copy.local(
                  'I accept the public posting terms and allow my public posts.',
                  'أوافق على شروط النشر العام وأسمح بعرض منشوراتي العامة.',
                ),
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
          if (!locked && state.details['entitled'] == true)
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
                  for (final key in ['contactEmail', 'contactPhone'])
                    if (profile[key] case final String value)
                      SelectableText(value),
                  if (profile['website'] case final String website)
                    VisitWebsiteButton(website: website, copy: copy),
                ],
              ),
          if (screen != 'consent' &&
              !locked &&
              rows.isEmpty &&
              !state.busy &&
              state.error == null)
            Text(
              screen == 'blocked-accounts'
                  ? copy.local('No blocked accounts.', 'لا توجد حسابات محظورة.')
                  : copy.local(
                      'No records in this view.',
                      'لا توجد سجلات في هذا العرض.',
                    ),
            ),
          if (screen == 'contacts')
            ..._contactSections(cubit, state, rows)
          else
            for (final row in rows)
              if (screen == 'posts' || screen == 'my-posts')
                _post(cubit, state, row)
              else if (screen == 'blocked-accounts')
                ContentPanel(
                  title:
                      row['name'] as String? ??
                      copy.local('Community member', 'عضو في المجتمع'),
                  children: [
                    TextButton(
                      onPressed: state.busy
                          ? null
                          : () => _confirm(
                              copy.local(
                                'Unblock this account? Previous contacts will stay closed.',
                                'هل تريد إلغاء حظر هذا الحساب؟ ستظل جهات التواصل السابقة مغلقة.',
                              ),
                              () => cubit.mutate(
                                'blocked-accounts/${row['id']}/unblock',
                                {},
                              ),
                            ),
                      child: Text(copy.local('Unblock', 'إلغاء الحظر')),
                    ),
                  ],
                )
              else if (screen.endsWith('/messages'))
                _messageCard(cubit, state, row)
              else if (_comments)
                _commentCard(cubit, row)
              else
                _reportCard(cubit, state, row),
          if (_comments) ...[
            if (state.next != null)
              WorkspaceLink(
                label: copy.local('Load more', 'تحميل المزيد'),
                onTap: cubit.more,
              ),
            if (context.read<AuthRepository?>()?.profile != null) ...[
              TextField(
                controller: _message,
                maxLength: 1000,
                decoration: InputDecoration(
                  labelText: copy.local('Public comment', 'تعليق عام'),
                ),
              ),
              FilledButton(
                onPressed: state.busy
                    ? null
                    : () async {
                        final body = _message.text.trim();
                        if (body.isEmpty) return;
                        final route = Uri.parse(screen);
                        await cubit.mutate(route.path, {
                          'body': body,
                          'parentId': ?route.queryParameters['parent'],
                        });
                        if (mounted && cubit.state.saved) _message.clear();
                      },
                child: Text(copy.local('Publish comment', 'انشر التعليق')),
              ),
            ] else
              Text(
                copy.local(
                  'Sign in to join the discussion.',
                  'سجّل الدخول للمشاركة في النقاش.',
                ),
              ),
          ],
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
            if (state.details['attachmentsAllowed'] == true)
              _attachments(
                '${screen.substring(0, screen.lastIndexOf('/'))}/attachments',
                isPublic: false,
                upload: true,
              ),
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
        FilterChip(
          label: Text(
            copy.local('Saved this session', 'المحفوظ في هذه الجلسة'),
          ),
          selected: _savedOnly,
          onSelected: (value) => setState(() => _savedOnly = value),
        ),
        FilterChip(
          label: Text(copy.local('Followed sectors', 'القطاعات المتابَعة')),
          selected: _followedOnly,
          onSelected: (value) => setState(() => _followedOnly = value),
        ),
        if (_mutedPosts.isNotEmpty)
          TextButton(
            onPressed: () => setState(_mutedPosts.clear),
            child: Text(
              copy.local('Restore hidden posts', 'استعد المنشورات المخفية'),
            ),
          ),
      ],
    );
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
        if (_kind == 'job')
          WorkspaceSelect(
            title: copy.local('Work mode', 'نمط العمل'),
            options: const ['onsite', 'remote', 'hybrid'],
            selected: _jobWorkMode,
            copy: copy,
            canClear: true,
            label: (value) => _workModeLabel(copy, value),
            onChanged: (value) => setState(() => _jobWorkMode = value),
          )
        else
          TextField(
            controller: _product,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: copy.local('Product', 'المنتج'),
              counterText: '',
            ),
          ),
        _CommunityScope(copy: copy, controller: _country, country: true),
        _CommunityScope(copy: copy, controller: _sector, country: false),
      ],
    );
    yield Wrap(
      spacing: 8,
      children: [
        OutlinedButton(
          onPressed: state.busy
              ? null
              : () => cubit.filter({
                  if (widget.initialFilters['post'] case final String post)
                    'post': post,
                  if (widget.initialFilters['tradeDirection']
                      case final String direction)
                    'tradeDirection': direction,
                  'kind': ?_kind,
                  if (_kind == 'job') 'workMode': ?_jobWorkMode,
                  if (_kind != 'job' && _product.text.trim().isNotEmpty)
                    'product': _product.text.trim(),
                  if (_country.text.trim().isNotEmpty)
                    'country': _country.text.trim().toUpperCase(),
                  if (_sector.text.trim().isNotEmpty)
                    'sector': _sector.text.trim().toUpperCase(),
                }),
          child: Text(copy.local('Find matches', 'البحث عن مطابقات')),
        ),
        OutlinedButton(
          onPressed: state.busy || _postAwaitingConsent != null
              ? null
              : () => _compose(cubit),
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

  Widget _attachments(
    String path, {
    required bool isPublic,
    required bool upload,
  }) {
    final repository = context.read<CommunityRepository>();
    final media = repository is CommunityMediaRepository
        ? repository as CommunityMediaRepository
        : null;
    if (media == null) return const SizedBox.shrink();
    return TextButton.icon(
      icon: const Icon(Icons.attach_file),
      label: Text(copy.local('Attachments', 'المرفقات')),
      onPressed: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CommunityAttachmentsScreen(
            copy: copy,
            repository: repository,
            media: media,
            path: path,
            isPublic: isPublic,
            canUpload: upload,
            signedIn: context.read<AuthRepository?>()?.profile != null,
          ),
        ),
      ),
    );
  }

  Widget _post(
    CommunityCubit cubit,
    CommunityState state,
    CommunityRecord row,
  ) {
    final protected = row['protectedImporter'] == true;
    final id = row['id'] as String;
    final sector = row['sectorId'] as String?;
    return ContentPanel(
      title: protected
          ? copy.local('Protected importer', 'مستورد محمي')
          : row['title'] as String? ?? copy.unavailable,
      children: [
        Text(_kindLabel(copy, row['kind'] as String)),
        if (!protected)
          _attachments(
            'posts/$id/attachments',
            isPublic: true,
            upload: screen == 'my-posts',
          ),
        if (!protected) ...[
          if (row['tradeDirection'] case final String direction)
            Text(_directionLabel(copy, direction)),
          if (row['description'] case final String description)
            Text(description),
        ],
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
        for (final key in [
          'countryCode',
          'sectorId',
          if (!protected) ...['product', 'workMode'],
        ])
          if (row[key] is String) Text(row[key] as String),
        if (!protected && row['quantity'] != null)
          Text('${row['quantity']} ${row['unit']}'),
        if (!protected &&
            screen == 'posts' &&
            row['tradeDirection'] != null &&
            row['product'] is String &&
            row['countryCode'] is String)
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
        if (!protected && row['expiresAt'] is String)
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
              if (!protected)
                TextButton(
                  onPressed: () => _open('posts/$id/comments'),
                  child: Text(copy.local('Discussion', 'النقاش')),
                ),
              TextButton(
                onPressed: () => setState(() {
                  if (!_savedPosts.remove(id)) _savedPosts.add(id);
                }),
                child: Text(
                  _savedPosts.contains(id)
                      ? copy.local('Remove saved post', 'أزل المنشور المحفوظ')
                      : copy.local('Save post', 'احفظ المنشور'),
                ),
              ),
              if (sector != null)
                TextButton(
                  onPressed: () => setState(() {
                    if (!_followedSectors.remove(sector)) {
                      _followedSectors.add(sector);
                    }
                  }),
                  child: Text(
                    _followedSectors.contains(sector)
                        ? copy.local('Unfollow sector', 'ألغِ متابعة القطاع')
                        : copy.local('Follow sector', 'تابع القطاع'),
                  ),
                ),
              TextButton(
                onPressed: () => setState(() => _mutedPosts.add(id)),
                child: Text(copy.local('Hide this post', 'أخفِ هذا المنشور')),
              ),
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
  }

  Widget _commentCard(CommunityCubit cubit, CommunityRecord row) {
    final id = row['id'] as String;
    final signedIn = context.read<AuthRepository?>()?.profile != null;
    return ContentPanel(
      title: row['mine'] == true
          ? copy.local('You', 'أنت')
          : copy.local('Member', 'عضو'),
      children: [
        Text(row['body'] as String),
        Wrap(
          children: [
            if (!screen.contains('?'))
              TextButton(
                onPressed: () => _open('$screen?parent=$id'),
                child: Text(copy.local('Replies', 'الردود')),
              ),
            if (signedIn && row['mine'] == true)
              TextButton(
                onPressed: () => _confirm(
                  copy.local('Withdraw comment?', 'سحب التعليق؟'),
                  () => cubit.mutate('comments/$id/withdraw', {}),
                ),
                child: Text(copy.local('Withdraw', 'سحب')),
              ),
            if (signedIn && row['mine'] != true)
              TextButton(
                onPressed: () => _report(cubit, 'comment', id),
                child: Text(copy.local('Report comment', 'أبلغ عن التعليق')),
              ),
          ],
        ),
      ],
    );
  }

  String? _contactDirection(CommunityRecord row) => switch (row['direction']) {
    'incoming' => 'incoming',
    'outgoing' => 'outgoing',
    _ => switch (row['incoming']) {
      true => 'incoming',
      false => 'outgoing',
      _ => null,
    },
  };

  Iterable<Widget> _contactSections(
    CommunityCubit cubit,
    CommunityState state,
    List<CommunityRecord> rows,
  ) sync* {
    for (final (group, title) in [
      ('incoming', copy.local('Incoming requests', 'الطلبات الواردة')),
      ('outgoing', copy.local('Outgoing requests', 'الطلبات الصادرة')),
      ('conversation', copy.local('Conversations', 'المحادثات')),
      (null, copy.local('Contact requests', 'طلبات التواصل')),
    ]) {
      final records = rows.where(
        (row) =>
            (row['state'] == 'accepted'
                ? 'conversation'
                : _contactDirection(row)) ==
            group,
      );
      if (records.isEmpty) continue;
      yield Text(title, style: Theme.of(context).textTheme.titleMedium);
      for (final row in records) {
        yield _contactCard(cubit, state, row);
      }
    }
  }

  Widget _contactCard(
    CommunityCubit cubit,
    CommunityState state,
    CommunityRecord row,
  ) {
    final name = (row['name'] as String?)?.trim();
    final label = name == null || name.isEmpty
        ? copy.local('Community member', 'عضو في المجتمع')
        : name;
    final direction = _contactDirection(row);
    final pending = row['state'] == 'pending';
    final epoch = row['epoch'];
    final date = DateTime.tryParse(row['createdAt'] as String? ?? '');
    return ContentPanel(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            child: name == null || name.isEmpty
                ? const Icon(Icons.person_outline)
                : Text(name.characters.first.toUpperCase()),
          ),
          title: Text(label),
          subtitle: Text(
            [
              _stateLabel(row['state'] as String),
              if (date != null)
                MaterialLocalizations.of(
                  context,
                ).formatMediumDate(date.toLocal()),
            ].join(' · '),
          ),
        ),
        if (!state.busy)
          Wrap(
            spacing: 8,
            children: [
              if (pending && direction == 'incoming')
                for (final accept in [true, false])
                  TextButton(
                    onPressed: () => cubit.mutate(
                      'contacts/${row['id']}/response',
                      {'accept': accept, if (epoch is int) 'epoch': epoch},
                    ),
                    child: Text(
                      accept
                          ? copy.local('Accept', 'قبول')
                          : copy.local('Decline', 'رفض'),
                    ),
                  ),
              if (pending && direction == 'outgoing' && epoch is int)
                TextButton(
                  onPressed: () => _confirm(
                    copy.local(
                      'Cancel this request?',
                      'هل تريد إلغاء هذا الطلب؟',
                    ),
                    () => cubit.mutate('contacts/${row['id']}/cancel', {
                      'epoch': epoch,
                    }),
                  ),
                  child: Text(copy.local('Cancel request', 'إلغاء الطلب')),
                ),
              if (row['state'] == 'accepted')
                TextButton(
                  onPressed: () => _open('contacts/${row['id']}/messages'),
                  child: Text(copy.local('Open messages', 'فتح الرسائل')),
                ),
            ],
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: state.busy
                ? null
                : () => _confirm(
                    copy.local('Block contact?', 'حظر جهة التواصل؟'),
                    () => cubit.mutate('contacts/${row['id']}/block', {}),
                  ),
            child: Text(copy.local('Block', 'حظر')),
          ),
        ),
      ],
    );
  }

  Widget _messageCard(
    CommunityCubit cubit,
    CommunityState state,
    CommunityRecord row,
  ) => Align(
    alignment: row['mine'] == true
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: ContentPanel(
        highlight: row['mine'] == true,
        title: row['mine'] == true
            ? copy.local('You', 'أنت')
            : copy.local('Other member', 'العضو الآخر'),
        children: [
          Text(row['text'] as String),
          if (row['createdAt'] case final String stamp)
            if (DateTime.tryParse(stamp)?.toLocal() case final DateTime date)
              Text(
                '${MaterialLocalizations.of(context).formatShortDate(date)} · '
                '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
              ),
          if (!state.busy && row['mine'] != true)
            TextButton(
              onPressed: () => _report(cubit, 'message', row['id'] as String),
              child: Text(copy.local('Report message', 'إبلاغ عن الرسالة')),
            ),
        ],
      ),
    ),
  );

  Widget _reportCard(
    CommunityCubit cubit,
    CommunityState state,
    CommunityRecord row,
  ) => ContentPanel(
    title: switch (row['targetType']) {
      'message' => copy.local('Message report', 'بلاغ عن رسالة'),
      'attachment' => copy.local('Attachment report', 'بلاغ عن مرفق'),
      'review' => copy.local('Company review report', 'بلاغ عن تقييم شركة'),
      'comment' => copy.local('Comment report', 'بلاغ عن تعليق'),
      _ => copy.local('Post report', 'بلاغ عن منشور'),
    },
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
    ],
  );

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
      if (mounted && payload != null) await _publish(cubit, payload);
    } catch (error) {
      if (!mounted) return;
      final message = switch (error) {
        AuthFailure(code: 'INVALID_SESSION') => copy.local(
          'Your session expired. Sign in again.',
          'انتهت صلاحية جلستك. سجّل الدخول مرة أخرى.',
        ),
        AuthFailure(code: 'AUTH_REQUIRED') => copy.local(
          'Sign in to post.',
          'سجل الدخول للنشر.',
        ),
        _ => copy.local(
          'Organizations could not be loaded.',
          'تعذر تحميل المؤسسات.',
        ),
      };
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _publish(CommunityCubit cubit, CommunityRecord payload) async {
    await cubit.mutate('posts', payload);
    if (!mounted) return;
    setState(() {
      _postAwaitingConsent =
          !cubit.state.saved &&
              cubit.state.error == 'COMMUNITY_CONSENT_REQUIRED'
          ? payload
          : null;
    });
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
          if (key == 'quantity' || key == 'unit') {
            final other = key == 'quantity' ? 'unit' : 'quantity';
            if (value.isEmpty && _fields[other]!.text.trim().isNotEmpty) {
              return copy.local(
                'Enter both quantity and unit.',
                'أدخل الكمية والوحدة معًا.',
              );
            }
          }
          if (key == 'quantity' &&
              value.isNotEmpty &&
              (!RegExp(
                    r'^(?:[1-9]\d{0,11}(?:\.\d{1,4})?|0\.\d{1,4})$',
                  ).hasMatch(value) ||
                  double.parse(value) <= 0)) {
            return copy.local(
              'Enter a positive quantity with up to four decimal places.',
              'أدخل كمية موجبة بأربع منازل عشرية كحد أقصى.',
            );
          }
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
              _CommunityScope(
                copy: copy,
                controller: _fields['countryCode']!,
                country: true,
                requiredValue: _kind == 'purchase',
              ),
              _CommunityScope(
                copy: copy,
                controller: _fields['sectorId']!,
                country: false,
              ),
              _field(
                'quantity',
                copy.local('Quantity', 'الكمية'),
                17,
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
                  label: (value) => _workModeLabel(copy, value),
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

class _CommunityScope extends StatefulWidget {
  const _CommunityScope({
    required this.copy,
    required this.controller,
    required this.country,
    this.requiredValue = false,
  });
  final AppCopy copy;
  final TextEditingController controller;
  final bool country;
  final bool requiredValue;

  @override
  State<_CommunityScope> createState() => _CommunityScopeState();
}

class _CommunityScopeState extends State<_CommunityScope> {
  AccountOption? _selection;
  bool _loading = false;
  bool _failed = false;

  Future<void> _choose(FormFieldState<String> field, String label) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final options = await (widget.country
          ? context.read<DirectoryRepository>().getCountries().then(
              (rows) => rows
                  .map(
                    (row) =>
                        (id: row.code, nameEn: row.nameEn, nameAr: row.nameAr),
                  )
                  .toList(),
            )
          : context.read<HomeRepository>().getSectors().then(
              (rows) => rows
                  .map(
                    (row) =>
                        (id: row.id, nameEn: row.titleEn, nameAr: row.titleAr),
                  )
                  .toList(),
            ));
      if (!mounted || !field.mounted) return;
      if (options.isEmpty) {
        setState(() => _failed = true);
        return;
      }
      final option = await pickAccountOption(
        context,
        widget.copy,
        label,
        options,
      );
      if (!mounted || !field.mounted || option == null) return;
      setState(() => _selection = option);
      widget.controller.text = option.id;
      field.didChange(option.id);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final label = widget.country
        ? copy.local('Country', 'البلد')
        : copy.local('Industry sector', 'القطاع الاقتصادي');
    return FormField<String>(
      initialValue: widget.controller.text,
      validator: (_) => widget.requiredValue && widget.controller.text.isEmpty
          ? copy.local('Required', 'مطلوب')
          : null,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OutlinedButton(
            onPressed: _loading ? null : () => _choose(field, label),
            child: Text(
              _selection == null
                  ? label
                  : copy.local(_selection!.nameEn, _selection!.nameAr),
            ),
          ),
          if (widget.controller.text.isNotEmpty && !widget.requiredValue)
            TextButton(
              onPressed: () {
                setState(() => _selection = null);
                widget.controller.clear();
                field.didChange('');
              },
              child: Text(copy.local('Clear selection', 'امسح الاختيار')),
            ),
          if (_failed)
            Text(
              copy.local(
                'Options unavailable. Try again.',
                'الخيارات غير متاحة. حاول مرة أخرى.',
              ),
            ),
          if (field.errorText case final String error) Text(error),
        ],
      ),
    );
  }
}
