/// Declared natures: a nature a chained tool (or the workspace) declares in
/// YAML instead of code — a name and the tests that detect it in a project
/// folder. tom_build_base detects a declared nature like a standard one:
/// `--nature` selects by it, [natureName] and the project listing name it,
/// and a tool restricts its runs to it (`works_with_natures`).
///
/// ```yaml
/// natures:
///   d4rt:
///     description: D4rt bridge generation is configured
///     when:
///       - buildkit: d4rtgen
///   orm:
///     when:
///       - dependency: sqlalchemy          # pyproject.toml, requirements.txt
///       - key: tool.orm
///         in: pyproject.toml
///       - file: '*.orm.yaml'
///         pattern: '^entities:'
/// ```
///
/// A nature holds when **any** entry of `when:` holds; an entry holds when
/// **all** its tests hold. Where natures are declared and which declaration
/// wins: [NatureRegistry].
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../fs_folder.dart';
import '../run_folder.dart';
import '../../traversal/project_identity.dart'
    show customNaturePattern, detectedNatureNames;

/// A declaration that does not read: its message names where it is and what
/// is wrong.
class NatureDeclarationException extends FormatException {
  NatureDeclarationException(super.message);
}

/// One entry of a declaration's `when:` list: the tests it holds, all of
/// which must hold.
class NatureCondition {
  /// `buildkit:` — a key or key path (`a.b`) of the folder's `buildkit.yaml`.
  final String? buildkit;

  /// `file:` — a file or glob in the folder (wildcards in the last path
  /// segment only, e.g. `*.csproj`, `lib/*.g.dart`).
  final String? file;

  /// `pattern:` — a regular expression (multi-line) the content of the
  /// `file:` (one of the files the glob matches) or of the `in:` file
  /// matches.
  final String? pattern;

  /// `key:` — a key path present in the `in:` file (YAML, JSON or TOML, by
  /// its extension).
  final String? key;

  /// `in:` — the file `key:` (and `pattern:`) is read in.
  final String? inFile;

  /// `dependency:` — a dependency the project declares in its manifest, in
  /// any language ([projectDependencies]).
  final String? dependency;

  const NatureCondition({
    this.buildkit,
    this.file,
    this.pattern,
    this.key,
    this.inFile,
    this.dependency,
  });

  static const _keys = {
    'buildkit',
    'file',
    'pattern',
    'key',
    'in',
    'dependency',
  };

  /// The condition [yaml] (a map) describes; [where] names it in errors.
  factory NatureCondition.parse(Object? yaml, String where) {
    if (yaml is! Map) {
      throw NatureDeclarationException(
        '$where: an entry of when: is a map of tests (buildkit, file, '
        'pattern, key, in, dependency), not "$yaml"',
      );
    }
    final unknown = yaml.keys.map((k) => '$k').where((k) => !_keys.contains(k));
    if (unknown.isNotEmpty) {
      throw NatureDeclarationException(
        '$where: unknown test ${unknown.join(', ')} (the tests are '
        '${_keys.join(', ')})',
      );
    }
    String? text(String key) {
      final value = yaml[key];
      if (value == null) return null;
      if (value is Map || value is List || '$value'.trim().isEmpty) {
        throw NatureDeclarationException('$where: $key: takes one text');
      }
      return '$value'.trim();
    }

    final condition = NatureCondition(
      buildkit: text('buildkit'),
      file: text('file'),
      pattern: text('pattern'),
      key: text('key'),
      inFile: text('in'),
      dependency: text('dependency'),
    );
    if (condition.key != null && condition.inFile == null) {
      throw NatureDeclarationException('$where: key: needs in: (the file)');
    }
    if (condition.inFile != null && condition.key == null) {
      throw NatureDeclarationException(
        '$where: in: names the file of key:; a file alone is file:',
      );
    }
    if (condition.pattern != null &&
        condition.file == null &&
        condition.inFile == null) {
      throw NatureDeclarationException(
        '$where: pattern: needs file: or in: (the file it is matched in)',
      );
    }
    if (condition.file != null && condition.file!.contains('**')) {
      throw NatureDeclarationException(
        '$where: file: takes wildcards in its last segment only, not **',
      );
    }
    if (condition.pattern != null) {
      try {
        RegExp(condition.pattern!);
      } on FormatException catch (e) {
        throw NatureDeclarationException(
          '$where: pattern: is no regular expression: ${e.message}',
        );
      }
    }
    if (condition.buildkit == null &&
        condition.file == null &&
        condition.key == null &&
        condition.dependency == null) {
      throw NatureDeclarationException('$where: an entry of when: has no test');
    }
    return condition;
  }

  /// Whether every test of the condition holds in [files]' folder.
  bool holds(ProjectFileReader files) {
    if (buildkit != null && !files.hasKeyPath('buildkit.yaml', buildkit!)) {
      return false;
    }
    if (key != null && !files.hasKeyPath(inFile!, key!)) return false;
    if (file != null) {
      final matches = files.glob(file!);
      if (matches.isEmpty) return false;
      if (pattern != null &&
          !matches.any((f) => files.contentMatches(f, pattern!))) {
        return false;
      }
    } else if (pattern != null && !files.contentMatches(inFile!, pattern!)) {
      return false;
    }
    if (dependency != null && !files.dependsOn(dependency!)) return false;
    return true;
  }

  /// The condition as YAML data (what a tool definition dump writes).
  Map<String, String> toMap() => {
    'buildkit': ?buildkit,
    'file': ?file,
    'pattern': ?pattern,
    'key': ?key,
    'in': ?inFile,
    'dependency': ?dependency,
  };
}

/// A declared nature: its [name] and the [when] entries that detect it.
class NatureDeclaration {
  /// The nature's name, as `--nature` and the listing write it.
  final String name;

  /// What the nature means, one line.
  final String? description;

  /// Who declared it: a tool's name, `workspace`, or `tom_build_base` for
  /// the built-in declarations.
  final String source;

  /// The entries; the nature holds when any of them holds.
  final List<NatureCondition> when;

  const NatureDeclaration({
    required this.name,
    required this.source,
    required this.when,
    this.description,
  });

  /// The declarations of a `natures:` map [yaml], declared by [source];
  /// [where] (a file) names them in errors. Null or an empty map: none.
  static List<NatureDeclaration> parseAll(
    Object? yaml, {
    required String source,
    String? where,
  }) {
    final at = where == null ? 'natures of $source' : '$where (natures)';
    if (yaml == null) return const [];
    if (yaml is! Map) {
      throw NatureDeclarationException(
        '$at: natures: is a map of nature names to their declarations',
      );
    }
    return [
      for (final e in yaml.entries)
        _parse('${e.key}', e.value, source: source, where: '$at, ${e.key}'),
    ];
  }

  static NatureDeclaration _parse(
    String name,
    Object? yaml, {
    required String source,
    required String where,
  }) {
    if (!customNaturePattern.hasMatch(name)) {
      throw NatureDeclarationException(
        '$where: a nature name is lower case letters, digits and -, '
        'starting with a letter (as a custom nature in buildkit.yaml)',
      );
    }
    if (detectedNatureNames.contains(name)) {
      throw NatureDeclarationException(
        '$where: $name is a standard nature; a declaration takes another name',
      );
    }
    if (yaml is! Map) {
      throw NatureDeclarationException(
        '$where: a declaration is a map with when: (and description:)',
      );
    }
    final unknown = yaml.keys
        .map((k) => '$k')
        .where((k) => k != 'when' && k != 'description');
    if (unknown.isNotEmpty) {
      throw NatureDeclarationException(
        '$where: unknown key ${unknown.join(', ')} (a declaration has when: '
        'and description:)',
      );
    }
    final entries = yaml['when'];
    if (entries is! List) {
      throw NatureDeclarationException(
        '$where: when: is a list of entries (one map of tests each)',
      );
    }
    if (entries.isEmpty) {
      throw NatureDeclarationException('$where: when: lists no test');
    }
    final description = yaml['description']?.toString().trim();
    return NatureDeclaration(
      name: name,
      source: source,
      description: description == null || description.isEmpty
          ? null
          : description,
      when: [
        for (var i = 0; i < entries.length; i++)
          NatureCondition.parse(entries[i], '$where, when[$i]'),
      ],
    );
  }

  /// Whether the nature holds in [dirPath].
  bool matches(String dirPath) => matchesIn(ProjectFileReader(dirPath));

  /// Whether the nature holds in [files]' folder (files read once per
  /// folder and shared between declarations).
  bool matchesIn(ProjectFileReader files) => when.any((c) => c.holds(files));

  /// The declaration as YAML data, the value under its name in `natures:`.
  Map<String, Object> toMap() => {
    'description': ?description,
    'when': [for (final c in when) c.toMap()],
  };

  @override
  String toString() => 'NatureDeclaration($name from $source)';
}

/// A folder that has a declared nature.
class DeclaredNatureFolder extends RunFolder {
  DeclaredNatureFolder(super.fsFolder, this.declaration);

  /// The declaration that detected it.
  final NatureDeclaration declaration;

  /// The nature's name.
  String get natureName => declaration.name;

  @override
  String toString() => 'DeclaredNatureFolder(${declaration.name}, $path)';
}

/// The declarations tom_build_base brings, on behalf of the framework's own
/// chained tools: the generator natures of `d4rtgen` and
/// `reflectiongenerator`.
const builtinNatureDeclarationsYaml = r'''
d4rt:
  description: D4rt bridge generation is configured (buildkit.yaml d4rtgen:)
  when:
    - buildkit: d4rtgen
reflection:
  description: >-
    Reflection generation is configured (buildkit.yaml
    tom_reflection_generator: or tom_reflector:, or build.yaml configuring
    the tom_reflection builder)
  when:
    - buildkit: tom_reflection_generator
    - buildkit: tom_reflector
    - file: build.yaml
      pattern: '^\s*tom_reflection\w*\s*:'
''';

/// Where natures are declared, and which declaration of a name counts for a
/// folder. In order, a later one replacing an earlier one of the same name:
///
/// 1. the built-in declarations ([builtinNatureDeclarationsYaml]);
/// 2. the declarations of tool definitions ([register]: a tool's own
///    `natures:`, registered when the tool runs or a host loads its wiring);
/// 3. the nearest `buildkit_master.yaml` at or above the folder: its
///    `nested_tools:` entries' `natures:` (declared by that tool), then its
///    top-level `natures:` (declared by the workspace).
class NatureRegistry {
  NatureRegistry();

  /// The registry the nature detector reads.
  static final NatureRegistry instance = NatureRegistry();

  /// The built-in declarations.
  static final List<NatureDeclaration> builtin = NatureDeclaration.parseAll(
    loadYaml(builtinNatureDeclarationsYaml),
    source: 'tom_build_base',
  );

  final Map<String, NatureDeclaration> _registered = {};
  final Map<String, String> _masterOf = {};
  final Map<String, ({DateTime stamp, List<NatureDeclaration> natures})>
  _workspace = {};

  /// Register the declarations a tool definition brings.
  void register(Iterable<NatureDeclaration> declarations) {
    for (final d in declarations) {
      _registered[d.name] = d;
    }
  }

  /// Forget every registered declaration and cached workspace file (tests).
  void reset() {
    _registered.clear();
    _masterOf.clear();
    _workspace.clear();
  }

  /// The declarations in effect for the folder [dirPath], one per name.
  List<NatureDeclaration> forFolder(String dirPath) {
    final byName = <String, NatureDeclaration>{
      for (final d in builtin) d.name: d,
      ..._registered,
    };
    final master = _nearestMaster(p.normalize(p.absolute(dirPath)));
    if (master != null) {
      for (final d in workspaceDeclarations(master)) {
        byName[d.name] = d;
      }
    }
    return byName.values.toList();
  }

  /// The declarations of the workspace file [masterPath]
  /// (`buildkit_master.yaml`): its `nested_tools:` entries' `natures:`,
  /// then its own `natures:`. Read again when the file changed.
  List<NatureDeclaration> workspaceDeclarations(String masterPath) {
    final file = File(masterPath);
    final stamp = file.lastModifiedSync();
    final cached = _workspace[masterPath];
    if (cached != null && cached.stamp == stamp) return cached.natures;
    final natures = readWorkspaceDeclarations(
      file.readAsStringSync(),
      where: masterPath,
    );
    _workspace[masterPath] = (stamp: stamp, natures: natures);
    return natures;
  }

  /// The declarations of a `buildkit_master.yaml`'s [text].
  static List<NatureDeclaration> readWorkspaceDeclarations(
    String text, {
    required String where,
  }) {
    final Object? yaml;
    try {
      yaml = loadYaml(text);
    } on YamlException {
      return const []; // The file's own readers report a broken file.
    }
    if (yaml is! Map) return const [];
    final natures = <NatureDeclaration>[];
    final tools = yaml['nested_tools'];
    if (tools is Map) {
      for (final e in tools.entries) {
        final entry = e.value;
        if (entry is! Map) continue;
        natures.addAll(
          NatureDeclaration.parseAll(
            entry['natures'],
            source: '${e.key}',
            where: '$where nested_tools.${e.key}',
          ),
        );
      }
    }
    natures.addAll(
      NatureDeclaration.parseAll(
        yaml['natures'],
        source: 'workspace',
        where: where,
      ),
    );
    return natures;
  }

  /// The `buildkit_master.yaml` at or above [dir]. A folder's file is
  /// remembered while it exists; a folder with none is looked up again (a
  /// workspace file may appear).
  String? _nearestMaster(String dir) {
    final known = _masterOf[dir];
    if (known != null && File(known).existsSync()) return known;
    final candidate = p.join(dir, 'buildkit_master.yaml');
    final parent = p.dirname(dir);
    final found = File(candidate).existsSync()
        ? candidate
        : (parent == dir ? null : _nearestMaster(parent));
    if (found != null) _masterOf[dir] = found;
    return found;
  }
}

/// The files of one folder, read once and shared by the declarations tested
/// there.
class ProjectFileReader {
  ProjectFileReader(this.dirPath);

  /// The folder.
  final String dirPath;

  final Map<String, String?> _texts = {};
  final Map<String, Set<String>> _keyPaths = {};
  Set<String>? _dependencies;

  /// The content of [relative], null when it is missing or unreadable.
  String? text(String relative) => _texts.putIfAbsent(relative, () {
    final file = File(p.join(dirPath, relative));
    try {
      return file.existsSync() ? file.readAsStringSync() : null;
    } on FileSystemException {
      return null;
    }
  });

  /// The files of the folder [glob] matches, relative paths.
  List<String> glob(String glob) {
    final dirPart = p.dirname(glob);
    final namePart = p.basename(glob);
    final dir = Directory(dirPart == '.' ? dirPath : p.join(dirPath, dirPart));
    if (!namePart.contains(RegExp(r'[*?\[]'))) {
      return File(p.join(dir.path, namePart)).existsSync() ? [glob] : const [];
    }
    if (!dir.existsSync()) return const [];
    final re = RegExp('^${_globToRegExp(namePart)}\$');
    try {
      return [
        for (final e in dir.listSync())
          if (e is File && re.hasMatch(p.basename(e.path)))
            dirPart == '.'
                ? p.basename(e.path)
                : p.join(dirPart, p.basename(e.path)),
      ];
    } on FileSystemException {
      return const [];
    }
  }

  /// Whether [relative]'s content matches [pattern] (multi-line).
  bool contentMatches(String relative, String pattern) {
    final content = text(relative);
    return content != null &&
        RegExp(pattern, multiLine: true).hasMatch(content);
  }

  /// Whether the key path [path] (`a.b.c`) is present in [relative] (YAML,
  /// JSON or TOML, by its extension).
  bool hasKeyPath(String relative, String path) => _keyPaths
      .putIfAbsent(relative, () => _readKeyPaths(relative))
      .contains(path);

  Set<String> _readKeyPaths(String relative) {
    final content = text(relative);
    if (content == null) return const {};
    final ext = p.extension(relative).toLowerCase();
    try {
      if (ext == '.toml') return tomlKeyPaths(content);
      final data = ext == '.json' ? jsonDecode(content) : loadYaml(content);
      final paths = <String>{};
      void walk(Object? node, String prefix) {
        if (node is! Map) return;
        for (final e in node.entries) {
          final path = prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}';
          paths.add(path);
          walk(e.value, path);
        }
      }

      walk(data, '');
      return paths;
    } on FormatException {
      return const {}; // YamlException is one too.
    }
  }

  /// Whether the project declares the dependency [name]
  /// ([projectDependencies]; Python names compared normalised).
  bool dependsOn(String name) {
    final deps = _dependencies ??= projectDependencies(dirPath, text);
    return deps.contains(name) || deps.contains(normalizePythonName(name));
  }
}

String _globToRegExp(String glob) {
  final out = StringBuffer();
  for (final ch in glob.split('')) {
    switch (ch) {
      case '*':
        out.write('[^/]*');
      case '?':
        out.write('[^/]');
      default:
        out.write(RegExp.escape(ch));
    }
  }
  return out.toString();
}

/// The key paths of a TOML document: every table (`[a.b]`, `[[a.b]]`) and
/// its parents, and every key under them (`a.b.key`, dotted keys too).
/// Enough to test a key's presence; not a TOML parser.
Set<String> tomlKeyPaths(String text) {
  final paths = <String>{};
  var table = '';
  void addPath(String path) {
    final parts = path.split('.');
    for (var i = 1; i <= parts.length; i++) {
      paths.add(parts.sublist(0, i).join('.'));
    }
  }

  String clean(String key) => key
      .split('.')
      .map((s) => s.trim().replaceAll(RegExp(r'''^["']|["']$'''), ''))
      .join('.');

  var depth = 0; // Inside a multi-line array or inline table.
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.replaceFirst(RegExp(r'\s+#.*$'), '').trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (depth > 0) {
      depth += _bracketBalance(line);
      continue;
    }
    final header = RegExp(r'^\[\[?\s*([^\]]+?)\s*\]\]?$').firstMatch(line);
    if (header != null) {
      table = clean(header.group(1)!);
      addPath(table);
      continue;
    }
    final assign = RegExp(
      r'''^((?:"[^"]*"|'[^']*'|[A-Za-z0-9_.\- ])+?)\s*=(.*)$''',
    ).firstMatch(line);
    if (assign == null) continue;
    final key = clean(assign.group(1)!);
    addPath(table.isEmpty ? key : '$table.$key');
    depth = _bracketBalance(assign.group(2)!);
    if (depth < 0) depth = 0;
  }
  return paths;
}

final _quoted = RegExp('"[^"]*"|\'[^\']*\'');

int _bracketBalance(String text) {
  final stripped = text.replaceAll(_quoted, '');
  var balance = 0;
  for (final ch in stripped.split('')) {
    if (ch == '[' || ch == '{') balance++;
    if (ch == ']' || ch == '}') balance--;
  }
  return balance;
}

/// A Python distribution name normalised (PEP 503): lower case, runs of
/// `-`, `_` and `.` as one `-`.
String normalizePythonName(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[-_.]+'), '-');

/// The dependencies the project in [dirPath] declares, from the manifests
/// of every language it has ([read] gives a file's content, null when it is
/// missing):
///
/// - `pubspec.yaml`: `dependencies`, `dev_dependencies`;
/// - `package.json`: `dependencies`, `devDependencies`, `peerDependencies`,
///   `optionalDependencies`;
/// - `pyproject.toml` (`[project]` and its optional dependencies,
///   `[dependency-groups]`, Poetry's tables) and `requirements.txt`, names
///   normalised ([normalizePythonName]);
/// - `Cargo.toml`: `[dependencies]`, `[dev-dependencies]`,
///   `[build-dependencies]` (also per target);
/// - `go.mod`: the required module paths and their last segment;
/// - `pom.xml`, `build.gradle(.kts)`, `build.sbt`: each artifact as
///   `artifact` and `group:artifact`;
/// - `CMakeLists.txt`: `find_package` and `FetchContent_Declare` names.
Set<String> projectDependencies(
  String dirPath, [
  String? Function(String relative)? read,
]) {
  read ??= (relative) {
    final file = File(p.join(dirPath, relative));
    return file.existsSync() ? file.readAsStringSync() : null;
  };
  final deps = <String>{};

  final pubspec = read('pubspec.yaml');
  if (pubspec != null) {
    try {
      final yaml = loadYaml(pubspec);
      if (yaml is Map) {
        for (final section in const ['dependencies', 'dev_dependencies']) {
          final map = yaml[section];
          if (map is Map) deps.addAll(map.keys.map((k) => '$k'));
        }
      }
    } on YamlException {
      // A broken pubspec declares nothing.
    }
  }

  final packageJson = read('package.json');
  if (packageJson != null) {
    try {
      final json = jsonDecode(packageJson);
      if (json is Map) {
        for (final section in const [
          'dependencies',
          'devDependencies',
          'peerDependencies',
          'optionalDependencies',
        ]) {
          final map = json[section];
          if (map is Map) deps.addAll(map.keys.map((k) => '$k'));
        }
      }
    } on FormatException {
      // A broken package.json declares nothing.
    }
  }

  final pyproject = read('pyproject.toml');
  if (pyproject != null) deps.addAll(_pyprojectDependencies(pyproject));
  final requirements = read('requirements.txt');
  if (requirements != null) {
    for (final line in const LineSplitter().convert(requirements)) {
      final name = _pythonRequirementName(line);
      if (name != null) deps.add(name);
    }
  }

  final cargo = read('Cargo.toml');
  if (cargo != null) {
    final depTable = RegExp(r'^(?:target\..+\.)?(?:dev-|build-)?dependencies$');
    for (final path in tomlKeyPaths(cargo)) {
      final dot = path.lastIndexOf('.');
      if (dot < 0) continue;
      if (depTable.hasMatch(path.substring(0, dot))) {
        deps.add(path.substring(dot + 1));
      }
    }
  }

  final goMod = read('go.mod');
  if (goMod != null) {
    final requireBlock = RegExp(r'require\s*\(([^)]*)\)', multiLine: true);
    final lines = <String>[
      for (final m in requireBlock.allMatches(goMod))
        ...const LineSplitter().convert(m.group(1)!),
      for (final m in RegExp(
        r'^require\s+(\S+\s+\S+)',
        multiLine: true,
      ).allMatches(goMod))
        m.group(1)!,
    ];
    for (final line in lines) {
      final module = line.trim().split(RegExp(r'\s+')).first;
      if (module.isEmpty || module.startsWith('//')) continue;
      deps
        ..add(module)
        ..add(module.split('/').last);
    }
  }

  final pom = read('pom.xml');
  if (pom != null) {
    for (final m in RegExp(
      r'<dependency>(.*?)</dependency>',
      dotAll: true,
    ).allMatches(pom)) {
      final body = m.group(1)!;
      final artifact = RegExp(
        r'<artifactId>\s*([^<\s]+)\s*</artifactId>',
      ).firstMatch(body)?.group(1);
      final group = RegExp(
        r'<groupId>\s*([^<\s]+)\s*</groupId>',
      ).firstMatch(body)?.group(1);
      if (artifact == null) continue;
      deps.add(artifact);
      if (group != null) deps.add('$group:$artifact');
    }
  }

  for (final gradle in const ['build.gradle.kts', 'build.gradle']) {
    final text = read(gradle);
    if (text == null) continue;
    for (final m in RegExp(
      r'''["']([A-Za-z0-9_.\-]+):([A-Za-z0-9_.\-]+)(?::[^"']*)?["']''',
    ).allMatches(text)) {
      deps
        ..add(m.group(2)!)
        ..add('${m.group(1)}:${m.group(2)}');
    }
  }

  final sbt = read('build.sbt');
  if (sbt != null) {
    for (final m in RegExp(
      r'"([A-Za-z0-9_.\-]+)"\s*%%?%?\s*"([A-Za-z0-9_.\-]+)"',
    ).allMatches(sbt)) {
      deps
        ..add(m.group(2)!)
        ..add('${m.group(1)}:${m.group(2)}');
    }
  }

  final cmake = read('CMakeLists.txt');
  if (cmake != null) {
    for (final m in RegExp(
      r'\b(?:find_package|FetchContent_Declare)\s*\(\s*([A-Za-z0-9_.\-]+)',
      caseSensitive: false,
    ).allMatches(cmake)) {
      deps.add(m.group(1)!);
    }
  }
  return deps;
}

Iterable<String> _pyprojectDependencies(String text) sync* {
  var table = '';
  final buffer = StringBuffer();
  for (final line in const LineSplitter().convert(text)) {
    final header = RegExp(
      r'^\s*\[\[?\s*([^\]]+?)\s*\]\]?\s*$',
    ).firstMatch(line);
    if (header != null) {
      yield* _pyprojectTable(table, buffer.toString());
      buffer.clear();
      table = header.group(1)!.trim();
      continue;
    }
    buffer.writeln(line);
  }
  yield* _pyprojectTable(table, buffer.toString());
}

/// The dependency names of one pyproject table's [body]: PEP 621 / 735
/// arrays of requirement strings, Poetry's tables of names.
Iterable<String> _pyprojectTable(String table, String body) sync* {
  final arrayTables =
      table == 'project.optional-dependencies' || table == 'dependency-groups';
  if (table == 'project' || arrayTables) {
    final keys = arrayTables
        ? RegExp(r'^\s*[A-Za-z0-9_.\-"]+\s*=\s*\[', multiLine: true)
        : RegExp(r'^\s*dependencies\s*=\s*\[', multiLine: true);
    for (final m in keys.allMatches(body)) {
      for (final requirement in _arrayStrings(body, m.end)) {
        final name = _pythonRequirementName(requirement);
        if (name != null) yield name;
      }
    }
  }
  final poetry = RegExp(
    r'^tool\.poetry(\.group\.[^.]+)?\.(dev-)?dependencies$',
  );
  if (poetry.hasMatch(table)) {
    for (final m in RegExp(
      r'^\s*([A-Za-z0-9_.\-]+)\s*=',
      multiLine: true,
    ).allMatches(body)) {
      if (m.group(1) == 'python') continue;
      yield normalizePythonName(m.group(1)!);
    }
  }
}

/// The quoted strings of the TOML array opening just before [start] in
/// [text], up to its closing bracket (brackets inside strings, as in
/// `"pkg[extra]"`, do not close it).
List<String> _arrayStrings(String text, int start) {
  final strings = <String>[];
  String? quote;
  final current = StringBuffer();
  for (var i = start; i < text.length; i++) {
    final ch = text[i];
    if (quote != null) {
      if (ch == quote) {
        strings.add(current.toString());
        current.clear();
        quote = null;
      } else {
        current.write(ch);
      }
    } else if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == ']') {
      break;
    }
  }
  return strings;
}

String? _pythonRequirementName(String requirement) {
  final line = requirement.trim();
  if (line.isEmpty || line.startsWith('#') || line.startsWith('-')) return null;
  final m = RegExp(r'^([A-Za-z0-9][A-Za-z0-9_.\-]*)').firstMatch(line);
  return m == null ? null : normalizePythonName(m.group(1)!);
}

/// The declared natures of [folder] in effect ([NatureRegistry.forFolder])
/// that hold there, in declaration order, each created by [create] (the
/// detector's factory for the built-in generator natures).
List<DeclaredNatureFolder> detectDeclaredNatures(
  FsFolder folder, {
  NatureRegistry? registry,
  DeclaredNatureFolder Function(FsFolder, NatureDeclaration)? create,
}) {
  final files = ProjectFileReader(folder.path);
  return [
    for (final d in (registry ?? NatureRegistry.instance).forFolder(
      folder.path,
    ))
      if (d.matchesIn(files)) (create ?? DeclaredNatureFolder.new)(folder, d),
  ];
}

/// Whether [dirPath] has the declared nature [name], as declared for it
/// ([NatureRegistry.forFolder]).
bool hasDeclaredNature(
  String dirPath,
  String name, {
  NatureRegistry? registry,
}) {
  for (final d in (registry ?? NatureRegistry.instance).forFolder(dirPath)) {
    if (d.name == name) return d.matches(dirPath);
  }
  return false;
}
