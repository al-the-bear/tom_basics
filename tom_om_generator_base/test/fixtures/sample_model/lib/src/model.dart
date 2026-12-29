import 'annotations.dart';
import 'opaque.dart';

/// The state a todo is in.
enum TodoState {
  /// Not started yet.
  open,

  /// Being worked on.
  active,

  done,
}

/// A base class whose documented field a subclass re-declares.
class Base {
  /// The identifier of the record.
  String id = '';
}

/// A todo record.
@Stored('_ai/quests/{quest}/todos.{quest}.todo.yaml', tracked: true)
@Holder({'kind': Format.json, 'note': 'x', 'n': 2})
@Marker()
class Todo extends Base {
  @override
  String id = '';

  /// The title.
  @Holder(Pattern(r'^\S', note: 'no leading space'))
  String title = '';

  /// The priority, if set.
  int? priority;

  /// The state.
  TodoState state = TodoState.open;

  /// The tags.
  List<String> tags = [];

  /// The states it went through.
  List<TodoState> history = [];

  /// The decisions to take.
  @RefersTo(Decision)
  List<Decision> decisions = [];

  /// Who filed it.
  Person? filedBy;

  /// Free text the model does not expand.
  Prose notes = Prose();

  /// The counter of the class, not a field of an instance.
  static int counter = 0;
}

/// A decision of a todo.
class Decision {
  /// What is to be decided.
  String summary = '';
}

/// A person.
class Person {
  /// The name.
  String name = '';
}
