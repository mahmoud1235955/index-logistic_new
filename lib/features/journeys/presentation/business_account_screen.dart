import 'package:flutter/material.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../access/domain/access_flow.dart';
import '../../access/domain/auth_repository.dart';
import 'workspace_widgets.dart';

class BusinessAccountScreen extends StatefulWidget {
  const BusinessAccountScreen({
    super.key,
    required this.copy,
    required this.repository,
    required this.profile,
  });

  final AppCopy copy;
  final BusinessAccountRepository repository;
  final AuthProfile profile;

  static bool openFor(
    BuildContext context,
    AppCopy copy,
    AuthRepository? auth,
  ) {
    final profile = auth?.profile;
    if (auth is! BusinessAccountRepository || profile == null) return false;
    openWorkspace(
      context,
      BusinessAccountScreen(
        copy: copy,
        repository: auth as BusinessAccountRepository,
        profile: profile,
      ),
    );
    return true;
  }

  @override
  State<BusinessAccountScreen> createState() => _BusinessAccountScreenState();
}

class _BusinessAccountScreenState extends State<BusinessAccountScreen> {
  late final _name = TextEditingController(text: widget.profile.name);
  late final _job = TextEditingController(text: widget.profile.jobTitle);
  late final _activity = TextEditingController(
    text: widget.profile.businessActivity,
  );
  late final _options = widget.repository.profileOptions();
  late var _organizations = widget.repository.organizations();
  late var _kind = widget.profile.accountKind ?? 'individual';
  late var _role = widget.profile.accountType;
  late var _country = widget.profile.countryCode;
  late final _sectors = widget.profile.sectorIds.toSet();
  bool _busy = false;
  String? _notice;

  AppCopy get copy => widget.copy;

  @override
  void dispose() {
    _name.dispose();
    _job.dispose();
    _activity.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await action();
      if (mounted) {
        setState(
          () => _notice = copy.local('Changes saved.', 'تم حفظ التغييرات.'),
        );
      }
    } on AuthFailure catch (error) {
      if (mounted) setState(() => _notice = accountError(copy, error.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: copy.local(
      'Business profile and organizations',
      'الملف المهني والمؤسسات',
    ),
    children: [
      ContentPanel(
        title: copy.local('Personal profile', 'الملف الشخصي'),
        children: [
          Text(widget.profile.email),
          _field(_name, copy.local('Full name', 'الاسم الكامل'), 120),
          _field(_job, copy.local('Job title', 'المسمى الوظيفي'), 120),
          DropdownButtonFormField<String>(
            initialValue: _kind,
            decoration: InputDecoration(
              labelText: copy.local('Account type', 'نوع الحساب'),
            ),
            items: [
              DropdownMenuItem(
                value: 'individual',
                child: Text(copy.local('Individual', 'فردي')),
              ),
              DropdownMenuItem(
                value: 'business',
                child: Text(copy.local('Business', 'أعمال')),
              ),
            ],
            onChanged: _busy ? null : (value) => setState(() => _kind = value!),
          ),
          DropdownButtonFormField<AccountType?>(
            initialValue: _role,
            decoration: InputDecoration(
              labelText: copy.local('Business role', 'الدور المهني'),
            ),
            items: [
              DropdownMenuItem(
                value: null,
                child: Text(copy.local('No role selected', 'لم يحدد الدور')),
              ),
              for (final role in AccountType.values)
                DropdownMenuItem(
                  value: role,
                  child: Text(switch (role) {
                    AccountType.importer => copy.local('Importer', 'مستورد'),
                    AccountType.exporter => copy.local('Exporter', 'مصدر'),
                    AccountType.serviceProvider => copy.local(
                      'Service provider',
                      'مقدم خدمة',
                    ),
                  }),
                ),
            ],
            onChanged: _busy ? null : (value) => setState(() => _role = value),
          ),
          _field(
            _activity,
            copy.local('Business activity', 'النشاط التجاري'),
            300,
          ),
          FutureBuilder(
            future: _options,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(
                  copy.local(
                    'Country and sector options unavailable.',
                    'خيارات البلدان والقطاعات غير متاحة.',
                  ),
                );
              }
              final options = snapshot.data;
              if (options == null) return const LinearProgressIndicator();
              final country = options.countries
                  .where((row) => row.id == _country)
                  .firstOrNull;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WorkspaceLink(
                    label: country == null
                        ? copy.local('Select country', 'اختر البلد')
                        : copy.local(country.nameEn, country.nameAr),
                    onTap: () async {
                      final picked = await pickAccountOption(
                        context,
                        copy,
                        copy.local('Country', 'البلد'),
                        options.countries,
                      );
                      if (mounted && picked != null && !_busy) {
                        setState(() => _country = picked.id);
                      }
                    },
                  ),
                  WorkspaceLink(
                    label: copy.local(
                      'Add industry sector',
                      'أضف قطاعاً اقتصادياً',
                    ),
                    onTap: () async {
                      final picked = await pickAccountOption(
                        context,
                        copy,
                        copy.local('Industry sector', 'القطاع الاقتصادي'),
                        options.sectors,
                      );
                      if (mounted && picked != null && !_busy) {
                        setState(() => _sectors.add(picked.id));
                      }
                    },
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final option in options.sectors.where(
                        (row) => _sectors.contains(row.id),
                      ))
                        InputChip(
                          label: Text(copy.local(option.nameEn, option.nameAr)),
                          onDeleted: _busy
                              ? null
                              : () =>
                                    setState(() => _sectors.remove(option.id)),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
          Text(
            copy.local(
              'Profile roles are self-described. They do not grant company representation or commercial permissions.',
              'أدوار الملف يحددها المستخدم ولا تمنح تمثيل شركة أو صلاحيات تجارية.',
            ),
          ),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (_name.text.trim().isEmpty) {
                      throw const AuthFailure('INVALID_INPUT');
                    }
                    await widget.repository.saveBusinessProfile(
                      AuthProfile(
                        name: _name.text.trim(),
                        email: widget.profile.email,
                        accountKind: _kind,
                        accountType: _role,
                        countryCode: _country,
                        jobTitle: _optional(_job),
                        businessActivity: _optional(_activity),
                        sectorIds: _sectors.toList(),
                      ),
                    );
                  }),
            child: Text(copy.local('Save profile', 'احفظ الملف الشخصي')),
          ),
        ],
      ),
      ContentPanel(
        title: copy.local('Organizations', 'المؤسسات'),
        children: [
          Text(
            copy.local(
              'Creating an organization lets you manage its membership. Publishing and contact require the applicable consent and eligibility.',
              'يتيح إنشاء مؤسسة إدارة عضويتها. يتطلب النشر والتواصل الموافقة والأهلية المناسبة.',
            ),
          ),
          WorkspaceLink(
            label: copy.local('Create organization', 'أنشئ مؤسسة'),
            onTap: () async {
              final name = await accountInput(
                context,
                copy,
                copy.local('Organization name', 'اسم المؤسسة'),
              );
              if (!mounted || name == null) return;
              await _run(() async {
                await widget.repository.createOrganization(name);
                if (mounted) {
                  setState(
                    () => _organizations = widget.repository.organizations(),
                  );
                }
              });
            },
          ),
          FutureBuilder(
            future: _organizations,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return WorkspaceLink(
                  label: copy.local(
                    'Organizations unavailable. Retry',
                    'المؤسسات غير متاحة. أعد المحاولة',
                  ),
                  onTap: () => setState(
                    () => _organizations = widget.repository.organizations(),
                  ),
                );
              }
              final organizations = snapshot.data;
              if (organizations == null) return const LinearProgressIndicator();
              if (organizations.isEmpty) {
                return Text(
                  copy.local(
                    'You have no organizations yet.',
                    'ليس لديك مؤسسات بعد.',
                  ),
                );
              }
              return Column(
                children: [
                  for (final organization in organizations)
                    ListTile(
                      title: Text(organization.name),
                      subtitle: Text(memberRole(copy, organization.role)),
                      onTap: () async {
                        await Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => _OrganizationMembers(
                              copy: copy,
                              repository: widget.repository,
                              organization: organization,
                            ),
                          ),
                        );
                        if (mounted) {
                          setState(
                            () => _organizations = widget.repository
                                .organizations(),
                          );
                        }
                      },
                    ),
                ],
              );
            },
          ),
        ],
      ),
      if (_busy) const LinearProgressIndicator(),
      if (_notice case final String notice)
        Semantics(liveRegion: true, child: Text(notice)),
    ],
  );

  String? _optional(TextEditingController controller) =>
      controller.text.trim().isEmpty ? null : controller.text.trim();
}

class _OrganizationMembers extends StatefulWidget {
  const _OrganizationMembers({
    required this.copy,
    required this.repository,
    required this.organization,
  });
  final AppCopy copy;
  final BusinessAccountRepository repository;
  final AccountOrganization organization;
  @override
  State<_OrganizationMembers> createState() => _OrganizationMembersState();
}

class _OrganizationMembersState extends State<_OrganizationMembers> {
  late var _name = widget.organization.name;
  late var _members = widget.repository.organizationMembers(
    widget.organization.id,
  );
  bool _busy = false;
  String? _notice;
  AppCopy get copy => widget.copy;
  String get id => widget.organization.id;
  bool get _owner => widget.organization.role == 'owner';

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await action();
      if (mounted) {
        setState(() {
          _members = widget.repository.organizationMembers(id);
          _notice = copy.local('Changes saved.', 'تم حفظ التغييرات.');
        });
      }
    } on AuthFailure catch (error) {
      if (mounted) setState(() => _notice = accountError(copy, error.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: _name,
    children: [
      if (_owner)
        WorkspaceLink(
          label: copy.local('Rename organization', 'غيّر اسم المؤسسة'),
          onTap: () async {
            final value = await accountInput(
              context,
              copy,
              copy.local('Organization name', 'اسم المؤسسة'),
              initial: _name,
            );
            if (mounted && value != null) {
              await _change(() async {
                await widget.repository.renameOrganization(id, value);
                _name = value;
              });
            }
          },
        ),
      if (widget.organization.role != 'member') ...[
        _add('member'),
        if (_owner) _add('admin'),
      ],
      ContentPanel(
        title: copy.local('Members', 'الأعضاء'),
        children: [
          FutureBuilder(
            future: _members,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(
                  copy.local(
                    'Membership is unavailable.',
                    'العضوية غير متاحة.',
                  ),
                );
              }
              final members = snapshot.data;
              if (members == null) return const LinearProgressIndicator();
              return Column(
                children: [
                  for (final member in members)
                    ListTile(
                      title: Text(member.name),
                      subtitle: Text(memberRole(copy, member.role)),
                      trailing: member.manageable
                          ? IconButton(
                              tooltip: copy.local('Remove member', 'أزل العضو'),
                              icon: const Icon(Icons.person_remove_outlined),
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      final confirmed = await showDialog<bool>(
                                        context: context,
                                        builder: (context) => AlertDialog(
                                          title: Text(
                                            copy.local(
                                              'Remove member?',
                                              'إزالة العضو؟',
                                            ),
                                          ),
                                          content: Text(member.name),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, false),
                                              child: Text(
                                                copy.local('Cancel', 'إلغاء'),
                                              ),
                                            ),
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, true),
                                              child: Text(
                                                copy.local('Remove', 'إزالة'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (mounted && confirmed == true) {
                                        await _change(
                                          () => widget.repository
                                              .removeOrganizationMember(
                                                id,
                                                member.id,
                                              ),
                                        );
                                      }
                                    },
                            )
                          : null,
                    ),
                ],
              );
            },
          ),
        ],
      ),
      if (_busy) const LinearProgressIndicator(),
      if (_notice case final String notice)
        Semantics(liveRegion: true, child: Text(notice)),
    ],
  );

  Widget _add(String role) => WorkspaceLink(
    label: role == 'admin'
        ? copy.local('Add administrator', 'أضف مسؤولاً')
        : copy.local('Add member', 'أضف عضواً'),
    onTap: () async {
      final email = await accountInput(
        context,
        copy,
        copy.local('Verified account email', 'البريد الإلكتروني لحساب موثّق'),
        email: true,
      );
      if (mounted && email != null) {
        await _change(
          () => widget.repository.addOrganizationMember(id, email, role),
        );
      }
    },
  );
}

Widget _field(TextEditingController controller, String label, int limit) =>
    TextField(
      controller: controller,
      maxLength: limit,
      decoration: InputDecoration(labelText: label),
    );

Future<String?> accountInput(
  BuildContext context,
  AppCopy copy,
  String label, {
  String? initial,
  bool email = false,
}) {
  var value = initial ?? '';
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(label),
      content: TextFormField(
        initialValue: initial,
        keyboardType: email ? TextInputType.emailAddress : TextInputType.text,
        maxLength: email ? 254 : 120,
        autofocus: true,
        onChanged: (text) => value = text,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(copy.local('Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed: () {
            if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
          },
          child: Text(copy.local('Save', 'حفظ')),
        ),
      ],
    ),
  );
}

Future<AccountOption?> pickAccountOption(
  BuildContext context,
  AppCopy copy,
  String title,
  List<AccountOption> options,
) {
  String query = '';
  return showDialog<AccountOption>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final results = options
            .where(
              (row) =>
                  '${row.nameEn} ${row.nameAr}'.toLowerCase().contains(query),
            )
            .toList();
        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 480,
            height: 350,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: copy.local('Search', 'بحث'),
                  ),
                  onChanged: (value) =>
                      update(() => query = value.trim().toLowerCase()),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: results.length,
                    itemBuilder: (context, index) {
                      final option = results[index];
                      return ListTile(
                        title: Text(copy.local(option.nameEn, option.nameAr)),
                        onTap: () => Navigator.pop(context, option),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

String memberRole(AppCopy copy, String role) => switch (role) {
  'owner' => copy.local('Owner', 'المالك'),
  'admin' => copy.local('Administrator', 'مسؤول'),
  _ => copy.local('Member', 'عضو'),
};

String accountError(AppCopy copy, String code) => switch (code) {
  'MEMBER_NOT_FOUND' => copy.local(
    'A verified account is required.',
    'يلزم حساب موثّق.',
  ),
  'MEMBERSHIP_EXISTS' => copy.local(
    'This person is already a member.',
    'هذا الشخص عضو بالفعل.',
  ),
  'NOT_FOUND' || 'ORGANIZATION_NOT_FOUND' || 'FORBIDDEN' => copy.local(
    'You cannot manage this membership.',
    'لا يمكنك إدارة هذه العضوية.',
  ),
  'AUTH_REQUIRED' || 'INVALID_SESSION' => copy.local(
    'Sign in to continue.',
    'سجّل الدخول للمتابعة.',
  ),
  _ => copy.local(
    'The change could not be saved. Check the fields and try again.',
    'تعذر حفظ التغيير. تحقق من الحقول وأعد المحاولة.',
  ),
};
