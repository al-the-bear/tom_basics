/// `tom_attention` — post an item to the Needs attention tab of the Tom AI
/// Q&A editor from a script, and wait for the user's reaction.
///
/// Run `tom_attention --help` for usage. The library behind it is
/// `TomAttention` (package:tom_build_base).
library;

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
