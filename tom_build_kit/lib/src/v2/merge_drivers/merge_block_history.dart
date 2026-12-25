/// `ai-block-history`: the block merge of `compacted_history.md` (the port of
/// `blockHistory.ts`). Blocks `<!-- tom:block created="…" modified="…" -->`
/// … `<!-- /tom:block -->` are grouped by `created`; a collision keeps the
/// larger `modified`; sorted by `created`. An unterminated block fails (git's
/// conflict markers).
library;

import 'merge_common.dart';

final _blockOpen = RegExp(
  r'<!--\s*tom:block\s+created="([^"]+)"\s+modified="([^"]+)"\s*-->',
  unicode: true,
);
final _blockClose = RegExp(r'<!--\s*\/tom:block\s*-->', unicode: true);

class _Block {
  _Block(this.created, this.modified, this.body);
  final String created;
  final String modified;
  final String body;
}

class _Unterminated implements Exception {
  _Unterminated(this.message);
  final String message;
}

List<_Block> _parseBlocks(String text) {
  final out = <_Block>[];
  var pos = 0;
  while (pos < text.length) {
    final open = _blockOpen.firstMatch(text.substring(pos));
    if (open == null) return out;
    final openAt = pos + open.start;
    final openEnd = pos + open.end;
    final close = _blockClose.firstMatch(text.substring(openEnd));
    if (close == null) {
      throw _Unterminated(
        'ai-block-history: unterminated block starting at offset $openAt; '
        'ours/theirs may be malformed.',
      );
    }
    final closeAt = openEnd + close.start;
    out.add(
      _Block(
        open[1]!,
        open[2]!,
        stripNewlines(text.substring(openEnd, closeAt)),
      ),
    );
    pos = openEnd + close.end;
  }
  return out;
}

String _serialise(List<_Block> blocks) =>
    '${blocks.map((b) => '<!-- tom:block created="${b.created}" '
        'modified="${b.modified}" -->\n${b.body}\n<!-- /tom:block -->').join('\n\n')}\n';

/// The driver.
MergeOutcome mergeBlockHistory(MergeSides sides) {
  final List<_Block> ours;
  final List<_Block> theirs;
  try {
    ours = _parseBlocks(sides.ours ?? '');
    theirs = _parseBlocks(sides.theirs ?? '');
  } on _Unterminated catch (e) {
    return MergeFail(e.message);
  }
  final byCreated = <String, _Block>{};
  for (final b in [...ours, ...theirs]) {
    final existing = byCreated[b.created];
    if (existing == null || pyCompare(b.modified, existing.modified) > 0) {
      byCreated[b.created] = b;
    }
  }
  final order = byCreated.keys.toList()..sort(pyCompare);
  return MergeMerged(_serialise([for (final c in order) byCreated[c]!]));
}
