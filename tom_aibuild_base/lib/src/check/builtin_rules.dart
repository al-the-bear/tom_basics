/// The rules `buildkit :check` runs, in id order.
library;

import 'rule.dart';
import 'rules/schemas_fresh_rule.dart';

/// Every rule of the workspace tooling.
const List<CheckRule> builtinRules = [SchemasFreshRule()];
