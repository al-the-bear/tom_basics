// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// A child process for runtime_test.dart: takes the lock named by its second
/// argument in the runtime directory named by its first, prints `held`, and
/// holds it until its standard input closes.
library;

import 'dart:io';

import 'package:tom_local_service/tom_local_service.dart';

Future<void> main(List<String> args) async {
  final runtime = TomLocalRuntime(args[0], transport: TomLocalTransport.unix);
  await runtime.acquire(args[1]);
  stdout.writeln('held');
  await stdout.flush();
  await stdin.drain<void>();
  await runtime.release(args[1]);
}
