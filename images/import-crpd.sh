#!/usr/bin/env bash
#
# Load a Juniper cRPD Docker image archive.
#
#   ./import-crpd.sh junos-routing-crpd-docker-26.2R1.7.tgz
#
# Download cRPD from Juniper support (account required). The archive is already
# a `docker load`-able image and normally arrives tagged crpd:<version>.
#
# Some Juniper archives mix two `docker save` layouts: a complete manifest.json
# (layers as top-level *.tar files) plus a legacy `repositories` file pointing
# at <layerid>/layer.tar, which is a *symlink* to a hidden name that does not
# exist. Docker 29 with the containerd image store chokes on that legacy path:
#
#   no target for symlink layer from .../layer.tar to ....tar
#
# If manifest.json is complete, drop the legacy `repositories` file and the
# layer symlink it leads to, repack, and load the rewritten archive.
#
set -euo pipefail

src="${1:-}"
[[ -n "$src" ]] || { echo "Usage: $0 <junos-routing-crpd-docker-X.Y.Z.tgz>" >&2; exit 1; }
[[ -f "$src" ]] || { echo "No such file: $src" >&2; exit 1; }

docker_cmd=(docker)
if ! docker info >/dev/null 2>&1; then
  docker_cmd=(sudo docker)
fi

work="$(mktemp -d)"
repacked="${work}.tar"
cleanup() { rm -rf "$work" "$repacked"; }
trap cleanup EXIT

echo "Unpacking $src"
tar -xf "$src" -C "$work"

changed=0

if [[ -f "$work/manifest.json" ]]; then
  # Layer paths referenced by the manifest (one per line).
  layers="$(tr -d '\n' < "$work/manifest.json" |
            grep -o '"Layers":\[[^]]*\]' |
            tr ',' '\n' |
            sed -n 's/.*"\([^"]*\)".*/\1/p')"

  # If the manifest path is complete, the legacy v1.0 side is redundant and
  # actively breaks Docker 29. Remove it.
  if [[ -f "$work/repositories" ]]; then
    echo "Dropping legacy 'repositories' (manifest.json is authoritative)"
    rm -f "$work/repositories"
    changed=1
  fi

  while IFS= read -r -d '' link; do
    rel="${link#"$work"/}"
    if ! printf '%s\n' "$layers" | grep -qxF "$rel"; then
      echo "Removing unreferenced layer symlink $rel -> $(readlink "$link")"
      rm -f "$link"
      changed=1
    fi
  done < <(find "$work" -maxdepth 2 -type l -name layer.tar -print0)
fi

if [[ $changed -eq 1 ]]; then
  echo "Repacking archive for Docker 29 compatibility"
  tar -cf "$repacked" -C "$work" .
  src="$repacked"
fi

echo "Loading $src"
"${docker_cmd[@]}" load -i "$src"
echo
echo "cRPD images now available:"
"${docker_cmd[@]}" image ls crpd
