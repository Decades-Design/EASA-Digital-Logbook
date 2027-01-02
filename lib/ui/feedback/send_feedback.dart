import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../brand.dart';
import '../../domain/currency/applicable_rules.dart';
import '../jurisdiction_display.dart';
import '../preferences/app_preferences.dart';
import '../providers/database_provider.dart';
import '../providers/pilot_profile_providers.dart';
import '../settings/pilot_record_screen.dart'
    show licenceLevelLabelsOf, notHeldYetLabel;
import '../widgets/adaptive.dart';
import '../widgets/app_sheet.dart';
import '../widgets/neu.dart';
import 'feedback_email.dart';
import 'last_error.dart';
import 'phone.dart' if (dart.library.js_interop) 'phone_web.dart';

/// Asks what kind of feedback it is, then opens an email for it.
Future<void> sendFeedback(BuildContext context, WidgetRef ref) async {
  final kind = await showAppSheet<FeedbackKind>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => const _KindSheet(),
  );
  if (kind == null || !context.mounted) return;
  final details = await _details(context, ref, kind);
  final body = feedbackBody(kind, details);
  if (await openEmail(feedbackEmail(kind, body)) || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _WriteYourselfDialog(body: body),
  );
}

Future<FeedbackDetails> _details(
  BuildContext context,
  WidgetRef ref,
  FeedbackKind kind,
) async {
  final platform = switch (defaultTargetPlatform) {
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.android => 'Android',
    final other => other.name,
  };
  final tablet = context.isTablet;
  final runsOn = kIsWeb
      ? 'browser'
      : '$platform ${tablet ? 'tablet' : 'phone'}';
  final technical = kind == FeedbackKind.problem
      ? _technical(context, ref)
      : const <String, String>{};
  final app = await PackageInfo.fromPlatform();
  final source = switch (app.installerStore) {
    _ when kIsWeb => '',
    'com.android.vending' => ', from Google Play',
    'com.apple.testflight' => ', from TestFlight',
    // What an iPhone also says of a copy that Xcode installed.
    'com.apple' => ', from the App Store or Xcode',
    final store => ', installed from ${store ?? 'a file'}',
  };
  return FeedbackDetails(
    app:
        '$appName ${app.version} (${app.buildNumber})'
        '${kind == FeedbackKind.problem ? source : ''}',
    runsOn: runsOn,
    technical: kind == FeedbackKind.problem
        ? {...await describeDevice(), ...technical}
        : const {},
    licences: kind == FeedbackKind.rule ? await _licences(ref) : const [],
  );
}

Map<String, String> _technical(BuildContext context, WidgetRef ref) {
  final view = View.of(context);
  final size = view.physicalSize / view.devicePixelRatio;
  final dark = Theme.of(context).brightness == Brightness.dark;
  final followsDevice = ref.read(themeModeProvider) == ThemeMode.system;
  final offset = DateTime.now().timeZoneOffset;
  final minutes = offset.inMinutes.abs();
  return {
    'Screen': [
      '${size.width.round()} x ${size.height.round()}',
      switch ((context.isWebsite, context.isTablet)) {
        (true, final wide) => '${wide ? 'wide' : 'narrow'} layout',
        (false, final tablet) => '${tablet ? 'tablet' : 'phone'} layout',
      },
      size.width > size.height ? 'on its side' : 'upright',
    ].join(', '),
    'Text size':
        '${(MediaQuery.textScalerOf(context).scale(16) / 16 * 100).round()}%',
    'Theme':
        '${dark ? 'dark' : 'light'}'
        '${followsDevice ? ', follows the device' : ''}',
    'Language and time zone':
        '${view.platformDispatcher.locale.toLanguageTag()}, '
        'UTC${offset.isNegative ? '-' : '+'}${minutes ~/ 60}'
        '${minutes % 60 == 0 ? '' : ':${minutes % 60}'}',
    'Database version': '${ref.read(databaseProvider).schemaVersion}',
    'Last error':
        lastError(ref.read(sharedPreferencesProvider)) ?? 'none recorded',
  };
}

/// Each licence on a line, without its number.
Future<List<String>> _licences(WidgetRef ref) async {
  final ratings = await ref.read(heldRatingsProvider.future);
  return [
    for (final licence in await ref.read(licencesProvider.future))
      [
        '${jurisdictionLabels[licence.jurisdictionId] ?? licence.jurisdictionId}:',
        [
          ?licenceLevelLabelsOf(licence.jurisdictionId)[licence.level],
          if (!licence.held) notHeldYetLabel,
          if (licence.basedOnJurisdictionId case final basis?)
            'based on ${jurisdictionLabels[basis] ?? basis}',
          ?switch (ratingSummary(ratings, licence.jurisdictionId)) {
            '' => licence.held ? 'no ratings yet' : null,
            final summary => summary,
          },
        ].join(', '),
      ].join(' '),
  ];
}

class _KindSheet extends StatelessWidget {
  const _KindSheet();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Send feedback',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          const Text(
            'Each of these opens an email. You can read and change all of it '
            'before you send it.',
          ),
          for (final kind in FeedbackKind.values) ...[
            const SizedBox(height: 14),
            NeuCard(
              radius: 18,
              onTap: () => Navigator.of(context).pop(kind),
              child: NeuRowContent(
                title: kind.title,
                subtitle: kind.detail,
                chevron: true,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// For a pilot whose email app didn't open, or may not have.
class _WriteYourselfDialog extends StatefulWidget {
  const _WriteYourselfDialog({required this.body});

  final String body;

  @override
  State<_WriteYourselfDialog> createState() => _WriteYourselfDialogState();
}

class _WriteYourselfDialogState extends State<_WriteYourselfDialog> {
  String? _copied;

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _copied = text);
  }

  @override
  Widget build(BuildContext context) {
    Widget copyButton(String what, String text) => TextButton(
      onPressed: () => _copy(text),
      child: Text(_copied == text ? 'Copied' : 'Copy $what'),
    );
    return AlertDialog(
      scrollable: true,
      title: const Text('Send feedback'),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('If no email opened, write to:'),
          SizedBox(height: 8),
          SelectableText(feedbackAddress),
          SizedBox(height: 8),
          Text('Copy the text too, and paste it into your email.'),
        ],
      ),
      actions: [
        copyButton('address', feedbackAddress),
        copyButton('text', widget.body),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
