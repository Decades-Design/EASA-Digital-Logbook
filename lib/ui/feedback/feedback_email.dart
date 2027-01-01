import '../../brand.dart';

/// Where feedback goes. Pilots see it.
const feedbackAddress = 'giacomo.dellepiane@pm.me';

enum FeedbackKind {
  problem(
    title: 'Report a problem',
    detail: 'Something broke or looks wrong. Adds details about your device',
    subject: '[$appName problem]',
    questions: [
      'What were you doing?',
      'What happened, and what did you expect?',
    ],
    invitesScreenshot: true,
  ),
  rule(
    title: 'Report a mistake in a rule',
    detail: 'Adds your licences and ratings, which you can delete',
    subject: '[$appName rule]',
    questions: [
      'Which rule or screen?',
      'What does the app say, and what should it say?',
      'Where is that in the regulation, if you know?',
    ],
    invitesScreenshot: true,
  ),
  improvement(
    title: 'Suggest an improvement',
    detail: 'A new feature, or a better way to do something',
    subject: '[$appName suggestion]',
    questions: ['What would you like to do?', 'How do you manage it today?'],
  ),
  other(
    title: 'Something else',
    detail: 'A question, or anything you want to tell us',
    subject: '[$appName feedback]',
    questions: [],
  );

  const FeedbackKind({
    required this.title,
    required this.detail,
    required this.subject,
    required this.questions,
    this.invitesScreenshot = false,
  });

  final String title;
  final String detail;

  /// Starts with the kind, so that an inbox can sort by it.
  final String subject;
  final List<String> questions;
  final bool invitesScreenshot;
}

/// What the app adds under the questions. PRIVACY.md lists all of it: change
/// that too. Never names, licence numbers, flights, or what identifies the
/// exact device.
class FeedbackDetails {
  const FeedbackDetails({
    required this.app,
    required this.runsOn,
    this.technical = const {},
    this.licences = const [],
  });

  /// The name and version.
  final String app;

  /// "Android phone".
  final String runsOn;

  /// Only in a [FeedbackKind.problem].
  final Map<String, String> technical;

  /// Only in a [FeedbackKind.rule].
  final List<String> licences;
}

String feedbackBody(FeedbackKind kind, FeedbackDetails details) => [
  if (kind.questions.isEmpty) '\n\n',
  for (final question in kind.questions) '$question\n\n\n',
  if (kind.invitesScreenshot)
    'You can attach a screenshot. Check first whether it shows your flights.\n',
  if (kind == FeedbackKind.rule) ...[
    '--- Your licences and ratings ---',
    'They help us find the mistake. Delete them if you prefer.\n',
    if (details.licences.isEmpty) 'None added yet',
    ...details.licences,
    '',
  ],
  if (kind == FeedbackKind.problem) ...[
    '--- Technical information ---',
    'Please don’t delete this, but check that it’s right.\n',
    'App: ${details.app}',
    for (final MapEntry(:key, :value) in details.technical.entries)
      '$key: $value',
  ] else
    '${details.app}, ${details.runsOn}',
].join('\n');

Uri feedbackEmail(FeedbackKind kind, String body) => Uri.parse(
  // Not `queryParameters`, which writes a space as "+". Email apps show the
  // "+".
  'mailto:$feedbackAddress'
  '?subject=${Uri.encodeComponent(kind.subject)}'
  '&body=${Uri.encodeComponent(body.replaceAll('\n', '\r\n'))}',
);
