import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/currency/currency_rule_loader.dart';
import '../currency/rule_asset_paths.dart';

/// Every shipped currency rule, parsed once. `cache: false` — see
/// `jurisdictionRegistryProvider`'s own note on why.
final currencyRuleLoaderProvider = FutureProvider<CurrencyRuleLoader>((
  ref,
) async {
  return CurrencyRuleLoader.fromYaml(
    await Future.wait([
      for (final path in ruleAssetPaths)
        rootBundle.loadString(path, cache: false),
    ]),
  );
});
