import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../access/domain/access_flow.dart';
import '../../access/domain/auth_repository.dart';
import '../../claims/domain/claim_repository.dart';
import '../../claims/presentation/claims_screen.dart';
import '../../community/domain/community_repository.dart';
import '../../community/presentation/community_screen.dart';
import '../../monetization/domain/commercial_repository.dart';
import '../../monetization/presentation/billing_screen.dart';
import '../../monetization/presentation/notification_screen.dart';
import '../../monetization/presentation/disclosure_screen.dart';
import '../../access/presentation/auth_preview_screen.dart';
import '../domain/local_workspace.dart';
import 'commercial_board.dart';
import 'directory_workspace.dart';
import 'quote_workspace.dart';
import 'user_guides.dart';
import 'workspace_widgets.dart';

class MessagesWorkspace extends StatelessWidget {
  const MessagesWorkspace({
    super.key,
    required this.copy,
    required this.workspace,
    this.embedded = false,
  });
  final AppCopy copy;
  final LocalWorkspace workspace;
  final bool embedded;

  @override
  Widget build(BuildContext context) =>
      context.read<CommunityRepository?>() != null
      ? CommunityScreen(copy: copy, screen: 'contacts', embedded: embedded)
      : BlocBuilder<LocalWorkspace, WorkspaceState>(
          bloc: workspace,
          builder: (context, state) => WorkspacePage(
            embedded: embedded,
            title: copy.messagesTab,
            header: WorkspaceHeader(
              title: copy.messagesTab,
              icon: Icons.forum_outlined,
            ),
            children: [
              WorkspaceNotice(
                copy: copy,
                message: copy.local(
                  'Sample threads and unsent drafts for this session.',
                  'محادثات توضيحية ومسودات غير مرسلة لهذه الجلسة.',
                ),
              ),
              for (final (id, title) in [
                (
                  'thread-freight',
                  copy.local(
                    'Sample freight planning conversation',
                    'محادثة تخطيط شحن توضيحية',
                  ),
                ),
                (
                  'thread-product',
                  copy.local(
                    'Sample product inquiry conversation',
                    'محادثة استفسار منتج توضيحية',
                  ),
                ),
              ])
                if (!state.blocked.contains(id))
                  WorkspaceCard(
                    title: title,
                    icon: Icons.edit_note_outlined,
                    onTap: () => _conversation(context, id, title),
                  ),
              if (state.blocked.containsAll({
                'thread-freight',
                'thread-product',
              }))
                Text(
                  copy.local(
                    'No visible conversations.',
                    'لا توجد محادثات ظاهرة.',
                  ),
                ),
            ],
          ),
        );

  void _conversation(BuildContext context, String id, String title) =>
      openWorkspace(
        context,
        WorkspacePage(
          title: title,
          children: [
            WorkspaceNotice(
              copy: copy,
              message: copy.local(
                'Fictional conversation. Recipient identity is unavailable.',
                'محادثة خيالية. هوية المستلم غير متاحة.',
              ),
            ),
            TextFormField(
              key: const ValueKey('local-message-draft'),
              initialValue: workspace.state.drafts[id] ?? '',
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: copy.local(
                  'Unsent local draft',
                  'مسودة محلية غير مرسلة',
                ),
              ),
              onChanged: (value) => workspace.draft(id, value),
            ),
            Builder(
              builder: (context) => WorkspaceLink(
                label: copy.local(
                  'Review delivery requirement',
                  'راجع متطلبات الإرسال',
                ),
                onTap: () => guestPreview(
                  context,
                  copy,
                  copy.local(
                    'Message delivery preview',
                    'معاينة إرسال الرسالة',
                  ),
                ),
              ),
            ),
            ReportWorkspaceLink(
              copy: copy,
              workspace: workspace,
              id: id,
              title: title,
            ),
            BlocBuilder<LocalWorkspace, WorkspaceState>(
              bloc: workspace,
              builder: (context, state) => WorkspaceLink(
                label: state.blocked.contains(id)
                    ? copy.local(
                        'Unhide sample conversation',
                        'أظهر المحادثة التوضيحية',
                      )
                    : copy.local(
                        'Hide sample conversation',
                        'أخفِ المحادثة التوضيحية',
                      ),
                onTap: () => workspace.toggleBlocked(id),
              ),
            ),
          ],
        ),
      );
}

class AccountWorkspace extends StatelessWidget {
  const AccountWorkspace({
    super.key,
    required this.copy,
    required this.workspace,
    this.embedded = false,
    required this.onToggleLanguage,
  });
  final AppCopy copy;
  final LocalWorkspace workspace;
  final bool embedded;
  final VoidCallback onToggleLanguage;

  @override
  Widget build(BuildContext context) => WorkspacePage(
    embedded: embedded,
    title: copy.myAccountTab,
    header: WorkspaceHeader(
      title: copy.myAccountTab,
      description: context.read<AuthRepository?>() == null
          ? copy.accountDescription
          : copy.local(
              'Manage your profile, access and preferences.',
              'أدر ملفك الشخصي وصلاحياتك وتفضيلاتك.',
            ),
      icon: Icons.manage_accounts_outlined,
    ),
    children: [
      ContentPanel(
        title: copy.local('Profile and access', 'الملف الشخصي والوصول'),
        children: [
          AdaptiveGrid(
            children: [
              if (context.read<CommercialRepository?>() != null) ...[
                WorkspaceCard(
                  icon: Icons.privacy_tip_outlined,
                  title: copy.local(
                    'Importer disclosure consent',
                    'الموافقة على الإفصاح عن بيانات المستورد',
                  ),
                  onTap: () =>
                      openWorkspace(context, DisclosureScreen(copy: copy)),
                ),
                WorkspaceCard(
                  icon: Icons.notifications_outlined,
                  title: copy.local('Notifications', 'الإشعارات'),
                  onTap: () =>
                      openWorkspace(context, NotificationScreen(copy: copy)),
                ),
                WorkspaceCard(
                  icon: Icons.payments_outlined,
                  title: copy.local('Supplier subscription', 'اشتراك المورد'),
                  onTap: () =>
                      openWorkspace(context, BillingScreen(copy: copy)),
                ),
              ],
              if (context.read<CommunityRepository?>() != null) ...[
                WorkspaceCard(
                  icon: Icons.fact_check_outlined,
                  title: copy.local('Community consent', 'الموافقات للمجتمع'),
                  onTap: () => openWorkspace(
                    context,
                    CommunityScreen(copy: copy, screen: 'consent'),
                  ),
                ),
                WorkspaceCard(
                  icon: Icons.report_outlined,
                  title: copy.local(
                    'My reports and appeals',
                    'بلاغاتي وتظلماتي',
                  ),
                  onTap: () => openWorkspace(
                    context,
                    CommunityScreen(copy: copy, screen: 'reports'),
                  ),
                ),
              ],
              if (context.read<ClaimRepository?>() != null)
                WorkspaceCard(
                  icon: Icons.business_outlined,
                  title: copy.local(
                    'My company claims',
                    'مطالبات الشركات الخاصة بي',
                  ),
                  onTap: () => openWorkspace(context, ClaimsScreen(copy: copy)),
                ),
              if (context.read<AuthRepository?>() != null)
                WorkspaceCard(
                  icon: Icons.login,
                  title: copy.local(
                    'Account sign-in and profile',
                    'تسجيل الدخول والملف الشخصي',
                  ),
                  onTap: () => openWorkspace(
                    context,
                    const AuthPreviewScreen(
                      initialStep: AccessStep.signIn,
                      fromHome: true,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      ContentPanel(
        title: copy.local('Saved work and help', 'المحفوظات والمساعدة'),
        children: [
          AdaptiveGrid(
            children: [
              WorkspaceCard(
                icon: Icons.menu_book_outlined,
                title: copy.local(
                  'Walkthrough and glossary',
                  'دليل الاستخدام والمصطلحات',
                ),
                onTap: () => openWorkspace(context, UserGuides(copy: copy)),
              ),
              WorkspaceCard(
                icon: Icons.bookmark_border,
                title: copy.local('Saved items', 'المحفوظات'),
                onTap: () => openWorkspace(
                  context,
                  SavedWorkspace(copy: copy, workspace: workspace),
                ),
              ),
              WorkspaceCard(
                icon: Icons.person_outline,
                title: copy.local(
                  'Profile management preview',
                  'معاينة إدارة الملف',
                ),
                onTap: () => _profile(context),
              ),
            ],
          ),
        ],
      ),
      ContentPanel(
        title: copy.local('Preferences and privacy', 'التفضيلات والخصوصية'),
        children: [
          AdaptiveGrid(
            children: [
              WorkspaceCard(
                icon: Icons.notifications_outlined,
                title: copy.local(
                  'Notification preferences',
                  'تفضيلات الإشعارات',
                ),
                onTap: () => _settings(context, privacy: false),
              ),
              WorkspaceCard(
                icon: Icons.shield_outlined,
                title: copy.local(
                  'Privacy and blocked sources',
                  'الخصوصية والمصادر المخفية',
                ),
                onTap: () => _settings(context, privacy: true),
              ),
              WorkspaceCard(
                icon: Icons.local_shipping_outlined,
                title: copy.local(
                  'Resume freight quotation draft',
                  'استأنف مسودة طلب سعر الشحن',
                ),
                onTap: () => openWorkspace(
                  context,
                  QuoteWorkspace(copy: copy, workspace: workspace),
                ),
              ),
              WorkspaceLink(
                label: copy.local(
                  'Language · Switch to Arabic',
                  'اللغة · انتقل إلى الإنجليزية',
                ),
                icon: Icons.language,
                onTap: () {
                  if (!embedded) Navigator.of(context).pop();
                  onToggleLanguage();
                },
              ),
            ],
          ),
        ],
      ),
    ],
  );

  void _profile(BuildContext context) => openWorkspace(
    context,
    WorkspacePage(
      icon: Icons.person_outline,
      title: copy.local('Profile management preview', 'معاينة إدارة الملف'),
      children: [
        WorkspaceNotice(
          copy: copy,
          message: copy.local(
            'Use sample profile text for this session.',
            'استخدم نص ملف توضيحي لهذه الجلسة.',
          ),
        ),
        for (final (id, title) in [
          ('profile-role', copy.local('Professional role', 'الدور المهني')),
          (
            'profile-summary',
            copy.local('Business profile summary', 'ملخص الملف التجاري'),
          ),
        ])
          TextFormField(
            initialValue: workspace.state.drafts[id] ?? '',
            decoration: InputDecoration(labelText: title),
            onChanged: (value) => workspace.draft(id, value),
          ),
        Builder(
          builder: (context) => WorkspaceLink(
            label: copy.local(
              'Review publication requirement',
              'راجع متطلبات النشر',
            ),
            onTap: () => guestPreview(
              context,
              copy,
              copy.local('Profile publication preview', 'معاينة نشر الملف'),
            ),
          ),
        ),
      ],
    ),
  );

  void _settings(
    BuildContext context, {
    required bool privacy,
  }) => openWorkspace(
    context,
    BlocBuilder<LocalWorkspace, WorkspaceState>(
      bloc: workspace,
      builder: (context, state) => WorkspacePage(
        icon: privacy ? Icons.shield_outlined : Icons.notifications_outlined,
        title: privacy
            ? copy.local(
                'Privacy and blocked sources',
                'الخصوصية والمصادر المخفية',
              )
            : copy.local('Notification preferences', 'تفضيلات الإشعارات'),
        children: [
          WorkspaceNotice(
            copy: copy,
            message: copy.local(
              'Preference changes apply to this preview session.',
              'تطبق تغييرات التفضيلات على جلسة المعاينة.',
            ),
          ),
          for (final (id, title)
              in privacy
                  ? [
                      (
                        'profile-visible',
                        copy.local(
                          'Show profile in public search preview',
                          'أظهر الملف في معاينة البحث العام',
                        ),
                      ),
                      (
                        'requests-visible',
                        copy.local(
                          'Allow contact request preview',
                          'اسمح بمعاينة طلبات التواصل',
                        ),
                      ),
                    ]
                  : [
                      (
                        'quotation-alerts',
                        copy.local('Quotation updates', 'تحديثات عروض الأسعار'),
                      ),
                      (
                        'message-alerts',
                        copy.local('Message reminders', 'تذكيرات الرسائل'),
                      ),
                    ])
            ContentPanel(
              children: [
                SwitchListTile(
                  title: Text(title),
                  value: state.preferences[id] ?? false,
                  onChanged: (value) => workspace.preference(id, value),
                ),
              ],
            ),
          if (privacy)
            ContentPanel(
              title: copy.local('Hidden sources', 'المصادر المخفية'),
              children: [
                if (state.blocked.isEmpty)
                  Text(
                    copy.local('No hidden sources.', 'لا توجد مصادر مخفية.'),
                  ),
                for (final id in state.blocked)
                  WorkspaceLink(
                    label: copy.local('Unhide $id', 'أظهر $id'),
                    onTap: () => workspace.toggleBlocked(id),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}
