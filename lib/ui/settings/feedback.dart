import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../brand.dart';
import 'open_email.dart' if (dart.library.js_interop) 'open_email_web.dart';

/// Where feedback goes. Pilots see it.
const feedbackAddress = 'giacomo.dellepiane@pm.me';

/// The email a pilot starts from. It holds the app's version and what it runs
/// on, and must never hold anything from the logbook: PRIVACY.md says so.
Uri feedbackEmail(PackageInfo app) {
  final platform = kIsWeb
      ? 'in a browser'
      : 'on ${switch (defaultTargetPlatform) {
          TargetPlatform.iOS => 'iOS',
          TargetPlatform.android => 'Android',
          final other => other.name,
        }}';
  const subject = '$appName feedback';
  final body = '$appName ${app.version} (${app.buildNumber}) $platform\r\n\r\n';
  // Not `queryParameters`, which writes a space as "+". Email apps show the "+".
  return Uri.parse(
    'mailto:$feedbackAddress'
    '?subject=${Uri.encodeComponent(subject)}'
    '&body=${Uri.encodeComponent(body)}',
  );
}

/// Opens [feedbackEmail], or shows the address where that may not have worked.
Future<void> sendFeedback(BuildContext context, PackageInfo app) async {
  if (await openEmail(feedbackEmail(app)) || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('Send feedback'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('If no email opened, write to:'),
          const SizedBox(height: 8),
          const SelectableText(feedbackAddress),
          const SizedBox(height: 8),
          Text('Please mention version ${app.version} (${app.buildNumber}).'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(const ClipboardData(text: feedbackAddress));
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Copy address'),
        ),
      ],
    ),
  );
}
