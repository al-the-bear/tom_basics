/// Native v2 executor for `:publish`: the selected packages go to pub.dev
/// from a staged copy, in build order (a dependency before its consumers).
///
/// Per package:
///
/// 1. a package already on pub.dev at its version is passed; the version
///    limit's wait (12 versions a day) is computed before anything is
///    staged, and waited out;
/// 2. its reflection segment must be current and committed
///    (`reflection_segment.dart`);
/// 3. the stage: its committed files with path dependencies as versions
///    (`stage.dart`), refused when the working tree's version is not
///    committed;
/// 4. the dry run must be clean but for the package's accepted warnings
///    (`dry_run_check.dart`), tried again while a dependency published a
///    moment ago is not resolvable yet;
/// 5. the published packages that accept it must still compile against the
///    stage (`dependents.dart`);
/// 6. the upload (not with `--dry-run`), waited out on pub.dev's rate
///    limit; then until pub.dev's API lists the version, so the next
///    package's dry run resolves it;
/// 7. after an upload, the consumers' locks below the Tom root move onto the
///    release (`:locks --consumers-of <name> --target-version <version>`,
///    in process): the pub cache's version listing of the package dropped,
///    `LOCK <repository> TAB <lock>` for each tracked lock it changed. A
///    held or failed consumer fails the package's item (the run exits 1),
///    but the release is out and the run goes on.
///
/// A package that fails before its upload stops the rest of the run: its
/// consumers would resolve the version that did not go out. `--scan` and
/// `--verify` only read (`scan.dart`, `verify.dart`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

import '../../executors/locks_executor.dart';
import 'dependents.dart';
import 'dry_run_check.dart';
import 'pub_dev_api.dart';
import 'rate_limit.dart';
import 'reflection_segment.dart';
import 'scan.dart';
import 'stage.dart';
import 'verify.dart';

/// The name of the command.
const String publishCommandName = 'publish';

/// Waits [d] (tests hand one that returns at once).
typedef PublishSleeper = Future<void> Function(Duration d);

/// Moves the consumers of [name] [version] onto the release after its
/// upload; [dir] is the package. Writes its report to [sink]; exit 0, 1
/// when a consumer is held or failed, 2 when nothing could be moved.
/// [raise]: a consumer whose own constraint excludes the release is raised
/// to it when its analyze then passes (`--no-raise` turns it off).
typedef ConsumersMove = Future<int> Function(
  String dir,
  String name,
  String version,
  StringSink sink, {
  bool raise,
});

/// [moveConsumers] over the Tom root above [dir].
Future<int> moveConsumersOfRelease(
  String dir,
  String name,
  String version,
  StringSink sink, {
  bool raise = true,
}) async {
  final tomRoot = findTomRoot(dir);
  if (tomRoot == null) {
    sink.writeln('no Tom root (.tom/tom_root.yaml) above $dir');
    return 2;
  }
  return moveConsumers(
    tomRoot: tomRoot,
    name: name,
    version: version,
    sink: sink,
    raise: raise,
  );
}

/// Runs `:publish` per package of the selection.
class PublishExecutor extends CommandExecutor {
  PublishExecutor({
    this.out,
    PubDevApi? api,
    ProbeRunner? runner,
    PublishSleeper? sleep,
    DateTime Function()? clock,
    this.segmentCheck,
    this.dependentsCheck,
    ConsumersMove? consumersMove,
  }) : consumersMove = consumersMove ?? moveConsumersOfRelease,
       api = api ?? HttpPubDevApi(),
       runner = runner ?? runProbeCommand,
       sleep = sleep ?? Future<void>.delayed,
       clock = clock ?? DateTime.now;

  /// Where the report goes (tests); default stdout.
  final StringSink? out;
  final PubDevApi api;

  /// Runs pub (and the probes) — tests hand a stub.
  final ProbeRunner runner;
  final PublishSleeper sleep;
  final DateTime Function() clock;

  /// The reflection segment check; default [checkReflectionSegment].
  final Future<String?> Function(String dir)? segmentCheck;

  /// The dependents check of a stage; default [DependentsCheck].
  final Future<DependentsReport> Function(String stage, String name)?
  dependentsCheck;

  /// Step 7, the consumers' locks; default [moveConsumersOfRelease].
  final ConsumersMove consumersMove;

  /// The package that failed; the run publishes nothing after it.
  String? _failed;

  StringSink get _sink => out ?? stdout;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final dir = context.path;
    final pubspec = File(p.join(dir, 'pubspec.yaml'));
    if (!pubspec.existsSync()) {
      return ItemResult.success(
        path: dir,
        name: context.name,
        message: 'skipped (no pubspec.yaml)',
      );
    }
    final o = args.optionsFor(publishCommandName);
    final workspace = findWorkspaceRootOrNull(dir) ?? dir;
    final scratch = p.join(workspace, 'ztmp');
    if (o['scan'] == true) return _scan(context, scratch);
    if (o['verify'] == true) return _verify(context, o, scratch);
    return _publish(context, o, scratch, dryRun: args.dryRun);
  }

  Future<ItemResult> _scan(CommandContext context, String scratch) async {
    final r = await scanPackage(
      context.path,
      api,
      scratch: p.join(scratch, 'publish_scan'),
    );
    _sink.writeln(
      '${r.state.padRight(10)} ${r.name} ${r.version}'
      '${r.detail.isEmpty ? '' : '  ${r.detail}'}',
    );
    return r.state == 'ERROR'
        ? ItemResult.failure(
            path: context.path,
            name: context.name,
            error: r.detail,
          )
        : ItemResult.success(
            path: context.path,
            name: context.name,
            message: r.state,
          );
  }

  Future<ItemResult> _verify(
    CommandContext context,
    Map<String, dynamic> o,
    String scratch,
  ) async {
    final verifier = PublishedTestsVerifier(
      api: api,
      work: p.join(scratch, 'published_tests'),
      runner: runner,
      allowDrift: o['allow-drift'] == true,
    );
    final r = o['preflight'] == true
        ? await verifier.preflight(context.path)
        : await verifier.verify(context.path);
    _sink.writeln('${r.status.padRight(7)} ${r.text}');
    if (r.tail.isNotEmpty) {
      for (final l in r.tail.split('\n')) {
        _sink.writeln('    $l');
      }
    }
    final strict = o['strict'] == true;
    if (r.failed || (strict && r.status == 'SKIP')) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: '${r.status}: ${r.text}',
      );
    }
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: r.status,
    );
  }

  ItemResult _refuse(CommandContext context, String name, String why) {
    _failed ??= name;
    _sink.writeln('== $name $why');
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: why,
    );
  }

  Future<ItemResult> _publish(
    CommandContext context,
    Map<String, dynamic> o,
    String scratch, {
    required bool dryRun,
  }) async {
    final dir = context.path;
    final y = loadYaml(File(p.join(dir, 'pubspec.yaml')).readAsStringSync());
    final spec = y is YamlMap ? y : YamlMap();
    final name = '${spec['name']}';
    final version = '${spec['version']}';
    if (_failed != null) {
      return ItemResult.failure(
        path: dir,
        name: context.name,
        error: 'not published: $_failed failed before it',
      );
    }
    // The stage drops publish_to, so an internal package would reach
    // pub.dev: it is left out.
    if ('${spec['publish_to'] ?? ''}'.trim() == 'none') {
      _sink.writeln('== $name is publish_to: none (internal) - left out');
      return ItemResult.success(
        path: dir,
        name: context.name,
        message: 'internal',
      );
    }

    // Before staging: already there, or the version limit's wait.
    PublishedPackage? published;
    try {
      published = await api.package(name);
    } on PubDevApiUnavailable catch (e) {
      return _refuse(context, name, 'REFUSED: ${e.reason}');
    }
    if (!dryRun && (published?.has(version) ?? false)) {
      _sink.writeln('== $name $version ALREADY ON PUB.DEV');
      return ItemResult.success(
        path: dir,
        name: context.name,
        message: 'already published',
      );
    }
    final wait = versionLimitWait([
      for (final v in published?.versions ?? const <PublishedVersion>[])
        ?v.published,
    ], clock().toUtc());
    if (wait > Duration.zero) {
      final at = clock().add(wait);
      final hhmm =
          '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
      if (dryRun) {
        _sink.writeln(
          '   $name: pub.dev takes no new version before $hhmm '
          '($pubVersionLimit in 24 h)',
        );
      } else {
        _sink.writeln(
          '   $name: pub.dev takes no new version before $hhmm '
          '($pubVersionLimit in 24 h); waiting ${wait.inSeconds}s',
        );
        await sleep(wait);
      }
    }

    // The segment, the stage.
    final segment = await (segmentCheck ?? checkReflectionSegment)(dir);
    if (segment != null) return _refuse(context, name, 'REFUSED: $segment');
    final stage = p.join(scratch, 'publish_stage', name);
    try {
      await stagePackage(dir, stage);
    } on StageException catch (e) {
      return _refuse(context, name, 'STAGE FAILED: $e');
    }
    final stagedText = File(p.join(stage, 'pubspec.yaml')).readAsStringSync();
    final staged = '${(loadYaml(stagedText) as YamlMap)['version']}';
    if (staged != version) {
      return _refuse(
        context,
        name,
        ': the working tree says $version, HEAD $staged - commit the version '
        'first',
      );
    }
    final tool = stagedText.contains('sdk: flutter') ? 'flutter' : 'dart';

    // The dry run; a dependency published a moment ago may not resolve yet.
    var (code, res) = (0, '');
    for (var attempt = 1; attempt <= 11; attempt++) {
      (code, res) = await runner([tool, 'pub', 'publish', '--dry-run'], stage);
      if (!res.contains("doesn't match any versions") || attempt == 11) break;
      if (attempt == 1) {
        _sink.writeln(
          '   $name: a dependency is not resolvable yet, trying again every '
          '30 s',
        );
      }
      await sleep(const Duration(seconds: 30));
    }
    final List<AcceptedWarning> accepted;
    try {
      accepted = acceptedWarningsOf(dir);
    } on AcceptedWarningsException catch (e) {
      return _refuse(context, name, 'REFUSED: $e');
    }
    final (clean, lines) = checkDryRun(res, accepted);
    for (final l in lines) {
      _sink.writeln('   $l');
    }
    if (!clean) {
      final tail = res.trimRight().split('\n');
      for (final l in tail.skip(tail.length > 25 ? tail.length - 25 : 0)) {
        _sink.writeln(l);
      }
      return _refuse(context, name, 'DRY-RUN NOT CLEAN');
    }

    // The published packages that accept it.
    final report =
        await (dependentsCheck ??
            (stage, name) => DependentsCheck(
              api: api,
              work: p.join(scratch, 'dependents_check', name),
              runner: runner,
              jobs: int.tryParse('${o['jobs'] ?? ''}') ?? 4,
              newestOnly: o['newest-only'] == true,
            ).run(stage))(stage, name);
    for (final l in report.lines) {
      _sink.writeln('   $l');
    }
    if (report.code == 1) {
      return _refuse(
        context,
        name,
        'REFUSED: it breaks published dependents (above) - restore the API, '
        'or release it as a new major',
      );
    }
    if (report.code != 0) {
      return _refuse(
        context,
        name,
        'REFUSED: the dependents check could not run (above)',
      );
    }
    if (dryRun) {
      _sink.writeln(
        '== $name $version DRY RUN CLEAN, NO DEPENDENT BREAKS (not published)',
      );
      return ItemResult.success(
        path: dir,
        name: context.name,
        message: 'dry run clean',
      );
    }

    // The upload.
    var uploaded = false;
    for (var attempt = 1; attempt <= 12; attempt++) {
      final (_, pub) = await runner([tool, 'pub', 'publish', '--force'], stage);
      if (pub.contains('Successfully uploaded')) {
        final now = clock();
        _sink.writeln(
          '== $name $version PUBLISHED '
          '(${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')})',
        );
        uploaded = true;
        break;
      }
      // The API may still serve the old list a minute after an upload.
      if (pub.contains('already exists')) {
        _sink.writeln(
          '== $name $version ALREADY ON PUB.DEV (the upload answered so)',
        );
        uploaded = true;
        break;
      }
      if (pub.contains('rate limit')) {
        List<DateTime> times;
        try {
          times = [
            for (final v
                in (await api.package(name))?.versions ??
                    const <PublishedVersion>[])
              ?v.published,
          ];
        } on PubDevApiUnavailable {
          times = const [];
        }
        final retry = rateLimitRetryWait(times, clock().toUtc());
        _sink.writeln('   $name rate-limited, waiting ${retry.inSeconds}s');
        await sleep(retry);
        continue;
      }
      final tail = pub.trimRight().split('\n');
      for (final l in tail.skip(tail.length > 15 ? tail.length - 15 : 0)) {
        _sink.writeln(l);
      }
      return _refuse(context, name, 'PUBLISH FAILED');
    }
    if (!uploaded) return _refuse(context, name, 'gave up after retries');

    // The next package's dry run resolves through the same API.
    for (var i = 1; i <= 60; i++) {
      try {
        if ((await api.package(name))?.has(version) ?? false) break;
      } on PubDevApiUnavailable {
        // Asked again below.
      }
      if (i == 1) {
        _sink.writeln("   waiting until pub.dev's API lists $name $version");
      }
      await sleep(const Duration(seconds: 10));
    }

    // A publish does not reach the consumers by itself.
    _sink.writeln(
      "   moving the consumers' locks: :locks --consumers-of $name "
      '--target-version $version',
    );
    final indented = _IndentedSink(_sink, '   ');
    final moved = await consumersMove(
      dir,
      name,
      version,
      indented,
      raise: o['no-raise'] != true,
    );
    indented.flush();
    if (moved != 0) {
      final why = moved == 1
          ? 'consumers held or failed (above) - file them in their quests'
          : "the consumers' locks were not moved (above)";
      _sink.writeln('== $name $version: $why');
      return ItemResult.failure(
        path: dir,
        name: context.name,
        error: 'published; $why',
      );
    }
    return ItemResult.success(
      path: dir,
      name: context.name,
      message: 'published',
    );
  }
}

/// Writes each line to [inner] behind [prefix].
class _IndentedSink implements StringSink {
  _IndentedSink(this.inner, this.prefix);

  final StringSink inner;
  final String prefix;
  final _line = StringBuffer();

  @override
  void write(Object? object) {
    final parts = '$object'.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        inner.writeln('$prefix$_line');
        _line.clear();
      }
      _line.write(parts[i]);
    }
  }

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  /// Writes a last line without its newline.
  void flush() {
    if (_line.isEmpty) return;
    inner.writeln('$prefix$_line');
    _line.clear();
  }
}
