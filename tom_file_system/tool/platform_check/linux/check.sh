#!/bin/sh
# Inside the container. /src is the workspace container root (read-only);
# the packages are copied out of it so this run's build state never reaches
# the host's checkout.
set -e
mkdir -p /work
cd /src
# Only the packages tom_file_system reaches (the profile's `closure: true`).
tar -cf - --exclude=build --exclude=.dart_tool --exclude=testlog \
  --exclude=node_modules --exclude=.git \
  $(cat /check/closure.txt) | tar -xf - -C /work

echo "== kernel check (tool/platform_check/check.dart)"
dart /check/check.dill /tmp/kernel-check
echo "trash after the kernel check:"
find "$HOME/.local/share/Trash" -maxdepth 2 | sort

echo "== tom_file_system: dart test"
cd /work/tom_ai/basics/tom_file_system
dart pub get >/dev/null
# The suite's exit code is the run's; only its last lines are shown.
rc=0
dart test --reporter compact > /tmp/tests.log 2>&1 || rc=$?
tail -15 /tmp/tests.log
exit $rc
