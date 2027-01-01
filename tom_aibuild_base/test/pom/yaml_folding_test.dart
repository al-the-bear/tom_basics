/// The POM writes new running-state YAML files byte for byte as the
/// extension and the TypeScript API do: long strings folded at the writer's
/// line width (npm `yaml` 2.9's `foldFlowLines`, literal or folded blocks).
///
/// The expected texts in `test/fixtures/yaml_folding/` were rendered by the
/// TypeScript API's own writers (`generate.js`: `renderQueueEntry`,
/// `renderQueueInboxItem`, the prompt panel's and the chat variables'
/// writers) and by npm `yaml` for random documents (`generate_random.js`);
/// regenerate them with those scripts when the TypeScript side changes.
/// Where npm writes a text that reads back as another string
/// (`departures.json`), the POM departs from it and writes one that keeps
/// the value.
///
/// Test IDs: AIBBAS-YFL-1..8.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/pom.dart';
import 'package:yaml/yaml.dart';

final _dir = p.join('test', 'fixtures', 'yaml_folding');

String _text(String name) => File(p.join(_dir, name)).readAsStringSync();

Map<String, Object?> _input(String name) =>
    jsonDecode(_text('$name.json')) as Map<String, Object?>;

/// `a.meta.updated` as the time a write stamps.
DateTime _stampOf(Map<String, Object?> entry) =>
    DateTime.parse((entry['meta']! as Map)['updated'] as String);

/// [json] with every string cut to its first ten characters.
Object? _shortened(Object? json) => switch (json) {
  final String s => s.length > 10 ? s.substring(0, 10) : s,
  final Map<String, Object?> m => {
    for (final e in m.entries) e.key: _shortened(e.value),
  },
  final List<Object?> l => [for (final v in l) _shortened(v)],
  _ => json,
};

Object? _plain(Object? n) => switch (n) {
  final YamlMap m => {for (final e in m.entries) '${e.key}': _plain(e.value)},
  final YamlList l => [for (final v in l) _plain(v)],
  _ => n,
};

/// Whether the YAML [text] reads back as [value].
bool _readsBack(String text, Object? value) =>
    jsonEncode(_plain(loadYaml(text))) == jsonEncode(value);

void main() {
  late Directory tmp;
  late Pom pom;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('yaml_folding_');
    final root = p.join(tmp.resolveSymbolicLinksSync(), 'root');
    Directory(p.join(root, '_ai')).createSync(recursive: true);
    pom = Pom(aiFolder: p.join(root, '_ai'), root: root, host: 'host1');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  const entryName = 'host1_ws_270101_090000_q.prompt.entry.queue.yaml';

  test('AIBBAS-YFL-1: a new queue entry is written as renderQueueEntry '
      'writes it, long texts folded at 120', () {
    final entry = _input('entry.entry.queue.yaml');
    final r = pom.queue.writeEntry(
      entryName,
      entry,
      createOnly: true,
      now: _stampOf(entry),
    );
    expect(r.ok, isTrue, reason: r.error);
    expect(
      File(p.join(pom.queue.folder, entryName)).readAsStringSync(),
      _text('entry.entry.queue.yaml'),
    );
  });

  test('AIBBAS-YFL-2: a new inbox file is written as renderQueueInboxItem '
      'writes it', () {
    final name = queueInboxFileName('host1', 'ws', DateTime(2027), 't1');
    final r = pom.queue.writeInboxItem(name, _input('inbox.inbox.queue.yaml'));
    expect(r.ok, isTrue, reason: r.error);
    expect(File(r.path!).readAsStringSync(), _text('inbox.inbox.queue.yaml'));
  });

  test('AIBBAS-YFL-3: a new long value in an existing file is folded as a '
      'fresh file would be', () {
    final entry = _input('entry.entry.queue.yaml');
    pom.queue.writeEntry(
      entryName,
      _shortened(entry)! as Map<String, Object?>,
      now: _stampOf(entry),
    );
    final r = pom.queue.updateEntry(
      entryName,
      (_) => entry,
      now: _stampOf(entry),
    );
    expect(r.ok, isTrue, reason: r.error);
    expect(
      File(p.join(pom.queue.folder, entryName)).readAsStringSync(),
      _text('entry.entry.queue.yaml'),
    );
  });

  test('AIBBAS-YFL-4: the panel state folds at 120, the chat variables at '
      '80, as their writers do', () {
    expect(
      renderRunningState(
        _input('generic.prompt-panel.yaml'),
        RunningStateFormat.yaml,
      ),
      _text('generic.prompt-panel.yaml'),
    );
    expect(
      renderRunningState(
        _input('chat.chatvariable.yaml'),
        RunningStateFormat.chatVariablesYaml,
      ),
      _text('chat.chatvariable.yaml'),
    );
    expect(RunningStateFormat.yaml.lineWidth, 120);
    expect(RunningStateFormat.chatVariablesYaml.lineWidth, 80);
  });

  test('AIBBAS-YFL-5: renderYamlDocument keeps width 0 by default: nothing '
      'folds (the document edits\' width)', () {
    final generic = _input('generic.width0.yaml');
    expect(renderYamlDocument(generic), _text('generic.width0.yaml'));
    expect(
      renderYamlDocument(generic),
      isNot(_text('generic.prompt-panel.yaml')),
    );
  });

  test('AIBBAS-YFL-6: random documents render as npm yaml renders them at '
      'the widths 0, 80 and 120, wherever npm\'s text reads back as its '
      'value; where it does not, the POM\'s does', () {
    final cases = jsonDecode(_text('random.json')) as List<Object?>;
    final failures = <String>[];
    var departures = 0;
    for (final (i, c) in cases.indexed) {
      final m = c! as Map<String, Object?>;
      final got = renderYamlDocument(m['doc'], lineWidth: m['w']! as int);
      if (_readsBack(m['text']! as String, m['doc'])) {
        if (got != m['text']) failures.add('case $i at width ${m['w']}');
      } else {
        departures++;
        if (!_readsBack(got, m['doc'])) {
          failures.add('case $i at width ${m['w']} does not read back');
        }
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
    expect(cases, hasLength(75));
    expect(departures, lessThan(cases.length ~/ 2));
  });

  test('AIBBAS-YFL-8: where npm yaml writes a text that reads back as another '
      'string, the POM writes one that reads back as the value', () {
    final departures = jsonDecode(_text('departures.json')) as List<Object?>;
    for (final d in departures.cast<Map<String, Object?>>()) {
      final doc = d['doc']! as Map<String, Object?>;
      final got = renderYamlDocument(doc, lineWidth: 120);
      expect(_readsBack(d['npm']! as String, doc), isFalse, reason: '$doc');
      expect(_readsBack(got, doc), isTrue, reason: got);
    }
    expect(departures, hasLength(3));
  });

  test(
    'AIBBAS-YFL-7: a text with a line longer than the width and no space '
    'to fold at falls back to a literal block; one that fits stays literal',
    () {
      final long = 'x' * 130;
      expect(
        renderYamlDocument({'t': '$long\nshort'}, lineWidth: 120),
        't: |-\n  $long\n  short\n',
      );
      expect(
        renderYamlDocument({'t': 'one\ntwo'}, lineWidth: 120),
        't: |-\n  one\n  two\n',
      );
      final words = List.filled(40, 'word').join(' ');
      expect(
        renderYamlDocument({'t': '$words\nend'}, lineWidth: 120),
        startsWith('t: >-\n  '),
      );
    },
  );
}
