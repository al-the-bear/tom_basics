import 'package:tom_aibuild_base/scripting.dart';

/// The README starts with a title.
void check(CheckContext c) {
  final lines = c.lines('README.md');
  if (lines.isNotEmpty && !lines.first.startsWith('# ')) {
    c.finding(
      'bench.readme.title',
      'README.md does not start with a title',
      file: 'README.md',
    );
  }
}
