#!/usr/bin/env bash
# Runs this package's suite with no git binary reachable: PATH is replaced by
# one directory holding a link to every executable of the real PATH except
# those named git*. GIT-NOBIN-1 then asserts that git cannot be started, so a
# green run proves the library needed none.
#
# In Git Bash (MSYS) on Windows `ln -s` makes no link but copies (a folder
# recursively, which fails on a locked one such as System32\config), so
# there PATH keeps the real PATH's folders that hold no git* executable
# instead (git lives in Git for Windows' own folders).
#
# Live suites run too when TOM_LIVE is set (with GITHUB_TEST_TOKEN for GitHub,
# and docker for Gitea).
#
#   tool/test_without_git.sh [dart test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."

dart_bin="$(command -v dart)"
# Flutter's `dart` is a wrapper script that may call git; the SDK's own binary
# does not.
real_dart="$(cd "$(dirname "$(readlink -f "$dart_bin")")" && pwd)/cache/dart-sdk/bin/dart"
[ -x "$real_dart" ] || real_dart="$dart_bin"

IFS=: read -r -a dirs <<< "$PATH"
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*)
    kept=()
    for dir in "${dirs[@]}"; do
      [ -d "$dir" ] || continue
      gits=("$dir"/[gG][iI][tT]*)
      [ -e "${gits[0]}" ] && continue
      kept+=("$dir")
    done
    no_git_path="$(IFS=:; echo "${kept[*]}")"
    ;;
  *)
    no_git_path="$(pwd)/.dart_tool/no_git_path"
    rm -rf "$no_git_path"
    mkdir -p "$no_git_path"
    for dir in "${dirs[@]}"; do
      [ -d "$dir" ] || continue
      for exe in "$dir"/*; do
        name="$(basename "$exe")"
        case "$name" in git*) continue ;; esac
        [ -f "$exe" ] && [ -x "$exe" ] && [ ! -e "$no_git_path/$name" ] &&
          ln -s "$exe" "$no_git_path/$name"
      done
    done
    ;;
esac

PATH="$no_git_path" TOM_GIT_NO_BINARY=1 "$real_dart" test "$@"
