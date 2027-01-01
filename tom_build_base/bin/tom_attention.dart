/// `tom_attention` — post an item to the Needs attention tab of the Tom AI
/// Q&A editor from a script, and wait for the user's reaction.
///
/// Run `tom_attention --help` for usage. The store behind it is kept here,
/// unexported, only for this binary until the merge of the agentkit
/// migration (decision BP-6), which retires it; the store of record is the
/// POM's `AttentionStore` (tom_aibuild_base `pom.dart`).
library;

import 'package:tom_build_base/src/attention/attention_tool.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

Future<void> main(List<String> args) async {
  await runWithConsoleMarkdown(() async {
    final runner = ToolRunner(
      tool: tomAttentionTool,
      executors: createTomAttentionExecutors(),
    );
    await runner.runToCompletion(ToolRunner.normalizeArgs(args));
  });
}
