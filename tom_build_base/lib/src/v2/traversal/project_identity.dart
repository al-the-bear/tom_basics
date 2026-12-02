/// The rules of a project's identity: its short id (`project_id` of
/// `buildkit.yaml`), its listed name and the custom natures it declares
/// (`natures:`). `buildkit :projects --check-ids` reports what breaks them;
/// issuekit and the other tools take ids by the same rule.
library;

/// A project id: 2 to 8 upper-case letters and digits, starting with a
/// letter (`BB`, `D4G`, `TODOM`).
final RegExp projectIdPattern = RegExp(r'^[A-Z][A-Z0-9]{1,7}$');

/// A custom nature: lower-case letters, digits and hyphens, starting with a
/// letter (`tom-framework`, `tom-flutter`).
final RegExp customNaturePattern = RegExp(r'^[a-z][a-z0-9-]*$');

/// Every nature name buildkit detects itself (`natureName`); a custom nature
/// may not take one of them.
const Set<String> detectedNatureNames = {
  'flutter',
  'dart_console',
  'dart_package',
  'dart',
  'typescript',
  'javascript',
  'python',
  'java',
  'go',
  'rust',
  'scala',
  'c',
  'cpp',
  'git',
  'buildkit',
  'build_runner',
  'vscode_extension',
  'workspace_root',
};

/// Null when [id] is a valid project id ([projectIdPattern]), else why not.
String? projectIdError(String id) {
  if (projectIdPattern.hasMatch(id)) return null;
  if (id.isEmpty) return 'the id is empty';
  if (id.length < 2 || id.length > 8) {
    return '`$id` has ${id.length} characters; an id has 2 to 8';
  }
  if (!RegExp(r'^[A-Za-z]').hasMatch(id)) {
    return '`$id` does not start with a letter';
  }
  if (id != id.toUpperCase()) {
    return '`$id` is not upper-case (A-Z and 0-9 only)';
  }
  return '`$id` holds characters other than A-Z and 0-9';
}

/// Null when [name] is a valid project name: not empty and not among
/// [others] (the names of the other projects); else why not.
String? projectNameError(String name, Iterable<String> others) {
  if (name.trim().isEmpty) return 'the name is empty';
  if (others.contains(name)) {
    return '`$name` is the name of more than one project';
  }
  return null;
}

/// Null when [nature] is a valid custom nature: it matches
/// [customNaturePattern] and is no nature buildkit detects itself
/// ([detectedNatureNames]); else why not.
String? customNatureError(String nature) {
  if (!customNaturePattern.hasMatch(nature)) {
    return '`$nature` breaks the pattern ^[a-z][a-z0-9-]*\$';
  }
  if (detectedNatureNames.contains(nature)) {
    return '`$nature` is a nature buildkit detects itself';
  }
  return null;
}
