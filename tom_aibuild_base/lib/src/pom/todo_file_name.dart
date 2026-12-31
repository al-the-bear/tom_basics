/// What a todo file's name says: its kind, whether it is a live file or an
/// `-archived` / `-deleted` sibling, its quest and (an issue file) its
/// product. The same reading as the TypeScript API's `todoFileNameOf`, so
/// both sides sort a file into the same kind.
library;

import 'package:path/path.dart' as p;

/// The suffix of every todo file.
const kTodoFileSuffix = '.todo.yaml';

/// The kinds of todo file, by the location names of the model definition's
/// `TodoFile`.
enum PomTodoFileKind {
  /// `todos.<quest>.todo.yaml`: the quest's own file.
  own,

  /// Any other `*.todo.yaml` of a quest folder: a topic file.
  topic,

  /// `todos-archived.<quest>.todo.yaml`.
  archived,

  /// `todos-deleted.<quest>.todo.yaml`.
  deleted,

  /// `todos-suggested.<quest>.todo.yaml`: suggestions the user reviews.
  suggested,

  /// `session-todos.todo.yaml` of a session folder.
  session,

  /// `candidates.<quest>.todo.yaml`: a product's candidates.
  candidates,

  /// `issues.<quest>.todo.yaml` or `issues.<product>.<quest>.todo.yaml`.
  issueItems,

  /// `workspace.todo.yaml` of a workspace folder.
  workspace,
}

/// Whether a file holds live todos or is an `-archived` / `-deleted`
/// sibling.
enum PomTodoSibling {
  /// A live file.
  live,

  /// An `-archived` sibling.
  archived,

  /// A `-deleted` sibling.
  deleted,
}

/// What a todo file's name says.
class PomTodoFileName {
  /// The name's [kind], [sibling] state, [quest] and [product].
  const PomTodoFileName({
    required this.kind,
    required this.sibling,
    this.quest,
    this.product,
  });

  /// The kind of file.
  final PomTodoFileKind kind;

  /// Whether it is a live file or a sibling.
  final PomTodoSibling sibling;

  /// The quest the name carries (`todos.<quest>.todo.yaml`), or null (a
  /// topic, session or workspace file).
  final String? quest;

  /// The product of a product's issue file
  /// (`issues.<product>.<quest>.todo.yaml`), or null.
  final String? product;

  /// Whether the file belongs to the live corpus the `blocking` relation
  /// and the guard read: a live file that is no suggestion.
  bool get isLiveCorpus =>
      sibling == PomTodoSibling.live && kind != PomTodoFileKind.suggested;

  /// What the name of [fileName] (a base name or a path) says. The sibling
  /// suffix is on the first dot-segment (`todos-archived.<quest>.todo.yaml`,
  /// `candidates-deleted.<quest>.todo.yaml`); the own file's siblings are the
  /// kinds [PomTodoFileKind.archived] and [PomTodoFileKind.deleted]; every
  /// other kind keeps its kind and says its sibling.
  static PomTodoFileName of(String fileName) {
    final base = p.basename(fileName);
    final stem = base.endsWith(kTodoFileSuffix)
        ? base.substring(0, base.length - kTodoFileSuffix.length)
        : base;
    final segments = stem.split('.');
    var first = segments.first;
    var sibling = PomTodoSibling.live;
    for (final s in [PomTodoSibling.archived, PomTodoSibling.deleted]) {
      if (first.endsWith('-${s.name}')) {
        sibling = s;
        first = first.substring(0, first.length - s.name.length - 1);
      }
    }
    final rest = segments.skip(1).toList();
    final quest = rest.isEmpty ? null : rest.last;
    PomTodoFileName named(PomTodoFileKind kind, [String? product]) =>
        PomTodoFileName(
          kind: kind,
          sibling: sibling,
          quest: quest,
          product: product,
        );
    if (rest.isEmpty && first == 'workspace') {
      return PomTodoFileName(kind: PomTodoFileKind.workspace, sibling: sibling);
    }
    if (rest.isEmpty && first == 'session-todos') {
      return PomTodoFileName(kind: PomTodoFileKind.session, sibling: sibling);
    }
    if (first == 'todos' && rest.length == 1) {
      return named(switch (sibling) {
        PomTodoSibling.live => PomTodoFileKind.own,
        PomTodoSibling.archived => PomTodoFileKind.archived,
        PomTodoSibling.deleted => PomTodoFileKind.deleted,
      });
    }
    if (first == 'todos-suggested' && rest.length == 1) {
      return named(PomTodoFileKind.suggested);
    }
    if (first == 'candidates' && rest.length == 1) {
      return named(PomTodoFileKind.candidates);
    }
    if (first == 'issues' && (rest.length == 1 || rest.length == 2)) {
      return named(
        PomTodoFileKind.issueItems,
        rest.length == 2 ? rest[0] : null,
      );
    }
    return PomTodoFileName(kind: PomTodoFileKind.topic, sibling: sibling);
  }

  @override
  String toString() =>
      '${kind.name}/${sibling.name}${quest == null ? '' : ' $quest'}'
      '${product == null ? '' : ' ($product)'}';
}
