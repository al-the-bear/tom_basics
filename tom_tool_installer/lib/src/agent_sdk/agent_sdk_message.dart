// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// What the Agent SDK server's installer, its checks and its Node probe have
/// to say, as values: a code and the parameters its wording takes.
///
/// The package depends on nothing that could word them (no Tom Core, no
/// resource file), so it says nothing to a user: `tom_tool_installer_ui`
/// words an [AgentSdkMessage] (`agentSdkMessageText`) in its reader's
/// language, wherever the message is shown — the availability gate, the
/// install dialog, a build log. [AgentSdkMessage.toString] is the developer's
/// form (`agentSdk.nodeTooOld (path: /usr/local/bin/node, major: 16, ...)`),
/// for logs and command-line tools.
library;

/// One thing the Agent SDK server's installer, its checks or its Node probe
/// says. The parameters each code takes are named on the code.
enum AgentSdkMessageCode {
  // ─── The Node the server runs on ────────────────────────────────────────

  /// No Node at or above the floor was found. `floor` (int), `findings`
  /// (`List<LlmNodeFinding>`: where the search looked and what it found).
  nodeMissing,

  /// The Node found could not be run. `path`, `floor`.
  nodeNotRunnable,

  /// The Node found is below the floor. `path`, `major` (int), `floor`.
  nodeTooOld,

  // ─── Which Claude Code CLI an install gets ──────────────────────────────

  /// The SDK ships no CLI for the Node's platform at all (not a 64-bit Node
  /// on macOS, Linux or Windows). `sdkVersion` (null when unknown),
  /// `platform` (`<process.platform>-<process.arch>`).
  platformUnsupported,

  /// The SDK ships no CLI for Windows on ARM; an x64 Node is the remedy.
  /// `sdkVersion`, `floor`.
  platformWindowsOnArm,

  /// The locked SDK ships no CLI for this platform. `sdkVersion`,
  /// `platform`, `shipped` (`List<String>`, sorted).
  platformNotShipped,

  // ─── The build: staging the server's source ─────────────────────────────

  /// The source folder to stage from does not exist. `dir`.
  stagingSourceMissing,

  /// A source file to stage is missing. `name`, `dir`.
  stagingFileMissing,

  // ─── The build: the release gate over the staged source ─────────────────

  /// The build carries no AI server source. `dir`.
  sourceMissing,

  /// A source file is missing. `name`, `path`.
  sourceFileMissing,

  /// A source file is empty. `name`, `path`.
  sourceFileEmpty,

  /// The lockfile does not lock the SDK. `package` (its npm name).
  lockfileWithoutSdk,

  /// The locked SDK declares no platform CLI packages.
  lockfileWithoutPlatforms,

  /// The build carries a `node_modules`. `dir`.
  sourceCarriesNodeModules,

  /// The build carries part of the SDK. `path`.
  sourceCarriesSdk,

  // ─── The user's machine: the post-install check ─────────────────────────

  /// The server is not installed where it was looked for. `dir`, `command`
  /// (the developer's install command).
  payloadNotInstalled,

  /// The server script is missing. `path`.
  scriptMissing,

  /// The server script is empty. `path`.
  scriptEmpty,

  /// The server's manifest is missing. `path`.
  manifestMissing,

  /// The server's manifest is empty. `path`.
  manifestEmpty,

  /// The SDK is not installed. `dir`.
  sdkNotInstalled,

  /// The SDK's manifest cannot be read. `error`.
  sdkManifestUnreadable,

  /// The SDK's manifest names no entry point.
  sdkNoEntryPoint,

  /// The SDK's entry point is missing. `path`.
  sdkEntryPointMissing,

  /// The SDK's entry point is empty. `path`.
  sdkEntryPointEmpty,

  /// A peer the SDK needs is missing. `peer`, `dir`.
  sdkPeerMissing,

  /// No Claude Code CLI package is installed at all. `dir`.
  cliNone,

  /// The install carries no CLI for the expected platform. `expected`,
  /// `found` (`List<String>`).
  cliWrongPlatform,

  /// The install carries other platforms' CLIs too. `expected`, `foreign`
  /// (`List<String>`).
  cliForeignPlatforms,

  /// A platform's CLI binary is missing. `platform`, `path`.
  cliMissing,

  /// A platform's CLI binary is empty. `platform`, `path`.
  cliEmpty,

  /// A platform's CLI binary is not executable. `platform`, `path`.
  cliNotExecutable,

  // ─── The installer: why an install failed ───────────────────────────────

  /// The app carries no server source to install from. `files`
  /// (`List<String>`, the missing ones), `dir`.
  installSourceMissing,

  /// The shipped lockfile does not lock the SDK: nothing to install.
  installLockfileWithoutSdk,

  /// The staging folder could not be prepared. `path`, `error`.
  installPrepareFailed,

  /// npm could not be started. `npm`, `error`, `floor`.
  npmNotRunnable,

  /// `npm ci` failed. `exitCode` (int), `tail` (`List<String>`: its last
  /// output lines, possibly empty).
  npmFailed,

  /// The installed tree failed the post-install check. `problems`
  /// (`List<AgentSdkMessage>`).
  installCheckFailed,

  /// The checked tree could not be moved into place. `dir`, `error`.
  installMoveFailed,

  // ─── The installer: its progress ────────────────────────────────────────

  /// Checking the Node. `path` (null when none was found).
  checkingNode,

  /// Installing the SDK. `nodeVersion`, `platform`, `sdkVersion` (null when
  /// the lockfile names none), `dir`.
  installing,

  /// Running npm. `command` (as typed in a shell).
  runningNpm,

  /// A line npm wrote, passed on as written. `line`.
  npmOutput,

  /// Checking the installed tree.
  checkingInstall,

  /// The server is installed. `platform`.
  installed,

  // ─── The server's install state, as the transport reports it ────────────

  /// The server is not installed yet; Install downloads it. `url` (the page
  /// explaining what Install does).
  serverNotInstalled,

  /// The installed server is from an earlier version of the app. `url`.
  serverOutdated,

  /// The server was installed outside the app; there is nothing to install.
  /// `envVar` (the variable that points at it).
  installedOutsideApp,

  /// No server is waiting to be installed.
  nothingToInstall,

  /// An install is already running.
  installRunning,

  // ─── The standalone transport: its server and its start ─────────────────

  /// The server script was not found. `path`, `envVar` (the variable that
  /// points at a script).
  serverScriptNotFound,

  /// No private configuration directory could be made for the AI key.
  /// `error`.
  configDirFailed,

  /// The server announced no port.
  serverNoPort,

  /// The server's ready line could not be read. `error`.
  serverUnreadableReadyLine,

  /// The transport was closed while its server was starting.
  serverClosedWhileStarting,

  /// The server exited before it was ready. `exitCode` (int), `output`
  /// (`List<String>`: its last stderr lines, possibly empty).
  serverExited,

  /// The server did not become ready in time. `seconds` (int).
  serverStartTimeout,

  /// A transport was asked to complete before it connected (an ordering
  /// error). `transport` (its id).
  notConnected,

  // ─── The hosted transport: a VS Code CLI server ─────────────────────────

  /// No VS Code CLI server answers in the port range. `host`, `minPort`,
  /// `maxPort` (ints).
  vsCodeNotServing,

  /// No VS Code CLI server in the range reports the pinned workspace.
  /// `host`, `minPort`, `maxPort`, `workspace`.
  vsCodeWorkspaceNotFound,

  /// Several VS Code windows report the pinned workspace; one was taken.
  /// `count` (int), `workspace`, `ports` (`List<int>`), `port` (int).
  vsCodeWorkspaceAmbiguous,

  /// The AI server that answered moments ago could not be connected to.
  /// `host`, `port`.
  serverConnectFailed,

  // ─── The gate ───────────────────────────────────────────────────────────

  /// No AI server could be reached (nothing more specific was recorded).
  noServerReachable,

  // ─── A run ──────────────────────────────────────────────────────────────

  /// The AI provider rejected the credential the AI server uses. `status`
  /// (int, the HTTP status).
  credentialRejected,

  /// The AI server reported a failed run and gave no text of its own.
  runFailed,

  /// The AI server sent something the adapter could not read. `error` (the
  /// adapter's own account, as it came).
  messageUnreadable,

  /// The AI transport failed with an error nobody described. `type` (its
  /// runtime type).
  transportFailed,

  /// The AI server accepted the request and then sent nothing. `seconds`
  /// (int, how long it was silent).
  runStalled,

  // ─── An AI session ──────────────────────────────────────────────────────

  /// The AI session could not start. `session` (its id), `type` (the
  /// error's runtime type).
  sessionStartFailed,

  /// The AI session stopped while a run was in it. `session`.
  sessionStopped,

  /// The AI session failed while a run was in it. `session`, `error` (the
  /// first line of the isolate's error, as it came).
  sessionFailed,

  /// The AI session was closed while a run was in it. `session`.
  sessionClosed,
}

/// One thing the Agent SDK side says, as a value: its [code] and the
/// [params] the wording takes (the parameters each code takes are named on
/// [AgentSdkMessageCode]).
///
/// Two messages are equal when their codes are and their parameters hold the
/// same values (lists, sets and maps compared by content).
final class AgentSdkMessage {
  /// What is said.
  final AgentSdkMessageCode code;

  /// The values its wording takes, by name; a value may be null (a version
  /// that is not known), a list, or another [AgentSdkMessage].
  final Map<String, Object?> params;

  /// A message [code] with [params].
  const AgentSdkMessage(this.code, [this.params = const {}]);

  @override
  bool operator ==(Object other) =>
      other is AgentSdkMessage &&
      other.code == code &&
      _deepEquals(other.params, params);

  @override
  int get hashCode => Object.hash(code, _deepHash(params));

  /// The developer's form, for logs and command-line tools: the code and its
  /// parameters, never a sentence.
  @override
  String toString() => params.isEmpty
      ? 'agentSdk.${code.name}'
      : 'agentSdk.${code.name} '
            '(${params.entries.map((e) => '${e.key}: ${e.value}').join(', ')})';
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) {
    return a.length == b.length && a.every(b.contains);
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}

int _deepHash(Object? value) => switch (value) {
  List() => Object.hashAll(value.map(_deepHash)),
  Set() => Object.hashAllUnordered(value.map(_deepHash)),
  Map() => Object.hashAllUnordered(
    value.entries.map((e) => Object.hash(e.key, _deepHash(e.value))),
  ),
  _ => value.hashCode,
};
