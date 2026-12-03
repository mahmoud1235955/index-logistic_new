import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'workspace_header.dart';

class WorkflowHeading extends StatelessWidget {
  const WorkflowHeading({
    super.key,
    required this.title,
    required this.progressLabel,
    required this.step,
    required this.total,
    required this.icon,
  });

  final String title;
  final String progressLabel;
  final int step;
  final int total;
  final IconData icon;

  @override
  Widget build(BuildContext context) => WorkspaceHeader(
    title: title,
    icon: icon,
    description: progressLabel,
    footer: LinearProgressIndicator(
      value: step / total,
      minHeight: 5,
      borderRadius: BorderRadius.circular(4),
      color: AppTokens.greenSoft,
      backgroundColor: AppTokens.onNavy.withValues(alpha: .26),
    ),
  );
}
