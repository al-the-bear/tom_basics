/// A pipeline's arguments: the words after `--` on the command line
/// (`buildkit :pipeline ci -- :test :licences`), else the pipeline's
/// `defaultArgs:`, which a step names through the pipeline placeholders
/// `%{args}` (every argument), `%{args.0}`, `%{args.1}`, ... (one, empty
/// when there is none) and `%{args.count}`.
///
/// Each argument arrives as one argument however it is written: a `shell`,
/// `shell-scan` or `stdin` step quotes it for the shell the step runs in
/// (bash on macOS and Linux, cmd on Windows), a tool step puts it into its
/// argument list as it is, a step handler (`d4rt`) gets it quoted as
/// [tomSplitCommandWords] reads it back.
library;

/// The placeholder of every argument.
const String pipelineArgsPlaceholder = '%{args}';

final RegExp _argsPlaceholder = RegExp(r'%\{args(?:\.(count|\d+))?\}');

/// Whether [text] names a pipeline argument placeholder.
bool tomNamesPipelineArgs(String text) => _argsPlaceholder.hasMatch(text);

/// [text] with the pipeline argument placeholders replaced: `%{args}` by
/// every argument of [args], each through [quote], separated by a space;
/// `%{args.<n>}` by argument n through [quote] (empty when there is none);
/// `%{args.count}` by their number.
String tomExpandPipelineArgs(
  String text,
  List<String> args, {
  required String Function(String) quote,
}) => text.replaceAllMapped(_argsPlaceholder, (m) {
  final part = m.group(1);
  if (part == null) return args.map(quote).join(' ');
  if (part == 'count') return '${args.length}';
  final index = int.parse(part);
  return index < args.length ? quote(args[index]) : '';
});

/// [tokens] (a tool step's argument list) with the placeholders expanded
/// without quoting: a token that is exactly `%{args}` becomes the arguments
/// themselves (none for none), every other placeholder is replaced inside
/// its token.
List<String> tomExpandPipelineArgTokens(
  List<String> tokens,
  List<String> args,
) => [
  for (final token in tokens)
    if (token == pipelineArgsPlaceholder)
      ...args
    else
      tomExpandPipelineArgs(token, args, quote: (a) => a),
];

/// [arg] as a POSIX shell (bash, sh) reads it back as one word: unchanged
/// when it holds only characters a shell leaves alone, else in single
/// quotes, a single quote inside written `'\''`.
String tomPosixShellQuote(String arg) {
  if (arg.isNotEmpty && RegExp(r'^[A-Za-z0-9_./:=@%+,-]+$').hasMatch(arg)) {
    return arg;
  }
  return "'${arg.replaceAll("'", r"'\''")}'";
}

/// [arg] as a Windows program started from `cmd /c` reads it back as one
/// argument (the Microsoft C runtime's rules): unchanged when it holds only
/// characters cmd leaves alone, else in double quotes, a double quote inside
/// written `\"` and the backslashes before a quote (or the closing one)
/// doubled. cmd still expands `%NAME%` inside quotes; an argument holding
/// one reaches the program expanded.
String tomCmdQuote(String arg) {
  if (arg.isNotEmpty && RegExp(r'^[A-Za-z0-9_./:=@+,\\-]+$').hasMatch(arg)) {
    return arg;
  }
  final out = StringBuffer('"');
  var backslashes = 0;
  for (final rune in arg.runes) {
    final c = String.fromCharCode(rune);
    if (c == r'\') {
      backslashes++;
      continue;
    }
    if (c == '"') {
      out.write(r'\' * (backslashes * 2 + 1));
      out.write('"');
    } else {
      out.write(r'\' * backslashes);
      out.write(c);
    }
    backslashes = 0;
  }
  out.write(r'\' * (backslashes * 2));
  out.write('"');
  return out.toString();
}

/// The environment variable that carries a double quote into a `cmd`
/// command line (see [tomCmdArguments]).
const String tomCmdQuoteVariable = 'TOM_CMD_QUOTE';

/// The arguments of `cmd` that run [command] as cmd reads it typed at its
/// prompt: `/s /c` and the command with each double quote written as
/// `%TOM_CMD_QUOTE%`. Run it with [tomCmdEnvironment].
///
/// Why: Dart escapes a double quote inside a Windows process argument as
/// `\"` (the C runtime's rule), which cmd does not read, so a command
/// holding a quote (a quoted path, a quoted pipeline argument) broke. cmd
/// expands `%TOM_CMD_QUOTE%` in the same percent pass as the command's own
/// variables (`%PATH%`, `%CD%`; an undefined one stays as written), and the
/// quotes it yields are then read as quotes. A trailing backslash gets a
/// space after it, which Dart would otherwise double.
List<String> tomCmdArguments(String command) {
  var line = command.replaceAll('"', '%$tomCmdQuoteVariable%');
  if (line.endsWith(r'\')) line = '$line ';
  return ['/s', '/c', line];
}

/// [environment] (null: the parent's alone) with [tomCmdQuoteVariable], for
/// a process started with [tomCmdArguments].
Map<String, String> tomCmdEnvironment([Map<String, String>? environment]) => {
  ...?environment,
  tomCmdQuoteVariable: '"',
};

/// The words of [text] as a POSIX shell splits them, without expansion:
/// whitespace separates words; single quotes keep everything up to the next
/// single quote; double quotes keep everything up to the next unescaped
/// double quote, `\"` and `\\` inside them a quote and a backslash; outside
/// quotes a backslash keeps the next character. What
/// [tomPosixShellQuote] writes reads back as the word it quoted.
List<String> tomSplitCommandWords(String text) {
  final words = <String>[];
  final word = StringBuffer();
  var inWord = false;
  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (c == "'") {
      inWord = true;
      final end = text.indexOf("'", i + 1);
      if (end < 0) {
        word.write(text.substring(i + 1));
        i = text.length;
      } else {
        word.write(text.substring(i + 1, end));
        i = end + 1;
      }
      continue;
    }
    if (c == '"') {
      inWord = true;
      i++;
      while (i < text.length && text[i] != '"') {
        if (text[i] == r'\' &&
            i + 1 < text.length &&
            (text[i + 1] == '"' || text[i + 1] == r'\')) {
          word.write(text[i + 1]);
          i += 2;
        } else {
          word.write(text[i]);
          i++;
        }
      }
      i++;
      continue;
    }
    if (c == r'\' && i + 1 < text.length) {
      inWord = true;
      word.write(text[i + 1]);
      i += 2;
      continue;
    }
    if (c.trim().isEmpty) {
      if (inWord) {
        words.add(word.toString());
        word.clear();
        inWord = false;
      }
      i++;
      continue;
    }
    inWord = true;
    word.write(c);
    i++;
  }
  if (inWord) words.add(word.toString());
  return words;
}
