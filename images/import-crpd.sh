#!/usr/bin/env bash
#
# Load a Juniper cRPD Docker image archive.
#
#   ./import-crpd.sh junos-routing-crpd-docker-26.2R1.7.tgz
#
# Download cRPD from Juniper support (account required). The archive is already
# a `docker load`-able image and normally arrives tagged crpd:<version>.
#
set -euo pipefail

src="${1:-}"
[[ -n "$src" ]] || { echo "Usage: $0 <junos-routing-crpd-docker-X.Y.Z.tgz>" >&2; exit 1; }
[[ -f "$src" ]] || { echo "No such file: $src" >&2; exit 1; }

docker_cmd=(docker)
if ! docker info >/dev/null 2>&1; then
  docker_cmd=(sudo docker)
fi

echo "Loading $src"
"${docker_cmd[@]}" load -i "$src"
echo
echo "cRPD images now available:"
"${docker_cmd[@]}" image ls crpd
