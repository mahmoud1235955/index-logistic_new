import 'package:flutter/material.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../journeys/presentation/workspace_widgets.dart';

class InitialTabScreen extends StatelessWidget {
  const InitialTabScreen({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.copy,
    required this.actionLabel,
    required this.onAction,
    this.showVisitorMode = false,
    this.actions = const [],
  });

  final String title;
  final String description;
  final IconData icon;
  final AppCopy copy;
  final String actionLabel;
  final VoidCallback onAction;
  final bool showVisitorMode;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1040),
      child: ListView(
        padding: const EdgeInsets.all(AppTokens.space4),
        children: [
          WorkspaceHeader(title: title, icon: icon, description: description),
          const SizedBox(height: AppTokens.space4),
          if (showVisitorMode)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.space3),
              child: Text(
                copy.visitorMode,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          for (final action in actions)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.space3),
              child: action,
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: onAction, child: Text(actionLabel)),
          ),
        ],
      ),
    ),
  );
}
