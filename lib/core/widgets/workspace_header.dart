import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

class WorkspaceHeader extends StatelessWidget {
  const WorkspaceHeader({
    super.key,
    required this.title,
    required this.icon,
    this.description,
    this.titleDirection,
    this.footer,
    this.compact = false,
  });

  final String title;
  final IconData icon;
  final String? description;
  final TextDirection? titleDirection;
  final Widget? footer;
  final bool compact;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppTokens.of(context).greenSoft,
      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
    ),
    child: Padding(
      padding: EdgeInsets.all(compact ? 14 : 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            color: AppTokens.of(context).green,
            size: compact ? 22 : 30,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    textDirection: titleDirection,
                    style:
                        (compact
                                ? Theme.of(context).textTheme.titleLarge
                                : Theme.of(context).textTheme.headlineMedium)
                            ?.copyWith(color: AppTokens.of(context).ink),
                  ),
                ),
                if (description != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    description!,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: AppTokens.of(context).green,
                    ),
                  ),
                ],
                if (footer != null) ...[const SizedBox(height: 10), footer!],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
