# shellcheck shell=bash
# The Docker check of the test scripts, sourced:
#
#   . "<path to tom_test_support>/tool/docker_check.sh"
#   tom_docker_check || exit 1
#
# tom_docker_check finds the docker command on PATH, else in the places Docker
# Desktop and Homebrew install it (a program started from a desktop launcher
# inherits a PATH without /usr/local/bin), puts that folder first on PATH so
# every later `docker` call and what docker starts is found, sets DOCKER to the
# command, and checks that the daemon answers. On failure it prints which it is
# to stderr and returns 1:
#
#   docker CLI not found (PATH=...; tried /usr/local/bin/docker, ...)
#   the docker daemon does not answer (docker info: <its error>)
#
# The same check for Dart suites is package:tom_test_support/docker.dart.

tom_docker_check() {
  # TOM_DOCKER_USUAL_PLACES (space-separated) replaces the places tried, for tests.
  local places=()
  if [ -n "${TOM_DOCKER_USUAL_PLACES:-}" ]; then
    read -r -a places <<<"$TOM_DOCKER_USUAL_PLACES"
  else
    places=(/usr/local/bin/docker /opt/homebrew/bin/docker "$HOME/.docker/bin/docker")
  fi
  local found=""
  found="$(command -v docker 2>/dev/null || true)"
  if [ -z "$found" ]; then
    local place
    for place in "${places[@]}"; do
      if [ -x "$place" ]; then
        found="$place"
        echo "docker found at $found, not on PATH: using it" >&2
        PATH="$(dirname "$found"):$PATH"
        export PATH
        break
      fi
    done
  fi
  if [ -z "$found" ]; then
    local tried
    tried="$(printf '%s, ' "${places[@]}" | sed "s|$HOME/|~/|g; s/, $//")"
    echo "docker CLI not found (PATH=$PATH; tried $tried)" >&2
    return 1
  fi
  DOCKER="$found"
  export DOCKER
  local err
  if ! err="$("$found" info --format '{{.ServerVersion}}' 2>&1 >/dev/null)"; then
    err="$(printf '%s' "$err" | grep -v '^[[:space:]]*$' | head -2 | tr '\n' ' ' | sed 's/ *$//')"
    echo "the docker daemon does not answer (docker info: $err)" >&2
    return 1
  fi
  return 0
}
