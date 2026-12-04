/// `buildkit :tom-resource-export` and `:tom-resource-import`: a package's
/// texts handed to translation tools as XLIFF 2.0 and taken back.
///
/// The export writes one file per target language,
/// `<dir>/<package>_<language>.xlf`, from the package's reference texts
/// (`lib/resources/<package>_<reference>.json`): every text a unit whose id
/// is its key, its markers inline codes ([XliffContent]), each count text one
/// unit per plural form the target language needs
/// (`TomPluralRules.formsOf`), forms the reference lacks included. A
/// translation the package already has is the unit's target when it carries
/// the same markers. Structure is not exported: key directives
/// (`<name>@<path>@<stem>`), the `...` spread, `@ref:`, `@file:`, `@tree:`
/// and `@remove`.
///
/// The import reads such a file back, puts each code's marker where the
/// translator left it and writes the language file
/// (`lib/resources/<package>_<language>.json`). It refuses — naming every
/// unit, and writing nothing — a unit whose target lacks a code or adds one,
/// moves a code out of its block, or a count text that lacks a form the
/// language needs; then it runs the resource check of `:tom-resources` on
/// the result.
///
/// The package's `buildkit.yaml` may say which languages it is translated
/// into:
///
/// ```yaml
/// tom-resource-translation:
///   reference: en                 # the default; else tom-resources' first
///   languages: [de, fr, pl]       # else tom-resources' others, else the
///                                 # language files the package has
///   dir: build/translations       # the default exchange folder
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_core_kernel/tom_core_kernel.dart'
    show
        TomPluralRules,
        TomTextTemplate,
        TomTextTemplateException,
        TomUiElementNames;
import 'package:yaml/yaml.dart';

import 'tom_resource_xliff.dart';
import 'tom_resources.dart';
import 'tom_resources_check.dart';

/// The key of the section in a package's `buildkit.yaml`.
const String tomResourceTranslationKey = 'tom-resource-translation';

/// The default exchange folder, relative to the package.
const String defaultTranslationDir = 'build/translations';

/// The CLDR plural forms, as count texts name their entries.
const Set<String> _pluralForms = {'zero', 'one', 'two', 'few', 'many', 'other'};

/// The `tom-resource-translation:` section, completed from the package's
/// `tom-resources:` section and its language files.
class TranslationConfig {
  TranslationConfig({
    required this.reference,
    required this.languages,
    this.dir = defaultTranslationDir,
  });

  /// The reference language: the one the texts are written in.
  final String reference;

  /// The languages the package is translated into.
  final List<String> languages;

  /// The exchange folder, relative to the package.
  final String dir;

  /// The configuration of the package in [projectDir], for [package]:
  /// [languages] and [reference] given on the command line win over the
  /// section, the section over `tom-resources:`, and without either the
  /// languages are those of the package's language files.
  static TranslationConfig of(
    String projectDir,
    String package, {
    List<String>? languages,
    String? reference,
  }) {
    final section = _section(projectDir);
    final resources = TomResourcesConfig.load(projectDir);
    final ref =
        reference ??
        section?['reference'] as String? ??
        resources?.referenceLanguage ??
        'en';
    var targets =
        languages ??
        (section?['languages'] as List?)?.map((l) => '$l').toList() ??
        resources?.languages.skip(1).toList();
    if (targets == null || targets.isEmpty) {
      targets = languageFilesOf(projectDir, package).keys.toList()
        ..remove(ref)
        ..sort();
    }
    for (final language in [ref, ...targets]) {
      if (!RegExp(r'^[a-z]{2,3}(_[A-Za-z0-9]+)?$').hasMatch(language)) {
        throw TomResourcesException(
          '$tomResourceTranslationKey: "$language" is no language code '
          '(en, de, pt_BR)',
        );
      }
    }
    return TranslationConfig(
      reference: ref,
      languages: [
        for (final l in targets)
          if (l != ref) l,
      ],
      dir: section?['dir'] as String? ?? defaultTranslationDir,
    );
  }

  static Map<Object?, Object?>? _section(String projectDir) {
    final file = File(p.join(projectDir, 'buildkit.yaml'));
    if (!file.existsSync()) return null;
    final Object? yaml;
    try {
      yaml = loadYaml(file.readAsStringSync());
    } on YamlException catch (e) {
      throw TomResourcesException('${file.path}: ${e.message}');
    }
    if (yaml is! YamlMap) return null;
    final section = yaml[tomResourceTranslationKey];
    if (section == null) return null;
    if (section is! Map) {
      throw TomResourcesException(
        '${file.path}: $tomResourceTranslationKey: must be a map',
      );
    }
    for (final key in section.keys) {
      if (!const {'reference', 'languages', 'dir'}.contains(key)) {
        throw TomResourcesException(
          '${file.path}: $tomResourceTranslationKey: unknown key "$key"',
        );
      }
    }
    final languages = section['languages'];
    if (languages != null && languages is! List) {
      throw TomResourcesException(
        '${file.path}: $tomResourceTranslationKey: languages must be a list',
      );
    }
    return section;
  }
}

/// The language files of [package] in [projectDir], by language code.
Map<String, File> languageFilesOf(String projectDir, String package) {
  final dir = Directory(p.join(projectDir, 'lib', 'resources'));
  if (!dir.existsSync()) return {};
  final pattern = RegExp(
    '^${RegExp.escape(package)}_([a-z]{2,3}(?:_[A-Za-z0-9]+)?)\\.json\$',
  );
  return {
    for (final entity in dir.listSync())
      if (entity is File)
        if (pattern.firstMatch(p.basename(entity.path)) case final match?)
          if (match[1] != 'auth') match[1]!: entity,
  };
}

/// The language file of [package] for [language], relative to the package.
String languageFile(String package, String language) =>
    'lib/resources/${package}_$language.json';

// --- what is translated ------------------------------------------------------

/// One text of the reference: where it is and what it is.
class ReferenceText {
  ReferenceText({required this.segments, required this.text, this.countForms});

  /// The key's segments (`['closeDialog', 'title']`).
  final List<String> segments;

  /// The text (a count text: its `other` form).
  final String text;

  /// A count text's forms and their texts; null for a plain text.
  final Map<String, String>? countForms;

  /// The key.
  String get key => segments.join('.');

  bool get isCount => countForms != null;
}

/// Whether [key] or [value] is structure rather than a text: a key directive
/// (`<name>@<path>@<stem>`) or spread (`...`), a reference (`@ref:`), an
/// inclusion (`@file:`, `@tree:`) or a removal (`@remove`).
bool isStructure(String key, Object? value) {
  if (key.contains('@') || key.startsWith('...')) return true;
  if (value is! String) return false;
  return value.startsWith(TomTextTemplate.referencePrefix) ||
      value.startsWith('@file:') ||
      value.startsWith('@tree:') ||
      value == '@remove';
}

/// Whether [map] is a count text: its keys are CLDR plural forms, `other`
/// among them, and every value a text.
bool isCountText(Map<String, Object?> map) =>
    map.length >= 2 &&
    map.containsKey('other') &&
    map.entries.every((e) => _pluralForms.contains(e.key) && e.value is String);

/// The texts of [tree] (a package's reference file), in file order;
/// structure left out.
List<ReferenceText> referenceTexts(Map<String, Object?> tree) {
  final out = <ReferenceText>[];
  void walk(Map<String, Object?> node, List<String> path) {
    for (final entry in node.entries) {
      if (isStructure(entry.key, entry.value)) continue;
      final value = entry.value;
      final segments = [...path, entry.key];
      if (value is String) {
        out.add(ReferenceText(segments: segments, text: value));
      } else if (value is Map<String, Object?>) {
        if (isCountText(value)) {
          out.add(
            ReferenceText(
              segments: segments,
              text: value['other']! as String,
              countForms: value.cast<String, String>(),
            ),
          );
        } else {
          walk(value, segments);
        }
      }
    }
  }

  walk(tree, const []);
  return out;
}

/// The unit id of [key]: the key itself when it is an XML name token,
/// else the key with every other character written `_xHHHH_`.
String unitIdOf(String key) {
  final buffer = StringBuffer();
  for (final rune in key.runes) {
    final c = String.fromCharCode(rune);
    if (RegExp(r'[A-Za-z0-9._:-]').hasMatch(c)) {
      buffer.write(c);
    } else {
      buffer.write('_x${rune.toRadixString(16).padLeft(4, '0')}_');
    }
  }
  return buffer.toString();
}

/// The element a key belongs to and its type suffix (`closeDialog`,
/// `Dialog`) with the key below it (`title`), or null when no segment names
/// an element.
({String element, String suffix, String key})? elementOf(
  List<String> segments,
) {
  for (var i = segments.length - 1; i >= 0; i--) {
    final segment = segments[i];
    if (!TomUiElementNames.isElement(segment)) continue;
    final suffix = TomUiElementNames.suffixes.firstWhere(
      (s) => segment.endsWith(s) && segment.length > s.length,
    );
    return (
      element: segment,
      suffix: suffix,
      key: segments.sublist(i + 1).join('.'),
    );
  }
  return null;
}

/// The language code as XLIFF writes it (BCP 47): `pt_BR` → `pt-BR`.
String bcp47(String language) => language.replaceAll('_', '-');

/// The language code a file uses for a BCP 47 tag: `pt-BR` → `pt_BR`.
String fromBcp47(String tag) => tag.replaceAll('-', '_');

// --- export ------------------------------------------------------------------

/// The XLIFF document of [package]'s [reference] texts for [language],
/// with the translations of [existing] (the language's file, or null) as
/// targets where they carry the same markers. Throws a
/// [TomResourcesException] naming the key of a reference text that does not
/// parse.
XliffDocument exportDocument({
  required String package,
  required String referenceLanguage,
  required String language,
  required Map<String, Object?> reference,
  Map<String, Object?>? existing,
}) {
  final units = <XliffUnit>[];
  final forms = TomPluralRules.formsOf(language);
  for (final text in referenceTexts(reference)) {
    if (!text.isCount) {
      units.add(
        _unitOf(
          segments: text.segments,
          source: text.text,
          existing: _textAt(existing, text.segments),
        ),
      );
      continue;
    }
    // Every form the language needs, then a `zero` the reference words.
    final wanted = [
      ...forms,
      if (text.countForms!.containsKey('zero') && !forms.contains('zero'))
        'zero',
    ];
    for (final form in wanted) {
      final own = text.countForms![form];
      units.add(
        _unitOf(
          segments: [...text.segments, form],
          source: own ?? text.text,
          existing: _textAt(existing, [...text.segments, form]),
          count: (
            form: form,
            needed: forms,
            sourceForm: own == null ? 'other' : null,
            referenceLanguage: referenceLanguage,
            language: language,
          ),
        ),
      );
    }
  }
  return XliffDocument(
    sourceLanguage: bcp47(referenceLanguage),
    targetLanguage: bcp47(language),
    fileId: package,
    original: languageFile(package, referenceLanguage),
    units: units,
  );
}

String? _textAt(Map<String, Object?>? tree, List<String> segments) {
  Object? node = tree;
  for (final segment in segments) {
    if (node is! Map<String, Object?>) return null;
    node = node[segment];
  }
  return node is String ? node : null;
}

XliffUnit _unitOf({
  required List<String> segments,
  required String source,
  String? existing,
  ({
    String form,
    List<String> needed,
    String? sourceForm,
    String referenceLanguage,
    String language,
  })?
  count,
}) {
  final key = segments.join('.');
  final id = unitIdOf(key);
  final raw = TomTextTemplate.isRawText(source);
  final notes = <XliffNote>[];
  final element = elementOf(
    count == null ? segments : segments.sublist(0, segments.length - 1),
  );
  if (element != null) {
    notes.add(XliffNote('tom:suffix', element.suffix));
    notes.add(
      XliffNote(
        'tom:element',
        element.key.isEmpty
            ? 'the ${element.suffix} "${element.element}"'
            : 'the ${element.key} of the ${element.suffix} "${element.element}"',
      ),
    );
  }
  final XliffContent content;
  if (raw) {
    content = XliffContent([
      XliffText(source.substring(TomTextTemplate.rawPrefix.length)),
    ], const {});
    notes.add(
      const XliffNote(
        'tom:raw',
        'Shown exactly as written: nothing in it is read as a marker.',
      ),
    );
  } else {
    try {
      TomTextTemplate.parse(source);
      content = XliffContent.ofText(source);
    } on TomTextTemplateException catch (e) {
      throw TomResourcesException('"$key": ${e.detail}');
    } on XliffException catch (e) {
      throw TomResourcesException('"$key": $e');
    }
    final parameters = TomTextTemplate.parse(source).parameterNames.toList()
      ..sort();
    if (parameters.isNotEmpty) {
      notes.add(XliffNote('tom:parameters', parameters.join(', ')));
    }
  }
  if (count != null) {
    notes.add(
      XliffNote(
        'tom:form',
        '${count.form}: one of the plural forms of a count '
            '(${count.language} needs ${count.needed.join(', ')})',
      ),
    );
    if (count.sourceForm != null) {
      notes.add(
        XliffNote(
          'tom:source-form',
          '${count.referenceLanguage} has no "${count.form}" form: the source '
              'is its "${count.sourceForm}" text',
        ),
      );
    }
  }
  List<XliffInline>? target;
  if (existing != null) {
    target = _targetOf(existing, content, raw);
    if (target == null) {
      notes.add(XliffNote('tom:previous', existing));
    }
  }
  return XliffUnit(
    id: id,
    name: id == key ? null : key,
    notes: notes,
    source: content.content,
    codes: content.codes,
    target: target,
    state: target == null ? 'initial' : 'translated',
  );
}

/// [translation] as a target of [source]'s codes, or null when its markers
/// are not the source's (it parses differently, holds another marker, lacks
/// one, or nests them otherwise).
List<XliffInline>? _targetOf(
  String translation,
  XliffContent source,
  bool raw,
) {
  if (raw) {
    if (!TomTextTemplate.isRawText(translation)) return null;
    return [XliffText(translation.substring(TomTextTemplate.rawPrefix.length))];
  }
  final XliffContent own;
  try {
    own = XliffContent.ofText(translation);
  } on XliffException {
    return null;
  }
  // Match the translation's codes to the source's by their markers, in
  // order: the first unused source code with the same marker(s).
  final used = <String>{};
  final mapping = <String, String>{};
  for (final code in own.codes.values) {
    final match = source.codes.values
        .where(
          (c) =>
              !used.contains(c.id) &&
              c.paired == code.paired &&
              c.start == code.start &&
              c.end == code.end,
        )
        .firstOrNull;
    if (match == null) return null;
    used.add(match.id);
    mapping[code.id] = match.id;
  }
  List<XliffInline> renumber(List<XliffInline> nodes) => [
    for (final node in nodes)
      switch (node) {
        XliffText() => node,
        XliffPh(:final id) => XliffPh(mapping[id]!),
        XliffPc(:final id, :final children) => XliffPc(
          mapping[id]!,
          renumber(children),
        ),
      },
  ];
  final target = renumber(own.content);
  return XliffValidation.problems(target, source.codes).isEmpty ? target : null;
}

/// What [exportTranslations] did.
class TranslationExport {
  TranslationExport(this.written, this.unchanged, this.units);

  /// Files written (paths relative to the package, or absolute outside it).
  final List<String> written;

  /// Files already up to date.
  final List<String> unchanged;

  /// Units per language.
  final Map<String, int> units;
}

/// Writes the XLIFF files of the package in [projectDir] into [dir]
/// (absolute; default the configuration's, in the package). Null when the
/// package has no reference file. Throws a [TomResourcesException] for a
/// reference text that does not parse or a configuration that is not well
/// formed.
TranslationExport? exportTranslations(
  String projectDir, {
  String? dir,
  List<String>? languages,
  String? reference,
}) {
  final package = pubspecName(projectDir);
  final config = TranslationConfig.of(
    projectDir,
    package,
    languages: languages,
    reference: reference,
  );
  final referenceFile = File(
    p.join(projectDir, languageFile(package, config.reference)),
  );
  if (!referenceFile.existsSync()) return null;
  final referenceTree = _readJson(referenceFile);
  final outDir = dir ?? p.join(projectDir, config.dir);
  final written = <String>[];
  final unchanged = <String>[];
  final units = <String, int>{};
  for (final language in config.languages) {
    final existingFile = File(
      p.join(projectDir, languageFile(package, language)),
    );
    final document = exportDocument(
      package: package,
      referenceLanguage: config.reference,
      language: language,
      reference: referenceTree,
      existing: existingFile.existsSync() ? _readJson(existingFile) : null,
    );
    units[language] = document.units.length;
    final file = File(p.join(outDir, '${package}_$language.xlf'));
    final content = writeXliff(document);
    final shown = p.isWithin(projectDir, file.path)
        ? p.relative(file.path, from: projectDir)
        : file.path;
    if (file.existsSync() && file.readAsStringSync() == content) {
      unchanged.add(shown);
      continue;
    }
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
    written.add(shown);
  }
  return TranslationExport(written, unchanged, units);
}

// --- import ------------------------------------------------------------------

/// What [importTranslation] did with one file.
class TranslationImport {
  TranslationImport({
    required this.language,
    required this.file,
    required this.refused,
    required this.imported,
    required this.untranslated,
    required this.warnings,
    required this.findings,
    this.written = false,
  });

  /// The language the file is in.
  final String language;

  /// The language file (relative to the package).
  final String file;

  /// The refused units, each with why; with any, nothing is written.
  final List<String> refused;

  /// The keys taken in.
  final List<String> imported;

  /// The keys without a target.
  final List<String> untranslated;

  /// What does not stop the import (a unit the reference no longer has).
  final List<String> warnings;

  /// What the resource check found on the result.
  final List<ResourceFinding> findings;

  /// Whether the language file was written.
  final bool written;

  /// Whether the import failed: a unit refused or the check found an error.
  bool get failed => refused.isNotEmpty || findings.any((f) => f.isError);
}

/// The texts of [document] for the package whose [reference] texts are
/// given, laid over [existing] (the language's file, or null): the language
/// file to write, or the refused units. [language] is the file's code.
({
  Map<String, Object?> tree,
  List<String> refused,
  List<String> imported,
  List<String> untranslated,
  List<String> warnings,
})
importDocument({
  required XliffDocument document,
  required String language,
  required Map<String, Object?> reference,
  Map<String, Object?>? existing,
}) {
  final refused = <String>[];
  final imported = <String>[];
  final untranslated = <String>[];
  final warnings = <String>[];
  final byId = {for (final unit in document.units) unit.id: unit};
  final translated = <String, String>{}; // key -> text
  final known = <String>{};
  final forms = TomPluralRules.formsOf(language);

  String? textOf(XliffUnit unit, List<String> segments, String referenceText) {
    if (!unit.hasTarget) {
      untranslated.add(unit.key);
      return null;
    }
    final problems = XliffValidation.problems(unit.target!, unit.codes);
    if (problems.isNotEmpty) {
      refused.add('"${unit.key}": ${problems.join('; ')}');
      return null;
    }
    final String text;
    try {
      text = XliffInline.toText(unit.target!, unit.codes);
    } on XliffException catch (e) {
      refused.add('"${unit.key}": $e');
      return null;
    }
    if (TomTextTemplate.isRawText(referenceText)) {
      return '${TomTextTemplate.rawPrefix}'
          '${XliffInline.toDisplay(unit.target!, unit.codes)}';
    }
    try {
      TomTextTemplate.parse(text);
    } on TomTextTemplateException catch (e) {
      refused.add('"${unit.key}": the text does not parse: ${e.detail}');
      return null;
    }
    final source = XliffInline.toText(unit.source, unit.codes);
    if (source != referenceText) {
      warnings.add(
        '"${unit.key}": the reference text changed since the export '
        '(it was "$source"); export again to see the new one',
      );
    }
    return text;
  }

  for (final text in referenceTexts(reference)) {
    if (!text.isCount) {
      final id = unitIdOf(text.key);
      known.add(id);
      final unit = byId[id];
      if (unit == null) continue;
      final value = textOf(unit, text.segments, text.text);
      if (value != null) {
        translated[text.key] = value;
        imported.add(text.key);
      }
      continue;
    }
    final formIds = {
      for (final form in {..._pluralForms}) form: unitIdOf('${text.key}.$form'),
    };
    known.addAll(formIds.values);
    final present = {
      for (final entry in formIds.entries) entry.key: ?byId[entry.value],
    };
    if (present.isEmpty) continue;
    if (present.values.every((unit) => !unit.hasTarget)) {
      untranslated.add(text.key);
      continue;
    }
    final missing = [
      for (final form in forms)
        if (!(present[form]?.hasTarget ?? false)) form,
    ];
    if (missing.isNotEmpty) {
      refused.add(
        '"${text.key}": $language needs the plural form(s) '
        '${missing.join(', ')}, which the file does not translate',
      );
      continue;
    }
    final values = <String, String>{};
    for (final entry in present.entries) {
      if (!entry.value.hasTarget) continue;
      final value = textOf(entry.value, [
        ...text.segments,
        entry.key,
      ], text.countForms![entry.key] ?? text.text);
      if (value == null) continue;
      values[entry.key] = value;
    }
    if (values.length == present.values.where((u) => u.hasTarget).length) {
      for (final entry in values.entries) {
        translated['${text.key}.${entry.key}'] = entry.value;
      }
      imported.add(text.key);
    }
  }
  for (final unit in document.units) {
    if (!known.contains(unit.id)) {
      warnings.add(
        '"${unit.key}" is not a text of the reference any more: left out',
      );
    }
  }
  return (
    tree: _laidOver(reference, existing ?? const {}, translated),
    refused: refused,
    imported: imported,
    untranslated: untranslated,
    warnings: warnings,
  );
}

/// The language file: [existing] with [translated] (dotted key → text) laid
/// over it, in the order of [reference]; the entries of [existing] the
/// reference does not have kept after.
Map<String, Object?> _laidOver(
  Map<String, Object?> reference,
  Map<String, Object?> existing,
  Map<String, String> translated, [
  String prefix = '',
]) {
  final out = <String, Object?>{};
  for (final entry in reference.entries) {
    final key = '$prefix${entry.key}';
    final value = entry.value;
    final own = existing[entry.key];
    if (isStructure(entry.key, value)) continue;
    if (value is Map<String, Object?>) {
      final Map<String, Object?> nested;
      if (isCountText(value)) {
        // Every form the translation has, in CLDR order.
        nested = {
          for (final form in _pluralForms)
            form:
                ?(translated['$key.$form'] ??
                (own is Map<String, Object?> ? own[form] : null)),
        };
      } else {
        nested = _laidOver(
          value,
          own is Map<String, Object?> ? own : const {},
          translated,
          '$key.',
        );
      }
      if (nested.isNotEmpty) out[entry.key] = nested;
    } else if (translated[key] != null) {
      out[entry.key] = translated[key];
    } else if (own != null) {
      out[entry.key] = own;
    }
  }
  for (final entry in existing.entries) {
    if (!out.containsKey(entry.key) && !reference.containsKey(entry.key)) {
      out[entry.key] = entry.value;
    } else if (!out.containsKey(entry.key) &&
        isStructure(entry.key, entry.value)) {
      out[entry.key] = entry.value;
    }
  }
  return out;
}

/// Imports [xliffFile] into the package in [projectDir]: checks every unit,
/// lays the texts over the language file and runs the resource check on the
/// result; writes the file only when no unit is refused and the check finds
/// no error (and not with [dryRun]). Throws a [TomResourcesException] for a
/// file that is no XLIFF 2 of this package.
TranslationImport importTranslation(
  String projectDir,
  File xliffFile, {
  bool dryRun = false,
}) {
  final package = pubspecName(projectDir);
  final XliffDocument document;
  try {
    document = readXliff(xliffFile.readAsStringSync());
  } on XliffException catch (e) {
    throw TomResourcesException('${xliffFile.path}: $e');
  }
  if (document.fileId != package) {
    throw TomResourcesException(
      '${xliffFile.path} holds the texts of "${document.fileId}", not of '
      '$package',
    );
  }
  final referenceLanguage = fromBcp47(document.sourceLanguage);
  final language = fromBcp47(document.targetLanguage);
  final referenceFile = File(
    p.join(projectDir, languageFile(package, referenceLanguage)),
  );
  if (!referenceFile.existsSync()) {
    throw TomResourcesException(
      '${xliffFile.path} is translated from $referenceLanguage, and $package '
      'has no ${languageFile(package, referenceLanguage)}',
    );
  }
  final reference = _readJson(referenceFile);
  final targetPath = languageFile(package, language);
  final targetFile = File(p.join(projectDir, targetPath));
  final existing = targetFile.existsSync() ? _readJson(targetFile) : null;
  final result = importDocument(
    document: document,
    language: language,
    reference: reference,
    existing: existing,
  );
  if (result.refused.isNotEmpty) {
    return TranslationImport(
      language: language,
      file: targetPath,
      refused: result.refused,
      imported: result.imported,
      untranslated: result.untranslated,
      warnings: result.warnings,
      findings: const [],
    );
  }
  final findings = checkPackageTexts(
    projectDir,
    package,
    referenceLanguage: referenceLanguage,
    language: language,
    reference: reference,
    translation: result.tree,
  );
  final failed = findings.any((f) => f.isError);
  final content = encodeTextResources(result.tree);
  var written = false;
  // Why: a file with nothing translated adds no language file of its own.
  final nothing = result.imported.isEmpty && existing == null;
  if (!failed &&
      !dryRun &&
      !nothing &&
      (!targetFile.existsSync() || targetFile.readAsStringSync() != content)) {
    targetFile.parent.createSync(recursive: true);
    targetFile.writeAsStringSync(content);
    written = true;
  }
  return TranslationImport(
    language: language,
    file: targetPath,
    refused: const [],
    imported: result.imported,
    untranslated: result.untranslated,
    warnings: result.warnings,
    findings: findings,
    written: written,
  );
}

/// The resource check of `:tom-resources` ([checkTomResources]) on
/// [package]'s [translation] against its [reference]: the package mounted
/// under its own name, its code found through the package configuration
/// when there is one.
List<ResourceFinding> checkPackageTexts(
  String projectDir,
  String package, {
  required String referenceLanguage,
  required String language,
  required Map<String, Object?> reference,
  required Map<String, Object?> translation,
}) {
  final resources = TomResourcesConfig.load(projectDir);
  final config = TomResourcesConfig(
    languages: [referenceLanguage, language],
    mounts: [ResourceMount(scope: package, package: package)],
    functions: resources?.functions ?? const [],
    scriptEvaluator: resources?.scriptEvaluator ?? false,
  );
  Map<String, String> roots;
  try {
    roots = ResourceSources.ofProject(projectDir).packageRoots;
  } on Object {
    // Why: without a package configuration (no pub get) the code cannot be
    // read; the texts are still checked.
    roots = {package: projectDir};
  }
  return [
    for (final finding in checkTomResources(
      config,
      byLanguage: {
        referenceLanguage: {package: reference},
        language: {package: translation},
      },
      contract: {package: reference},
      packageRoots: roots,
    ))
      // Why: the reference's own faults are reported by :tom-resources;
      // what concerns the import is the language it writes.
      if (finding.message.startsWith('$language "')) finding,
  ];
}

/// The XLIFF files of [package] in [dir]: `<package>_<language>.xlf`.
List<File> translationFilesIn(Directory dir, String package) {
  if (!dir.existsSync()) return const [];
  final pattern = RegExp('^${RegExp.escape(package)}_[A-Za-z0-9_]+\\.xlf\$');
  return [
    for (final entity in dir.listSync())
      if (entity is File && pattern.hasMatch(p.basename(entity.path))) entity,
  ]..sort((a, b) => a.path.compareTo(b.path));
}

Map<String, Object?> _readJson(File file) {
  final Object? json;
  try {
    json = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    throw TomResourcesException('${file.path} is not JSON: ${e.message}');
  }
  if (json is! Map<String, Object?>) {
    throw TomResourcesException('${file.path} must hold a JSON object');
  }
  return json;
}

/// The pubspec name of the package in [projectDir], or its folder's name.
String pubspecName(String projectDir) {
  final file = File(p.join(projectDir, 'pubspec.yaml'));
  final yaml = file.existsSync() ? loadYaml(file.readAsStringSync()) : null;
  final name = yaml is YamlMap ? yaml['name'] : null;
  return name is String ? name : p.basename(p.normalize(projectDir));
}
