import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_copy.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/official_website.dart';

class VisitWebsiteButton extends StatelessWidget {
  const VisitWebsiteButton({
    super.key,
    required this.website,
    required this.copy,
  });

  final String? website;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final uri = parseOfficialWebsite(website);
    if (uri == null) return const SizedBox.shrink();
    return OutlinedButton.icon(
      onPressed: () async {
        try {
          if (await launchUrl(
            uri,
            mode: LaunchMode.externalApplication,
            webOnlyWindowName: '_self',
          )) {
            return;
          }
        } on Exception {
          // A platform without a browser handler reports a launch error.
        }
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              copy.local(
                'Could not open the website.',
                'تعذّر فتح الموقع الإلكتروني.',
              ),
            ),
          ),
        );
      },
      icon: const Icon(Icons.open_in_new),
      label: Text(copy.local('Visit Website', 'زيارة الموقع الإلكتروني')),
    );
  }
}
