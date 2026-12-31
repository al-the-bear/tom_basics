// A small object model in the vocabulary of tom_om_generator_base: a todo
// file, a journal and a lease table, the shapes the POM describes, and a
// fleet setup with the value keywords (minimum, lengths, element counts), and
// a schedule with alternatives and a union type, items with conditional
// rules, and settings with maps, constants and Markdown text.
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
@StoredIn('quests/{quest}/todos.{quest}.todo.yaml', name: 'own')
@StoredIn('quests/{quest}/todos-archived.{quest}.todo.yaml', name: 'archived')
@StoredIn(
  'quests/{quest}/session-todo.{host}.{quest}.todo.yaml',
  name: 'session',
  tracked: false,
)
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

/// A queue's settings: running state written by read-modify-write.
@StoredIn('quests/{quest}/config/queue-settings.{run}.yaml', tracked: false)
@WriteDiscipline(WriteMode.lockedRevision)
class QueueSettings {
  /// Whether the queue sends by itself.
  bool? autoSend;
}

/// A fleet setup: the hosts a workspace is cloned on.
@StoredIn('.tom/fleet.yaml', base: PathBase.tomRoot)
@WriteDiscipline(WriteMode.documentEdit)
class FleetSetup {
  /// The format version.
  @Field(required: true, minimum: 1, maximum: 9)
  int version = 1;

  /// The hosts.
  @Field(required: true, minItems: 1, maxItems: 16)
  List<FleetHost> hosts = [];
}

/// One host of a fleet: a record inside the setup.
class FleetHost {
  /// The root folder.
  @Field(required: true, minLength: 1, maxLength: 200)
  String root = '';

  /// The names the host answers to.
  @Field(
    minItems: 1,
    itemMinLength: 1,
    itemMaxLength: 63,
    pattern: r'^[A-Za-z0-9.-]*$',
  )
  List<String>? hostnames;

  /// The roles it plays: each one of the values.
  @Field(values: ['build', 'ai'])
  List<String>? roles;

  /// The share of the work it takes.
  @Field(minimum: 0.5)
  double? weight;
}

/// A reference by path.
class PathRef {
  /// The path.
  @Field(required: true)
  String path = '';

  /// What it is.
  String? label;
}

/// A reference by URL.
class UrlRef {
  /// The URL.
  @Field(required: true, type: 'uri')
  String url = '';

  /// What it is.
  String? label;
}

/// A schedule: alternatives and a union type.
@StoredIn('schedules.yaml')
@WriteDiscipline(WriteMode.documentEdit)
class Schedule {
  /// The day of the month: a number or the last day.
  @Field(required: true)
  @OneOf([Shape.integer(minimum: 1, maximum: 31), Shape.constant('last')])
  Object day = 1;

  /// What it refers to: a path or a URL.
  @OneOf([PathRef, UrlRef])
  Object? reference;

  /// The statuses it sets: one, or a list.
  @AnyOf([TodoStatus, Shape.listOf(TodoStatus)])
  Object? sets;

  /// More references, each a path or a URL.
  @OneOf([PathRef, UrlRef])
  List<Object> more = [];

  /// A free body: an object or a string.
  @UnionOf([JsonType.object, JsonType.string])
  Object? body;
}

/// The kinds of an item.
enum ItemType {
  /// An issue.
  issue,

  /// A mail.
  mail,

  /// A note.
  note,
}

/// An item with conditional rules: its id form by its kinds, the fields a
/// mail and a closed item require, and no `ref` on a full item.
@StoredIn('items.yaml')
@WriteDiscipline(WriteMode.documentEdit)
@When.contains(
  'itemTypes',
  'issue',
  then: [Require.pattern('id', r'^[A-Z]+-[a-z]+$')],
  otherwise: [Require.pattern('id', r'^[a-z][a-z0-9_-]*$')],
)
@When.contains('itemTypes', ItemType.mail, then: [Require.present('mailTo')])
@When.equals(
  'state',
  'closed',
  then: [Require.present('closedOn')],
  otherwise: [Require.absent('closedOn')],
)
@When.present('ref', refuse: true)
class Item {
  /// The id.
  @Field(required: true)
  String id = '';

  /// Its kinds.
  @Field(key: 'item_types')
  List<ItemType> itemTypes = [];

  /// Its state.
  String? state;

  /// When it was closed.
  @Field(key: 'closed_on')
  String? closedOn;

  /// Whom a mail goes to.
  @Field(key: 'mail_to')
  String? mailTo;

  /// A pointer entry's reference; never on a full item.
  String? ref;
}

/// A pointer entry: an item kept in another file.
class ItemPointer {
  /// The item's id.
  @Field(required: true)
  String id = '';

  /// Where the item is.
  @Field(required: true)
  String ref = '';
}

/// A list of items: an entry with `ref` is a pointer, any other a full item.
@StoredIn('item_lists.yaml')
@WriteDiscipline(WriteMode.documentEdit)
class ItemList {
  /// The entries.
  @When.present('ref', thenIs: ItemPointer, elseIs: Item)
  List<Object> items = [];
}

/// Settings: maps whose keys are data, constants and Markdown text.
@StoredIn('settings.yaml')
@WriteDiscipline(WriteMode.documentEdit)
class Settings {
  /// The choice per aspect: a choice, or a list of added choices.
  @Field(keyPattern: r'^[a-z][a-z_]*$')
  @OneOf([
    Shape.string(pattern: r'^[^+]'),
    Shape.listOf(Shape.string(pattern: r'^\+')),
  ])
  Map<String, Object> guidelines = {};

  /// Variables by name: strings, numbers or booleans.
  @UnionOf([JsonType.string, JsonType.number, JsonType.boolean])
  Map<String, Object>? values;

  /// Counts by name.
  Map<String, int> counts = {};

  /// Decisions by id.
  Map<String, TodoDecision>? decisions;

  /// The last day of the month, always.
  @Field(constValue: 'last')
  String? day;

  /// The status a settled record has.
  @Field(constValue: TodoStatus.completed)
  TodoStatus? status;

  /// Notes, in Markdown.
  @Field(mediaType: 'text/markdown')
  String? notes;
}
