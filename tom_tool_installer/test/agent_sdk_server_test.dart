/// The Agent SDK is installed by the user, not shipped: the build's staging
/// and release gate, the installer and the CLI platform choice.
///
///  - **the build** carries exactly the source and nothing of the SDK, and the
///  release gate refuses a build that carries either too little or too much;
///  - **the installer** runs `npm ci --omit=dev` into the target with the
///  probed Node first on `PATH`, checks the tree before calling it
///  installed, and leaves the previous state untouched when anything fails;
///  - **the platform choice** never ends in "no CLI": a Node the locked SDK
///  ships nothing for is refused before anything is downloaded.
///
/// The installer is driven through an injected command runner, because `npm
/// ci` needs a registry and a network. tom_core_agentic's
/// `server_install_test.dart` covers its transport's gate over it, and its
/// `server_packaging_test.dart` the real install.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_llm/tom_llm.dart';
import 'package:tom_tool_installer/agent_sdk.dart';

final String _sep = Platform.pathSeparator;

Directory _tempDir(String prefix) {
  final dir = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

/// Every platform suffix the Agent SDK 0.3.286 ships a CLI package for.
const _sdk0_3_286 = {
  'darwin-arm64',
  'darwin-x64',
  'linux-arm64',
  'linux-arm64-musl',
  'linux-x64',
  'linux-x64-musl',
  'win32-arm64',
  'win32-x64',
};

/// A lockfile that locks the SDK with [platforms] as its CLI packages.
String _lockfile({
  Set<String> platforms = _sdk0_3_286,
  String version = '0.3.286',
}) => jsonEncode({
  'name': 'agent-sdk-server',
  'lockfileVersion': 3,
  'packages': {
    '': {
      'dependencies': {'@anthropic-ai/claude-agent-sdk': '^$version'},
    },
    'node_modules/@anthropic-ai/claude-agent-sdk': {
      'version': version,
      'optionalDependencies': {
        for (final p in platforms) '@anthropic-ai/claude-agent-sdk-$p': version,
      },
    },
  },
});

/// A server source folder: the three files a build carries.
String _source({String? lockfile}) {
  final dir = _tempDir('agent_sdk_source').path;
  File('$dir$_sep$agentSdkServerScriptName').writeAsStringSync('// server');
  File('$dir${_sep}package.json').writeAsStringSync('{"name":"server"}');
  File(
    '$dir$_sep$agentSdkServerLockfileName',
  ).writeAsStringSync(lockfile ?? _lockfile());
  return dir;
}

/// Writes what `npm ci` would leave for a Node on [platform] into [dir].
void _writeInstalledTree(String dir, String platform, {bool withCli = true}) {
  final modules = '$dir${_sep}node_modules';
  final scope = '$modules$_sep@anthropic-ai';
  final sdk = '$scope${_sep}claude-agent-sdk';
  Directory(sdk).createSync(recursive: true);
  File('$sdk${_sep}package.json').writeAsStringSync(
    jsonEncode({
      'name': '@anthropic-ai/claude-agent-sdk',
      'main': 'sdk.mjs',
      'peerDependencies': {'@anthropic-ai/sdk': '>=0.93.0', 'zod': '^4.0.0'},
    }),
  );
  File('$sdk${_sep}sdk.mjs').writeAsStringSync('// entry');
  for (final peer in ['$scope${_sep}sdk', '$modules${_sep}zod']) {
    Directory(peer).createSync(recursive: true);
    File('$peer${_sep}package.json').writeAsStringSync('{}');
  }
  if (!withCli) return;
  final cliDir = '$scope${_sep}claude-agent-sdk-$platform';
  Directory(cliDir).createSync(recursive: true);
  final cli = File(
    '$cliDir$_sep${platform.startsWith('win32-') ? 'claude.exe' : 'claude'}',
  )..writeAsStringSync('#!/bin/sh');
  if (!Platform.isWindows) {
    Process.runSync('chmod', ['+x', cli.path], runInShell: false);
  }
}

/// One command the installer ran.
typedef _Call = ({
  String executable,
  List<String> arguments,
  String workingDirectory,
  Map<String, String> environment,
});

/// Stands in for both `node -p …` and `npm ci`: answers the probe with a
/// stated runtime, and "installs" by writing the tree npm would.
class _FakeCommands {
  _FakeCommands({
    this.nodeVersion = '22.22.3',
    this.platform = 'darwin',
    this.arch = 'arm64',
    this.npmExit = 0,
    this.writeCli = true,
    this.nodeStartFails = false,
    this.execPath = '/opt/agent-sdk-test-node/bin/node',
  });

  final String nodeVersion;
  final String platform;
  final String arch;
  final String execPath;
  final int npmExit;
  final bool writeCli;
  final bool nodeStartFails;
  final calls = <_Call>[];

  bool get ranNpm => calls.any((c) => c.arguments.contains('ci'));

  Future<int> call(
    String executable,
    List<String> arguments, {
    required String workingDirectory,
    required Map<String, String> environment,
    required void Function(String line) onOutput,
  }) async {
    calls.add((
      executable: executable,
      arguments: arguments,
      workingDirectory: workingDirectory,
      environment: environment,
    ));
    if (arguments.contains('-p')) {
      if (nodeStartFails) {
        throw ProcessException(executable, arguments, 'not found', 2);
      }
      for (final line in [nodeVersion, platform, arch, execPath]) {
        onOutput(line);
      }
      return 0;
    }
    if (npmExit != 0) {
      onOutput('npm ERR! code ECONNREFUSED');
      return npmExit;
    }
    _writeInstalledTree(workingDirectory, '$platform-$arch', withCli: writeCli);
    onOutput('added 103 packages in 6s');
    return 0;
  }
}

AgentSdkServerInstaller _installer({
  required String source,
  required String installDir,
  required _FakeCommands commands,
}) => AgentSdkServerInstaller(
  sourceDir: source,
  installDir: installDir,
  runCommand: commands.call,
);

/// The installer's Node, as the transport would hand it over: a path the
/// caller vouches for, probed through the fake runner like any other.
const _node = LlmNodeResolution.explicit('node');

void main() {
  group('the build carries the source and nothing of the SDK', () {
    test('staging writes exactly the three source files, never '
        'node_modules — even from a checkout that has one', () {
      final source = _source();
      _writeInstalledTree(source, 'darwin-arm64');
      final dest = '${_tempDir('agent_sdk_build').path}${_sep}ai';

      final report = stageAgentSdkServer(
        nodeSourceDir: source,
        destination: dest,
      );

      final written =
          Directory(dest)
              .listSync(recursive: true)
              .map((e) => e.path.substring(dest.length + 1))
              .toList()
            ..sort();
      expect(written, [...agentSdkServerSourceFiles]..sort());
      expect(report.files, agentSdkServerSourceFiles);
      expect(Directory('$dest${_sep}node_modules').existsSync(), isFalse);
    });

    test('a stale node_modules from an older build is removed, '
        'not merged into', () {
      final source = _source();
      final dest = '${_tempDir('agent_sdk_build').path}${_sep}ai';
      _writeInstalledTree(dest, 'darwin-arm64');

      stageAgentSdkServer(nodeSourceDir: source, destination: dest);

      expect(Directory('$dest${_sep}node_modules').existsSync(), isFalse);
      expect(verifyAgentSdkServerSource(sourceDir: dest).ok, isTrue);
    });

    test('the release gate refuses a plain flutter build, naming '
        'the step that was skipped', () {
      final exeDir = _tempDir('agent_sdk_plain_build');
      final result = verifyAgentSdkServerSource(
        sourceDir: '${exeDir.path}${_sep}ai',
      );
      expect(result.ok, isFalse);
      expect(result.problems, hasLength(1));
      expect(
        result.problems.single,
        AgentSdkMessage(AgentSdkMessageCode.sourceMissing, {
          'dir': '${exeDir.path}${_sep}ai',
        }),
      );
    });

    test('the release gate refuses a build that carries the SDK '
        '— in node_modules or anywhere else', () {
      final withModules = _source();
      _writeInstalledTree(withModules, 'darwin-arm64');
      final refused = verifyAgentSdkServerSource(sourceDir: withModules);
      expect(refused.ok, isFalse);
      expect(
        refused.problems,
        contains(
          AgentSdkMessage(AgentSdkMessageCode.sourceCarriesNodeModules, {
            'dir': withModules,
          }),
        ),
      );

      final stray = _source();
      Directory(
        '$stray${_sep}vendor$_sep@anthropic-ai${_sep}claude-agent-sdk',
      ).createSync(recursive: true);
      final strayResult = verifyAgentSdkServerSource(sourceDir: stray);
      expect(strayResult.ok, isFalse);
      expect(
        strayResult.problems.map((p) => p.code),
        contains(AgentSdkMessageCode.sourceCarriesSdk),
      );
    });

    test('every source file is required, and the lockfile must '
        'lock the SDK', () {
      for (final name in agentSdkServerSourceFiles) {
        final source = _source();
        File('$source$_sep$name').deleteSync();
        final result = verifyAgentSdkServerSource(sourceDir: source);
        expect(result.ok, isFalse, reason: 'removing $name was ignored');
        expect(
          result.problems,
          contains(
            AgentSdkMessage(AgentSdkMessageCode.sourceFileMissing, {
              'name': name,
              'path': '$source$_sep$name',
            }),
          ),
        );
      }
      final noSdk = _source(lockfile: jsonEncode({'packages': {}}));
      final result = verifyAgentSdkServerSource(sourceDir: noSdk);
      expect(result.ok, isFalse);
      expect(
        result.problems.map((p) => p.code),
        contains(AgentSdkMessageCode.lockfileWithoutSdk),
      );
    });
  });

  group('the installer', () {
    test('an npm failure is reported with its last lines and '
        'leaves nothing behind', () async {
      final appData = _tempDir('agent_sdk_app_data').path;
      final installDir = AgentSdkServerInstaller.installDirFor(appData);
      final installer = _installer(
        source: _source(),
        installDir: installDir,
        commands: _FakeCommands(npmExit: 1),
      );

      final progress = <AgentSdkMessage>[];
      final result = await installer.install(
        node: _node,
        onProgress: progress.add,
      );

      expect(result.ok, isFalse);
      expect(result.failure!.code, AgentSdkMessageCode.npmFailed);
      expect(result.failure!.params['exitCode'], 1);
      expect(
        (result.failure!.params['tail']! as List).join(' | '),
        contains('ECONNREFUSED'),
      );
      expect(progress.map((p) => p.code), [
        AgentSdkMessageCode.checkingNode,
        AgentSdkMessageCode.installing,
        AgentSdkMessageCode.runningNpm,
        for (final _ in result.failure!.params['tail']! as List)
          AgentSdkMessageCode.npmOutput,
      ]);
      expect(Directory(installDir).existsSync(), isFalse);
      expect(Directory('$installDir.installing').existsSync(), isFalse);
      expect(installer.state, AgentSdkServerInstallState.notInstalled);
    });

    test('a failed reinstall leaves the previous install '
        'working', () async {
      final appData = _tempDir('agent_sdk_app_data').path;
      final installDir = AgentSdkServerInstaller.installDirFor(appData);
      final source = _source();
      expect(
        (await _installer(
          source: source,
          installDir: installDir,
          commands: _FakeCommands(),
        ).install(node: _node)).ok,
        isTrue,
      );

      final again = _installer(
        source: source,
        installDir: installDir,
        commands: _FakeCommands(npmExit: 1),
      );
      expect((await again.install(node: _node)).ok, isFalse);
      expect(again.state, AgentSdkServerInstallState.installed);
    });

    test('a tree npm produced without a CLI fails the '
        'post-install check and is not called installed', () async {
      final appData = _tempDir('agent_sdk_app_data').path;
      final installDir = AgentSdkServerInstaller.installDirFor(appData);
      final installer = _installer(
        source: _source(),
        installDir: installDir,
        commands: _FakeCommands(writeCli: false),
      );

      final result = await installer.install(node: _node);

      expect(result.ok, isFalse);
      expect(result.failure!.code, AgentSdkMessageCode.installCheckFailed);
      expect(
        (result.failure!.params['problems']! as List<AgentSdkMessage>).map(
          (p) => p.code,
        ),
        contains(AgentSdkMessageCode.cliNone),
      );
      expect(installer.state, AgentSdkServerInstallState.notInstalled);
    });

    test('no Node, or an old one, stops before npm with the '
        'probe\'s own sentence', () async {
      final appData = _tempDir('agent_sdk_app_data').path;
      final missing = _FakeCommands(nodeStartFails: true);
      final result = await _installer(
        source: _source(),
        installDir: AgentSdkServerInstaller.installDirFor(appData),
        commands: missing,
      ).install(node: _node);
      expect(result.ok, isFalse);
      expect(result.failure, agentSdkNodeNotRunnable('node'));
      expect(
        result.failure,
        const AgentSdkMessage(AgentSdkMessageCode.nodeNotRunnable, {
          'path': 'node',
          'floor': requiredNodeMajorVersion,
        }),
      );
      expect(missing.ranNpm, isFalse);

      final old = _FakeCommands(nodeVersion: '18.20.0');
      final tooOld = await _installer(
        source: _source(),
        installDir: AgentSdkServerInstaller.installDirFor(appData),
        commands: old,
      ).install(node: _node);
      expect(
        tooOld.failure,
        const AgentSdkMessage(AgentSdkMessageCode.nodeTooOld, {
          'path': 'node',
          'major': 18,
          'floor': requiredNodeMajorVersion,
        }),
      );
      expect(old.ranNpm, isFalse);
    });

    test('a build with no server source cannot install, and says '
        'which build step was skipped', () async {
      final appData = _tempDir('agent_sdk_app_data').path;
      final commands = _FakeCommands();
      final result = await _installer(
        source: '${_tempDir('agent_sdk_no_source').path}${_sep}ai',
        installDir: AgentSdkServerInstaller.installDirFor(appData),
        commands: commands,
      ).install(node: _node);
      expect(result.ok, isFalse);
      expect(result.failure!.code, AgentSdkMessageCode.installSourceMissing);
      expect(result.failure!.params['files'], agentSdkServerSourceFiles);
      expect(commands.calls, isEmpty);
    });
  });

  group('the CLI platform choice never ends in "none"', () {
    test('Windows on ARM gets the arm64 CLI when the SDK ships '
        'one', () {
      final choice = chooseAgentSdkPlatform(
        nodePlatform: 'win32',
        nodeArch: 'arm64',
        shipped: _sdk0_3_286,
      );
      expect(choice.platform, 'win32-arm64');
    });

    test('Windows on ARM with an SDK that ships only x64 REFUSES, '
        'naming the x64-Node remedy — it does not fall back to an x64 CLI the '
        'SDK would never find', () {
      final choice = chooseAgentSdkPlatform(
        nodePlatform: 'win32',
        nodeArch: 'arm64',
        shipped: _sdk0_3_286.difference({'win32-arm64'}),
        sdkVersion: '0.3.1',
      );
      expect(choice.ok, isFalse);
      expect(choice.platform, isNull);
      expect(
        choice.refusal,
        const AgentSdkMessage(AgentSdkMessageCode.platformWindowsOnArm, {
          'sdkVersion': '0.3.1',
          'floor': requiredNodeMajorVersion,
        }),
      );
    });

    test('an arch or OS the SDK has no CLI for refuses rather '
        'than installing a tree with nothing to spawn', () {
      for (final (os, arch) in [
        ('win32', 'ia32'),
        ('freebsd', 'x64'),
        ('linux', 'ppc64'),
      ]) {
        final choice = chooseAgentSdkPlatform(
          nodePlatform: os,
          nodeArch: arch,
          shipped: _sdk0_3_286,
        );
        expect(choice.ok, isFalse, reason: '$os-$arch');
        expect(
          choice.refusal,
          AgentSdkMessage(AgentSdkMessageCode.platformUnsupported, {
            'sdkVersion': null,
            'platform': '$os-$arch',
          }),
        );
      }
      // Linux accepts the musl build alone: the SDK picks by libc.
      expect(
        chooseAgentSdkPlatform(
          nodePlatform: 'linux',
          nodeArch: 'x64',
          shipped: const {'linux-x64-musl'},
        ).platform,
        'linux-x64',
      );
    });

    test('the installer refuses a Node whose platform the locked '
        'SDK skips BEFORE downloading anything', () async {
      final appData = _tempDir('agent_sdk_app_data').path;
      final commands = _FakeCommands(platform: 'win32', arch: 'arm64');
      final result = await _installer(
        source: _source(
          lockfile: _lockfile(
            platforms: _sdk0_3_286.difference({'win32-arm64'}),
          ),
        ),
        installDir: AgentSdkServerInstaller.installDirFor(appData),
        commands: commands,
      ).install(node: _node);
      expect(result.ok, isFalse);
      expect(result.failure!.code, AgentSdkMessageCode.platformWindowsOnArm);
      expect(commands.ranNpm, isFalse);
    });
  });

  group('which npm the installer runs', () {
    /// The npm call the installer made with [commands].
    Future<_Call> npmCall(_FakeCommands commands) async {
      final appData = _tempDir('agent_sdk_app_data').path;
      final result = await _installer(
        source: _source(),
        installDir: AgentSdkServerInstaller.installDirFor(appData),
        commands: commands,
      ).install(node: _node);
      expect(result.ok, isTrue, reason: '${result.failure}');
      return commands.calls.singleWhere((c) => c.arguments.contains('ci'));
    }

    test('the npm-cli.js beside the Windows node.exe, run by that '
        'Node', () async {
      final bin = _tempDir('agent_sdk_node_win').path;
      final cli = File(
        '$bin${_sep}node_modules${_sep}npm${_sep}bin$_sep'
        'npm-cli.js',
      )..createSync(recursive: true);
      final node = '$bin${_sep}node.exe';
      final npm = await npmCall(_FakeCommands(execPath: node));
      expect(npm.executable, node);
      expect(npm.arguments.first, cli.path);
      expect(npm.arguments, containsAllInOrder(['ci', '--omit=dev']));
    });

    test('the npm-cli.js of a POSIX prefix (bin/node beside '
        'lib/node_modules/npm), run by that Node', () async {
      final prefix = _tempDir('agent_sdk_node_posix').path;
      final cli = File(
        '$prefix${_sep}lib${_sep}node_modules${_sep}npm$_sep'
        'bin${_sep}npm-cli.js',
      )..createSync(recursive: true);
      final node = '$prefix${_sep}bin${_sep}node';
      final npm = await npmCall(_FakeCommands(execPath: node));
      expect(npm.executable, node);
      expect(npm.arguments.first, cli.path);
    });

    test('with no npm beside the Node, npm on PATH: npm.cmd on '
        'Windows, npm elsewhere', () async {
      final bin = _tempDir('agent_sdk_node_bare').path;
      final npm = await npmCall(_FakeCommands(execPath: '$bin${_sep}node'));
      expect(npm.executable, Platform.isWindows ? 'npm.cmd' : 'npm');
      expect(npm.arguments.first, 'ci');
    });

    test('the production runner starts a .cmd through the shell, with '
        'its arguments, output and exit code (the npm.cmd fallback)', () async {
      final dir = _tempDir('agent_sdk_npm_cmd').path;
      // `%*` as npm.cmd forwards its arguments: cmd splits `%1`, `%2` at
      // `=` too (`--omit=dev` would read as `--omit` and `dev`).
      final script = File('$dir${_sep}npm.cmd')
        ..writeAsStringSync('@echo off\r\necho npm-stub %*\r\nexit /b 7\r\n');
      final lines = <String>[];
      final code = await runAgentSdkCommand(
        script.path,
        const ['ci', '--omit=dev'],
        workingDirectory: dir,
        environment: const {},
        onOutput: lines.add,
      );
      expect(code, 7);
      expect(lines, contains('npm-stub ci --omit=dev'));
    }, testOn: 'windows');
  });

  group('the messages are values', () {
    test('AGENTSDKREASONS1-T1: equality counts the code and the parameters, '
        'lists by content', () {
      const a = AgentSdkMessage(AgentSdkMessageCode.platformNotShipped, {
        'sdkVersion': '0.3.1',
        'platform': 'linux-ppc64',
        'shipped': ['darwin-arm64', 'linux-x64'],
      });
      final b = AgentSdkMessage(AgentSdkMessageCode.platformNotShipped, {
        'sdkVersion': '0.3.1',
        'platform': 'linux-ppc64',
        'shipped': ['darwin-arm64', 'linux-x64'].toList(),
      });
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          const AgentSdkMessage(AgentSdkMessageCode.platformNotShipped, {
            'sdkVersion': '0.3.1',
            'platform': 'linux-ppc64',
            'shipped': ['darwin-arm64'],
          }),
        ),
      );
    });

    test('AGENTSDKREASONS1-T2: toString is the developer form, not a '
        'sentence', () {
      expect(
        agentSdkNodeTooOld('/usr/local/bin/node', 16).toString(),
        'agentSdk.nodeTooOld (path: /usr/local/bin/node, major: 16, '
        'floor: $requiredNodeMajorVersion)',
      );
      expect(
        const AgentSdkMessage(AgentSdkMessageCode.checkingInstall).toString(),
        'agentSdk.checkingInstall',
      );
    });

    test('AGENTSDKREASONS1-T3: a missing Node carries the floor and the '
        'search\'s findings', () {
      const node = LlmNodeResolution(
        executable: null,
        version: null,
        looked: [],
        setting: null,
        pathEntries: [],
      );
      final message = agentSdkNodeMissing(node);
      expect(message.code, AgentSdkMessageCode.nodeMissing);
      expect(message.params['floor'], requiredNodeMajorVersion);
      expect(message.params['findings'], [isA<LlmNodeNothingLooked>()]);
    });

    test('AGENTSDKREASONS1-T4: a staging failure carries its problem', () {
      final missing = '${_tempDir('agent_sdk_staging_missing').path}${_sep}x';
      expect(
        () => stageAgentSdkServer(
          nodeSourceDir: missing,
          destination: '${_tempDir('agent_sdk_staging_dest').path}${_sep}ai',
        ),
        throwsA(
          isA<AgentSdkStagingException>().having(
            (e) => e.problem,
            'problem',
            AgentSdkMessage(AgentSdkMessageCode.stagingSourceMissing, {
              'dir': missing,
            }),
          ),
        ),
      );
    });
  });
}
