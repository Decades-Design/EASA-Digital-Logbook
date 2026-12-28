import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../theme/app_colors.dart';
import '../widgets/neu.dart';

/// PRIVACY.md, the same file that the Google Play page links to. Google wants
/// the policy in the app as well as on the web.
class PrivacyPolicyScreen extends StatefulWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  State<PrivacyPolicyScreen> createState() => _PrivacyPolicyScreenState();
}

class _PrivacyPolicyScreenState extends State<PrivacyPolicyScreen> {
  final _policy = rootBundle.loadString('PRIVACY.md');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PushedScreenBar(title: 'Privacy policy'),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                child: FutureBuilder(
                  future: _policy,
                  builder: (context, snapshot) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _blocks(context, snapshot.data ?? ''),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The few kinds of Markdown that PRIVACY.md uses: `## ` headings, `- ` items
/// and paragraphs, each on one line. The bar already shows the `# ` title.
List<Widget> _blocks(BuildContext context, String markdown) {
  final style = Theme.of(
    context,
  ).textTheme.bodyMedium?.copyWith(color: context.inkTiers.muted);
  return [
    for (final line in markdown.split('\n').map((line) => line.trim()))
      if (line.startsWith('## '))
        SectionCaps(
          line.substring(3).toUpperCase(),
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        )
      else if (line.isNotEmpty && !line.startsWith('# '))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            line.startsWith('- ') ? '•  ${line.substring(2)}' : line,
            style: style,
          ),
        ),
  ];
}
