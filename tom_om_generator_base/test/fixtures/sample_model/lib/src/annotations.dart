/// The fixture's annotations: what a model package declares for itself.
library;

/// Marks a class stored in a file.
class Stored {
  /// A class stored in [path], in [format].
  const Stored(this.path, {this.format = Format.yaml, this.tracked = true});

  /// Where the file lives.
  final String path;

  /// The file format.
  final Format format;

  /// Whether the file is under version control.
  final bool tracked;
}

/// The formats a stored class may have.
enum Format {
  /// YAML.
  yaml,

  /// JSON.
  json,
}

/// Names the class a field refers to.
class RefersTo {
  /// A reference to [target].
  const RefersTo(this.target);

  /// The referred class.
  final Type target;
}

/// A rule object the model's rules serialize as a JSON object.
class Pattern {
  /// A pattern [regex] with an optional [note].
  const Pattern(this.regex, {this.note, this.strict = false});

  /// The regular expression.
  final String regex;

  /// Why the pattern holds.
  final String? note;

  /// Whether a mismatch is an error.
  final bool strict;
}

/// Holds any constant value.
class Holder {
  /// A holder of [value].
  const Holder(this.value);

  /// The held value.
  final Object? value;
}

/// A marker without arguments.
class Marker {
  /// The marker.
  const Marker();
}
