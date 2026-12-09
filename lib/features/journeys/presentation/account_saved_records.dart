import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../access/domain/auth_repository.dart';
import '../../directory/presentation/company_details_screen.dart';
import '../../search/domain/search_repository.dart';
import '../domain/account_saved_repository.dart';
import '../domain/local_workspace.dart';
import 'workspace_widgets.dart';

class AccountSavedRecords extends StatefulWidget {
  const AccountSavedRecords({super.key, required this.copy, this.item});

  final AppCopy copy;
  final SavedItem? item;

  static Widget? available(
    BuildContext context,
    AppCopy copy, {
    SavedItem? item,
  }) {
    final profile = context.read<AuthRepository?>()?.profile;
    if (profile == null || context.read<AccountSavedRepository?>() == null) {
      return null;
    }
    if (item != null &&
        !RegExp(
          r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
          caseSensitive: false,
        ).hasMatch(item.id)) {
      return null;
    }
    return AccountSavedRecords(key: ObjectKey(profile), copy: copy, item: item);
  }

  @override
  State<AccountSavedRecords> createState() => _AccountSavedRecordsState();
}

class _AccountSavedRecordsState extends State<AccountSavedRecords> {
  late final _auth = context.read<AuthRepository>();
  late final _owner = _auth.profile;
  late final _repository = context.read<AccountSavedRepository>();
  List<SavedItem>? _items;
  bool _busy = true;
  bool _failed = false;

  bool get _sameAccount => identical(_owner, _auth.profile) && _owner != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({SavedItem? item, bool saved = false}) async {
    if (!_sameAccount) return;
    setState(() {
      _busy = true;
      _failed = false;
      _items = null;
    });
    try {
      if (item != null) await _repository.setSaved(item, saved);
      final items = await _repository.list();
      if (mounted && _sameAccount) setState(() => _items = items);
    } catch (_) {
      if (mounted && _sameAccount) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(SearchRepository search, SavedItem item) async {
    if (!_sameAccount) return;
    setState(() => _busy = true);
    Widget? destination;
    try {
      final copy = widget.copy;
      if (item.kind != SavedKind.product) {
        final company = await search.searchCompany(item.id);
        destination = CompanyDetailsScreen(company: company, copy: copy);
      } else {
        final product = await search.searchProduct(item.id);
        destination = WorkspacePage(
          title: copy.local(product.english, product.arabic),
          children: [Text(product.hs.isEmpty ? copy.unavailable : product.hs)],
        );
      }
    } catch (_) {
      if (mounted && _sameAccount) {
        setState(() {
          _failed = true;
          _items = null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _sameAccount && destination != null) {
      await openWorkspace(context, destination);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    if (!_sameAccount) return const SizedBox.shrink();
    if (_busy) return const LinearProgressIndicator();
    if (_failed) {
      return WorkspaceLink(
        label: copy.local(
          'Saved items unavailable. Retry',
          'المحفوظات غير متاحة. أعد المحاولة',
        ),
        onTap: _load,
      );
    }
    final items = _items ?? const [];
    final item = widget.item;
    final search = context.read<SearchRepository?>();
    if (item != null) {
      final saved = items.any(
        (row) => row.kind == item.kind && row.id == item.id,
      );
      return WorkspaceLink(
        label: item.kind == SavedKind.follow
            ? (saved
                  ? copy.local('Unfollow company', 'ألغِ متابعة الشركة')
                  : copy.local('Follow company', 'تابع الشركة'))
            : saved
            ? copy.local('Remove from account saves', 'أزل من محفوظات الحساب')
            : copy.local('Save to account', 'احفظ في الحساب'),
        onTap: () => _load(item: item, saved: !saved),
      );
    }
    return ContentPanel(
      title: copy.local('Saved to your account', 'المحفوظ في حسابك'),
      children: [
        if (items.isEmpty)
          Text(
            copy.local(
              'No account saves yet.',
              'لا توجد محفوظات في الحساب بعد.',
            ),
          ),
        for (final row in items)
          ListTile(
            title: Text(copy.local(row.english, row.arabic)),
            subtitle: row.kind == SavedKind.follow
                ? Text(copy.local('Following', 'تتابعها'))
                : null,
            onTap: search == null ? null : () => _open(search, row),
            trailing: IconButton(
              tooltip: row.kind == SavedKind.follow
                  ? copy.local('Unfollow company', 'ألغِ متابعة الشركة')
                  : copy.local(
                      'Remove from account saves',
                      'أزل من محفوظات الحساب',
                    ),
              icon: Icon(
                row.kind == SavedKind.follow
                    ? Icons.person_remove_outlined
                    : Icons.bookmark_remove_outlined,
              ),
              onPressed: () => _load(item: row),
            ),
          ),
      ],
    );
  }
}
