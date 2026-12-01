import 'dart:io';

/// The process environment's value of [name].
String? readDevModeVariable(String name) => Platform.environment[name];
