/// The types the library code of the workspace declares, with their
/// supertypes, members and constructor parameters, read by pattern rather
/// than by the analyzer: what `docs.api-names` needs to judge
/// `Type.member` and a member table against the type that has to declare
/// the member. Read once per isolate.
///
/// **Where.** `lib/` of every package below the Tom root (generated files
/// left out, as the workspace's word index does), and the public `dart:`
/// libraries of the Dart SDK, which only complete a closure: a type that
/// extends `DateTime` has `toUtc`.
///
/// **A closure is known or it is not.** [DartTypeIndex.closure] walks a
/// type's supertypes, mixins, interfaces and the extensions on it; when the
/// walk reaches a type neither the workspace nor the SDK declares
/// (`StatelessWidget`, `ChangeNotifier`), the member list cannot be complete
/// and the answer is null: a rule abstains rather than accuse a document of
/// naming a member the type does have.
///
/// **Errs quiet.** The patterns over-collect: a local caught as a member, a
/// type caught as a parameter name can only make a judgement pass. A
/// miscounted brace ends a body early and loses members, which is the one
/// way to accuse, so comment and string contents are blanked first
/// ([maskLiterals]): a `}` inside a string closes nothing.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// One declaration of a type: where, what kind, what it builds on, what it
/// declares.
class DartTypeInfo {
  DartTypeInfo(this.name, this.file, this.kind);

  final String name;

  /// The file, absolute.
  final String file;

  /// `class`, `mixin`, `enum` or `extension`.
  final String kind;

  /// The names of its `extends`, `with`, `implements` and `on` clauses.
  final Set<String> supertypes = {};

  /// The members it declares: fields, getters, setters, methods, enum
  /// values, named constructors.
  final Set<String> members = {};

  /// The parameter names of its constructors.
  final Set<String> parameters = {};
}

/// What every Dart type carries from `Object` without declaring it.
const objectMembers = {'toString', 'hashCode', 'runtimeType', 'noSuchMethod'};

/// What an enum carries besides: `index` and `name` from `Enum`, which it
/// implements without saying so, and the synthesised `values`.
const enumMembers = {'index', 'name', 'values'};

/// Dart's reserved words: never a member, though they stand where one can.
/// The built-in identifiers (`get`, `set`, `operator`, ...) are legal member
/// names and are not here.
const notMembers = {
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', //
  'default', 'do', 'else', 'enum', 'extends', 'false', 'final', //
  'finally', 'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', //
  'return', 'super', 'switch', 'this', 'throw', 'true', 'try', 'var', //
  'void', 'while', 'with',
};

/// The public `dart:` libraries indexed to complete a closure.
const sdkLibraries = [
  'core', 'async', 'collection', 'convert', 'io', 'math', 'typed_data', //
  'isolate',
];

final _declaration = RegExp(
  r'^\s*(?:abstract\s+|base\s+|final\s+|sealed\s+|interface\s+|mixin\s+)*'
  r'(class|mixin|enum|extension)\s+(\w+)'
  r'(?:\s*<[^>]*>)?'
  r'((?:\s+(?:on|extends|with|implements)\s+[^{]*?)?)'
  r'\s*\{',
  multiLine: true,
);

final _supertype = RegExp(r'\b([A-Z]\w*)');

/// A type may hold one level of balanced parentheses (a record, a function
/// type), never stop inside a parameter list, and never cross a newline or
/// a `;`: a greedy type that could would swallow the declarations between.
const _balanced = r'\((?:[^();\n]|\([^();\n]*\))*\)';

/// The return or field type before a name: words, type arguments, `?`,
/// and balanced parentheses, ending in whitespace; optional.
const _typePart = '(?:(?:[\\w<>,\\[\\]?.\$ ]|$_balanced)+\\s+)?';

final _member = RegExp(
  r'^\s{2,}(?:@\w+(?:\([^)]*\))?\s*)*'
  r'(?:static\s+|final\s+|const\s+|late\s+|external\s+|abstract\s+|covariant\s+)*'
  r'(?:(?:get|set)\s+)?'
  '$_typePart'
  r'(?:get\s+|set\s+)?'
  // `async` / `sync` before a body are no names; a method called `sync()`
  // is one.
  r'(?!(?:async|sync)\b\s*\*?\s*(?:\{|=>))(\w+)\s*(?:[(<=;]|=>|\{)',
  multiLine: true,
);

final _enumConstant = RegExp(
  r'^\s*([a-z_]\w*)\s*(?:<[^>]*>)?\s*(?:\([^)]*\))?\s*(?:,|;|$)',
);

final _namedConstructor = RegExp(
  r'^\s{2,}(?:const\s+|factory\s+)*(\w+)\.(\w+)\s*\(',
  multiLine: true,
);

final _topLevel = RegExp(
  r'^(?=\S)(?:external\s+)?(?:final\s+|const\s+|late\s+|var\s+)*'
  '$_typePart'
  r'(?:get\s+|set\s+)?'
  r'(?!(?:async|sync|class|enum|mixin|extension|typedef|import|export|part|library)\b)'
  r'([a-z_]\w*)\s*(?:[(<=;]|=>|\{)',
  multiLine: true,
);

final _typedef = RegExp(r'^\s*typedef\s+(\w+)', multiLine: true);

final _parameterName = RegExp(
  r'(?:this\.|super\.)?\b([a-z_]\w*)\s*(?=[,)}\]=:]|$)',
);

/// Generated Dart files: they repeat names declared elsewhere.
final _generatedDart = RegExp(
  r'\.(b|g|freezed|mocks|gr|reflection|versioner)\.dart$',
);

/// Folder names the workspace walk never enters.
const _skipped = {
  'build',
  'node_modules',
  'ztmp',
  'testlog',
  'test',
  'xternal',
};

/// What a string's contents are blanked to: neither a word character nor
/// whitespace, so a line of blanked string fails the member pattern at
/// once instead of being divided every way between type and name.
const _stringFill = '#';

/// [source] with comment contents blanked to spaces and string contents to
/// [_stringFill]; length and line breaks kept, delimiters kept.
String maskLiterals(String source) {
  final u = Uint16List.fromList(source.codeUnits);
  final n = u.length;
  const nl = 0x0A, space = 0x20, slash = 0x2F, star = 0x2A, back = 0x5C;
  final fill = _stringFill.codeUnitAt(0);
  var i = 0;
  while (i < n) {
    final c = u[i];
    if (c == slash && i + 1 < n && u[i + 1] == slash) {
      var k = i + 2;
      while (k < n && u[k] != nl) {
        u[k++] = space;
      }
      i = k;
      continue;
    }
    if (c == slash && i + 1 < n && u[i + 1] == star) {
      var depth = 0, k = i;
      while (k < n) {
        if (u[k] == slash && k + 1 < n && u[k + 1] == star) {
          depth++;
          u[k] = space;
          u[k + 1] = space;
          k += 2;
        } else if (u[k] == star && k + 1 < n && u[k + 1] == slash) {
          depth--;
          u[k] = space;
          u[k + 1] = space;
          k += 2;
          if (depth == 0) break;
        } else {
          if (u[k] != nl) u[k] = space;
          k++;
        }
      }
      i = k;
      continue;
    }
    if (c == 0x27 || c == 0x22) {
      final raw = i > 0 && u[i - 1] == 0x72;
      final triple = i + 2 < n && u[i + 1] == c && u[i + 2] == c;
      final q = triple ? 3 : 1;
      var k = i + q;
      while (k < n) {
        if (!raw && u[k] == back) {
          u[k] = fill;
          if (k + 1 < n && u[k + 1] != nl) u[k + 1] = fill;
          k += 2;
          continue;
        }
        if (u[k] == c &&
            (!triple || (k + 2 < n && u[k + 1] == c && u[k + 2] == c))) {
          k += q;
          break;
        }
        // A single-quoted string never spans a line.
        if (!triple && u[k] == nl) break;
        if (u[k] != nl) u[k] = fill;
        k++;
      }
      i = k;
      continue;
    }
    i++;
  }
  return String.fromCharCodes(u);
}

/// The text between the brace at [open] and its match (counted in a masked
/// text, so every brace is real).
String bodyOf(String text, int open) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x7B) {
      depth++;
    } else if (c == 0x7D) {
      depth--;
      if (depth == 0) return text.substring(open + 1, i);
    }
  }
  return text.substring(open + 1);
}

/// [body] with the contents of its nested braces blanked to
/// [_stringFill] (braces and line breaks kept): a type's members are
/// declared at the top level of its body, so method bodies are not read
/// for them — they hold only locals, and reading them is most of the cost.
/// Not to spaces: a line of nothing but spaces is what the member pattern
/// backtracks on longest.
String shallowBody(String body) {
  final u = Uint16List.fromList(body.codeUnits);
  final fill = _stringFill.codeUnitAt(0);
  var depth = 0;
  for (var i = 0; i < u.length; i++) {
    final c = u[i];
    if (c == 0x7D && depth > 0) depth--;
    if (depth > 0 && c != 0x0A) u[i] = fill;
    if (c == 0x7B) depth++;
  }
  return String.fromCharCodes(u);
}

/// The constants at the head of an enum body: up to the first `;` (an
/// enhanced enum's members follow it), comments stripped first.
Set<String> enumConstants(String body) {
  final stripped = body
      .replaceAllMapped(
        RegExp(r'/\*[\s\S]*?\*/'),
        (m) => '\n' * '\n'.allMatches(m[0]!).length,
      )
      .replaceAll(RegExp(r'//[^\n]*'), '');
  final head = stripped.split(';').first;
  final out = <String>{};
  for (var line in head.split('\n')) {
    line = line.trim();
    if (line.isEmpty || line.startsWith('@')) continue;
    for (final piece in line.split(',')) {
      final m = _enumConstant.firstMatch(piece.trim());
      if (m != null && !notMembers.contains(m[1])) out.add(m[1]!);
    }
  }
  return out;
}

/// The parameter names of [name]'s constructors declared in [body].
Set<String> constructorParameterNames(
  String body,
  String name, {
  String? shallow,
}) {
  final out = <String>{};
  final start = RegExp(
    '^\\s+(?:const\\s+|factory\\s+)*${RegExp.escape(name)}(?:\\.\\w+)?\\s*\\(',
    multiLine: true,
  );
  // The constructors are found where they are declared, at the top level
  // of the body ([shallow], same length); their parameters are read in
  // the full body, braces of named parameters included.
  for (final m in start.allMatches(shallow ?? body)) {
    var depth = 0, i = m.end - 1;
    for (; i < body.length; i++) {
      final c = body[i];
      if (c == '(') {
        depth++;
      } else if (c == ')') {
        depth--;
        if (depth == 0) break;
      }
    }
    final params = body.substring(m.end, i.clamp(m.end, body.length));
    for (final pm in _parameterName.allMatches(params)) {
      out.add(pm[1]!);
    }
  }
  return out;
}

/// The types of the workspace's library code (and of the SDK, for
/// closures), by name; a name may be declared more than once, and a member
/// is there when any declaration has it.
class DartTypeIndex {
  DartTypeIndex._(this.types, this.sdkTypes, this.topLevel, this.typeNames);

  /// An index of the given Dart [sources] (path -> text): for tests, and for
  /// a caller that read the files itself.
  factory DartTypeIndex.of(
    Map<String, String> sources, {
    Map<String, String> sdk = const {},
  }) {
    final types = <String, List<DartTypeInfo>>{};
    final topLevel = <String, Set<String>>{};
    final typeNames = <String>{};
    for (final MapEntry(key: path, value: text) in sources.entries) {
      _read(path, text, types, topLevel, typeNames);
    }
    final sdkTypes = <String, List<DartTypeInfo>>{};
    for (final MapEntry(key: path, value: text) in sdk.entries) {
      _read(path, text, sdkTypes, null, null);
    }
    return DartTypeIndex._(types, sdkTypes, topLevel, typeNames);
  }

  /// The workspace's types: `lib/` of every package below [tomRoot], and the
  /// SDK found from `DART_SDK`, `FLUTTER_ROOT` or `dart` on the PATH. Read
  /// once per isolate.
  static DartTypeIndex workspace(String tomRoot) =>
      _workspace.putIfAbsent(tomRoot, () {
        final sources = <String, String>{};
        void walk(Directory dir, bool inLib) {
          final List<FileSystemEntity> entries;
          try {
            entries = dir.listSync(followLinks: false);
          } on FileSystemException {
            return;
          }
          for (final e in entries) {
            final name = p.basename(e.path);
            if (e is Directory) {
              if (name.startsWith('.') ||
                  name.contains('@') ||
                  _skipped.contains(name)) {
                continue;
              }
              walk(e, inLib || name == 'lib');
            } else if (inLib &&
                e is File &&
                name.endsWith('.dart') &&
                !_generatedDart.hasMatch(name)) {
              try {
                sources[e.path] = e.readAsStringSync();
              } on FileSystemException {
                // Unreadable: not indexed.
              } on FormatException {
                // Not UTF-8: not indexed.
              }
            }
          }
        }

        walk(Directory(tomRoot), false);
        final sdk = <String, String>{};
        final root = sdkLibraryRoot();
        if (root != null) {
          for (final lib in sdkLibraries) {
            final dir = Directory(p.join(root, lib));
            if (!dir.existsSync()) continue;
            for (final f in dir.listSync(recursive: true)) {
              if (f is File && f.path.endsWith('.dart')) {
                try {
                  sdk[f.path] = f.readAsStringSync();
                } on Object {
                  // Unreadable: not indexed.
                }
              }
            }
          }
        }
        return DartTypeIndex.of(sources, sdk: sdk);
      });

  static final Map<String, DartTypeIndex> _workspace = {};

  /// The workspace's types by name.
  final Map<String, List<DartTypeInfo>> types;

  /// The SDK's types by name: consulted only to complete a closure.
  final Map<String, List<DartTypeInfo>> sdkTypes;

  /// The top-level names (functions, getters, variables, constants) of each
  /// package's `lib/`, by package folder.
  final Map<String, Set<String>> topLevel;

  /// Every type name the workspace declares: classes, mixins, enums, named
  /// extensions and typedefs.
  final Set<String> typeNames;

  /// Whether the SDK was found (closures through `dart:` types abstain
  /// without it).
  bool get hasSdk => sdkTypes.isNotEmpty;

  /// Whether the workspace declares [name] — a class, mixin or enum of
  /// that name, not only an extension on it.
  bool declares(String name) =>
      types[name]?.any((info) => info.kind != 'extension') ?? false;

  /// Every member visible on [name] — its own, its supertypes', its
  /// extensions', `Object`'s — or null when the walk reaches a type neither
  /// the workspace nor the SDK declares.
  Set<String>? closure(String name) {
    final members = <String>{...objectMembers};
    final seen = <String>{};
    final pending = [name];
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      if (!seen.add(current)) continue;
      // A type the workspace only extends (`extension on BuildContext`)
      // is declared elsewhere: its extensions add members, the walk needs
      // the declaration from the workspace or the SDK.
      final workspace = types[current] ?? const <DartTypeInfo>[];
      final sdk = sdkTypes[current] ?? const <DartTypeInfo>[];
      if (!workspace.any((info) => info.kind != 'extension') && sdk.isEmpty) {
        return null;
      }
      for (final info in [...workspace, ...sdk]) {
        members.addAll(info.members);
        if (info.kind == 'enum') members.addAll(enumMembers);
        pending.addAll(info.supertypes);
      }
    }
    return members;
  }

  /// Every constructor parameter any declaration of [name] takes.
  Set<String> parameters(String name) => {
    for (final info in types[name] ?? const <DartTypeInfo>[])
      ...info.parameters,
  };

  /// The top-level names of the package that declares [name] (its first
  /// declaration).
  Set<String> topLevelOfOwner(String name) {
    final entries = types[name];
    if (entries == null || entries.isEmpty) return const {};
    return topLevel[packageOf(entries.first.file)] ?? const {};
  }

  /// The package folder of a file: the path before its `lib` segment.
  static String packageOf(String file) {
    final parts = p.split(file);
    final i = parts.lastIndexOf('lib');
    return i <= 0 ? '' : p.joinAll(parts.sublist(0, i));
  }

  static void _read(
    String path,
    String raw,
    Map<String, List<DartTypeInfo>> types,
    Map<String, Set<String>>? topLevel,
    Set<String>? typeNames,
  ) {
    final hasTypes = const [
      'class ',
      'mixin ',
      'enum ',
      'extension ',
    ].any(raw.contains);
    final text = maskLiterals(raw);
    if (topLevel != null) {
      topLevel.putIfAbsent(packageOf(path), () => {}).addAll([
        for (final m in _topLevel.allMatches(text))
          if (!notMembers.contains(m[1])) m[1]!,
      ]);
    }
    if (typeNames != null) {
      typeNames.addAll([for (final m in _typedef.allMatches(text)) m[1]!]);
    }
    if (!hasTypes) return;
    for (final m in _declaration.allMatches(text)) {
      final kind = m[1]!, name = m[2]!;
      typeNames?.add(name);
      final info = DartTypeInfo(name, path, kind);
      info.supertypes.addAll([
        for (final s in _supertype.allMatches(m[3] ?? '')) s[1]!,
      ]);
      final body = bodyOf(text, m.end - 1);
      final shallow = shallowBody(body);
      info.members.addAll([
        for (final mm in _member.allMatches(shallow))
          if (!notMembers.contains(mm[1])) mm[1]!,
      ]);
      for (final c in _namedConstructor.allMatches(shallow)) {
        if (c[1] == name) info.members.add(c[2]!);
      }
      if (kind == 'enum') info.members.addAll(enumConstants(body));
      info.parameters.addAll(
        constructorParameterNames(body, name, shallow: shallow),
      );
      if (kind == 'extension') {
        // An extension's members read as members of the type it extends.
        for (final extended in info.supertypes) {
          types
              .putIfAbsent(extended, () => [])
              .add(
                DartTypeInfo(extended, path, 'extension')
                  ..members.addAll(info.members),
              );
        }
        continue;
      }
      types.putIfAbsent(name, () => []).add(info);
    }
  }
}

/// The Dart SDK's `lib/` folder: `DART_SDK`, the Flutter checkout of
/// `FLUTTER_ROOT`, or the SDK of the `dart` on the PATH; null when none.
String? sdkLibraryRoot() {
  final env = Platform.environment;
  final candidates = <String>[
    if (env['DART_SDK'] case final sdk?) p.join(sdk, 'lib'),
    if (env['FLUTTER_ROOT'] case final f?)
      p.join(f, 'bin', 'cache', 'dart-sdk', 'lib'),
  ];
  final exe = p.basename(Platform.resolvedExecutable);
  if (exe == 'dart' || exe == 'dart.exe') {
    candidates.add(
      p.join(p.dirname(p.dirname(Platform.resolvedExecutable)), 'lib'),
    );
  }
  for (final dir in (env['PATH'] ?? '').split(Platform.isWindows ? ';' : ':')) {
    if (dir.isEmpty) continue;
    final dart = File(p.join(dir, Platform.isWindows ? 'dart.exe' : 'dart'));
    if (!dart.existsSync()) continue;
    final real = dart.resolveSymbolicLinksSync();
    final bin = p.dirname(real);
    candidates
      ..add(p.join(bin, 'cache', 'dart-sdk', 'lib'))
      ..add(p.join(p.dirname(bin), 'lib'));
  }
  for (final c in candidates) {
    if (Directory(p.join(c, 'core')).existsSync()) return c;
  }
  return null;
}
