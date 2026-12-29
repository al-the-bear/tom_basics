// A small object model in the vocabulary of tom_om_generator_base: a todo
// file, a journal and a lease table, the shapes the POM describes.
import 'package:tom_om_generator_base/annotations.dart';

/// The model's root: its name and format major.
@ObjectModel('sample_pom', formatMajor: 16)
class SampleModel {}

/// The status of a todo record.
enum TodoStatus {
  /// Not started.
  notStarted,

  /// Completed.
  completed,
}

/// A todo record, as the todo files store it.
@StoredIn('quests/{quest}/todos.{quest}.todo.yaml')
@WriteDiscipline(WriteMode.documentEdit)
@SchemaIdentity(
  'https://raw.githubusercontent.com/al-the-bear/tom_binaries/main/schemas/todo/1.3/todo.schema.json',
  version: '1.3',
)
@Targets([LanguageTarget.typescript, LanguageTarget.schema])
@Open()
class TodoRecord {
  /// The todo's id.
  @Field(required: true, pattern: r'^[a-z][A-Za-z0-9_-]*$')
  String id = '';

  /// The status.
  @Field(defaultValue: TodoStatus.notStarted)
  TodoStatus status = TodoStatus.notStarted;

  /// The todos this one waits for, `<quest>/<id>` across quests.
  @Field(key: 'blocked_by')
  @RefersTo(TodoRecord, crossQuest: true)
  List<String> blockedBy = [];

  /// The todos waiting for this one, written from their `blocked_by`.
  @InverseOf('blockedBy')
  List<String> blocking = [];

  /// When it was created.
  @Field(type: 'date', doc: 'The creation date, YYYY-MM-DD.')
  String? created;

  /// The priority.
  @Field(values: ['low', 'medium', 'high'], defaultValue: 'medium')
  String? priority;

  /// The decisions it needs.
  List<TodoDecision> decisions = [];
}

/// A decision of a todo: a record inside another, not stored on its own.
class TodoDecision {
  /// What is to be decided.
  String summary = '';
}

/// One entry of a host trail, a Markdown journal.
@StoredIn('quests/{quest}/history/trail.{host}.md',
    format: FileFormat.markdownEntries)
@WriteDiscipline(WriteMode.appendOnlyPerHost)
class TrailEntry {
  /// The entry's title line.
  String title = '';
}

/// The lease table of a repository: the content of a git ref.
@StoredIn('refs/tom-leases/table',
    base: PathBase.tomRoot, format: FileFormat.gitRef, tracked: false)
@WriteDiscipline(WriteMode.gitCompareAndSwap)
class LeaseTable {
  /// The leases.
  List<String> leases = [];
}
