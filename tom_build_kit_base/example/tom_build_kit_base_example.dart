// Prints the tree root a folder belongs to and the project files it holds.
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

void main(List<String> args) {
  final start = args.isEmpty ? '.' : args.first;
  final root = findModelRoot(start);
  print('root: ${root.path}${root.standalone ? ' (standalone)' : ''}');
  print('project files in $start: ${projectFilesIn(start)}');
}
