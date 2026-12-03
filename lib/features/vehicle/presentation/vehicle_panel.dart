import 'package:flutter/material.dart';

import '../../../core/widgets/adaptive_content.dart';

class VehiclePanel extends StatelessWidget {
  const VehiclePanel({super.key, this.title, this.text, this.child, this.icon});
  final String? title;
  final String? text;
  final Widget? child;

  final IconData? icon;

  @override
  Widget build(BuildContext context) => ContentPanel(
    title: title,
    icon: icon,
    children: [
      if (text case final body?)
        Text(body, style: Theme.of(context).textTheme.bodyLarge),
      ?child,
    ],
  );
}
