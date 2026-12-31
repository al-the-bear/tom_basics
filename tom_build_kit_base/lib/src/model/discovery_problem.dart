/// What discovery found wrong in the workspace: reported, never a reason to
/// stop discovering.
library;

/// The kind of a [DiscoveryProblem].
enum DiscoveryProblemCode {
  /// A `repos.yaml` that does not read, or breaks the format.
  manifestInvalid,

  /// An entry listed in two `repos.yaml` files.
  listedTwice,

  /// An entry listed in a `repos.yaml` above the deepest workspace that
  /// holds its folder (it belongs in that workspace's own file).
  listedAboveWorkspace,

  /// A clone under the root that no `repos.yaml` lists, neither under
  /// `unmanaged:` nor a quest checkout.
  unknownClone,

  /// An entry for this host that is not cloned.
  missingClone,

  /// A `project_id` breaking the pattern (2 to 8 upper-case letters and
  /// digits).
  invalidProjectId,

  /// A YAML file the AI state is read from that does not read
  /// (`quest.yaml`, a quest descriptor, `.tom/fleet.yaml`).
  recordInvalid,

  /// A WSOM file (`.tom/tom_root.yaml`, a `repos.yaml`, an AI workspace
  /// `_ai/workspaces/<workspace>.yaml`) the generated model refuses, or a
  /// record of one that breaks a rule of its definition.
  wsomInvalid,
}

/// One thing discovery found wrong: its [code], the root-relative [path] it
/// is about, and a sentence saying what.
class DiscoveryProblem {
  const DiscoveryProblem(this.code, this.path, this.message);

  final DiscoveryProblemCode code;

  /// Relative to the root, with `/` (`''` for the root).
  final String path;

  final String message;

  Map<String, Object> toJson() => {
    'code': code.name,
    'path': path,
    'message': message,
  };

  @override
  String toString() => '${code.name} ${path.isEmpty ? '.' : path}: $message';
}
