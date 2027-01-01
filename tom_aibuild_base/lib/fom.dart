/// The FOM of a Tom root: the fleet setup (`.tom/fleet.yaml`) and the
/// build-artefact kinds (`.tom/build_artefacts.yaml`) read into the generated
/// FOM classes of `tom_aiom_dart`, loaded from the workspace model
/// (`Fom.load(model)`), with the read side the fleet commands need: this
/// host's id, the repositories a host has, how far a clone is behind its
/// upstream. Also exported by `tom_aibuild_base.dart`.
library;

export 'src/fom/build_artefacts.dart';
export 'src/fom/fleet.dart' show FleetHost, FleetSetup;
export 'src/fom/fom.dart' show Fom, RepoLag, fomMachineIdFile;
