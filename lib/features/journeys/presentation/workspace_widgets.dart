import 'package:flutter/material.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/functional_testing.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../../core/widgets/workspace_header.dart';

export '../../../core/widgets/workspace_header.dart';

extension WorkspaceCopy on AppCopy {
  String local(String english, String arabic) => isArabic ? arabic : english;
  String get localPreview => functionalTesting
      ? local(
          'Functional testing environment · Synthetic data',
          'بيئة الاختبار الوظيفي · بيانات اصطناعية',
        )
      : local(
          'Local preview · Demonstration data',
          'معاينة محلية · بيانات توضيحية',
        );
}

Future<void> openWorkspace(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

class WorkspacePage extends StatelessWidget {
  const WorkspacePage({
    super.key,
    required this.title,
    required this.children,
    this.embedded = false,
    this.header,
    this.icon,
  });
  final String title;
  final List<Widget> children;
  final bool embedded;
  final WorkspaceHeader? header;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final heading =
        header ??
        (icon == null
            ? null
            : WorkspaceHeader(title: title, icon: icon!, compact: true));
    final body = ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(AppTokens.space4),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (embedded && heading == null)
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                for (final child in [?heading, ...children])
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppTokens.space3),
                    child: child,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    return embedded
        ? body
        : Scaffold(
            appBar: AppBar(title: heading == null ? Text(title) : null),
            body: SafeArea(child: body),
          );
  }
}

class WorkspaceCard extends StatelessWidget {
  const WorkspaceCard({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    color: AppTokens.of(context).surface,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: AppTokens.of(context).line),
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
    ),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: AppTokens.of(context).blueSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: AppTokens.of(context).navy, size: 22),
        ),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: onTap == null
          ? null
          : const Icon(Icons.arrow_forward_ios, size: 16),
    ),
  );
}

class WorkspaceNotice extends StatelessWidget {
  const WorkspaceNotice({super.key, required this.copy, this.message});
  final AppCopy copy;
  final String? message;

  @override
  Widget build(BuildContext context) => ContentPanel(
    highlight: true,
    children: [Text(copy.localPreview), if (message != null) Text(message!)],
  );
}

class WorkspaceLink extends StatelessWidget {
  const WorkspaceLink({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = Icons.arrow_forward_ios,
  });
  final String label;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      backgroundColor: AppTokens.of(context).surface,
      minimumSize: const Size.fromHeight(48),
      padding: const EdgeInsets.all(AppTokens.space3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      ),
    ),
    onPressed: onTap,
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: AppTokens.space2),
        Icon(icon, size: 17),
      ],
    ),
  );
}

class WorkspaceSelect<T extends Object> extends StatelessWidget {
  const WorkspaceSelect({
    super.key,
    required this.title,
    required this.options,
    required this.label,
    required this.onChanged,
    required this.copy,
    this.selected,
    this.canClear = false,
    this.searchable = false,
    this.searchText,
  });
  final String title;
  final Iterable<T> options;
  final String Function(T) label;
  final ValueChanged<T?> onChanged;
  final AppCopy copy;
  final T? selected;
  final bool canClear;
  final bool searchable;
  final String Function(T)? searchText;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      WorkspaceLink(
        label: selected == null
            ? canClear
                  ? copy.local('All', 'الكل')
                  : copy.local('Select', 'اختر')
            : label(selected!),
        icon: Icons.expand_more,
        onTap: () async {
          final result = await showDialog<({T? value})>(
            context: context,
            builder: (context) => searchable
                ? _SearchOptions<T>(select: this)
                : SimpleDialog(
                    title: Text(title),
                    children: [
                      if (canClear)
                        SimpleDialogOption(
                          padding: const EdgeInsets.all(AppTokens.space4),
                          onPressed: () =>
                              Navigator.of(context).pop((value: null)),
                          child: Text(copy.local('All', 'الكل')),
                        ),
                      for (final option in options)
                        SimpleDialogOption(
                          padding: const EdgeInsets.all(AppTokens.space4),
                          onPressed: () =>
                              Navigator.of(context).pop((value: option)),
                          child: Text(label(option)),
                        ),
                    ],
                  ),
          );
          if (context.mounted && result != null) onChanged(result.value);
        },
      ),
    ],
  );
}

class _SearchOptions<T extends Object> extends StatefulWidget {
  const _SearchOptions({required this.select});
  final WorkspaceSelect<T> select;

  @override
  State<_SearchOptions<T>> createState() => _SearchOptionsState<T>();
}

class _SearchOptionsState<T extends Object> extends State<_SearchOptions<T>> {
  String _query = '';

  String _normalize(String value) => value
      .toLowerCase()
      .trim()
      .replaceAll(RegExp(r'[\u0640\u064b-\u065f]'), '')
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ى', 'ي');

  @override
  Widget build(BuildContext context) {
    final select = widget.select;
    final matches = select.options
        .where(
          (option) => _normalize(
            select.searchText?.call(option) ?? select.label(option),
          ).contains(_query),
        )
        .toList();
    return AlertDialog(
      title: Text(select.title),
      content: SizedBox(
        width: 420,
        height: 320,
        child: Column(
          children: [
            TextField(
              decoration: InputDecoration(
                labelText: select.copy.local('Find an option', 'ابحث عن خيار'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => _query = _normalize(value)),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (select.canClear && _query.isEmpty)
                    ListTile(
                      title: Text(select.copy.local('All', 'الكل')),
                      onTap: () => Navigator.of(context).pop((value: null)),
                    ),
                  for (final option in matches)
                    ListTile(
                      title: Text(select.label(option)),
                      selected: option == select.selected,
                      onTap: () => Navigator.of(context).pop((value: option)),
                    ),
                  if (matches.isEmpty)
                    ListTile(title: Text(select.copy.noResults)),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(select.copy.local('Cancel', 'إلغاء')),
        ),
      ],
    );
  }
}

Widget previewResult(AppCopy copy, String title, String description) =>
    WorkspacePage(
      title: title,
      children: [WorkspaceNotice(copy: copy, message: description)],
    );

void guestPreview(
  BuildContext context,
  AppCopy copy,
  String title,
) => openWorkspace(
  context,
  previewResult(
    copy,
    title,
    copy.local(
      'This action requires an account in the live product. This preview records no submission.',
      'يتطلب هذا الإجراء حسابًا في المنتج الفعلي. لا تسجّل هذه المعاينة أي إرسال.',
    ),
  ),
);
