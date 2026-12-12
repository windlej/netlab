#!/usr/bin/env bash
#
# Import an Arista cEOS tar archive as a Docker image.
#
#   ./import-ceos.sh cEOS64-lab-4.34.2F.tar.xz ceos:4.34.2F
#
# Download cEOS from https://www.arista.com/en/support/software-download
# (free account required). Chrome on macOS sometimes saves the .tar.xz as
# .tar; this script checks the file contents, so either name works.
#
set -euo pipefail

usage() {
  echo "Usage: $0 <cEOS64-lab-X.Y.ZF.tar[.xz]> <ceos:X.Y.ZF>" >&2
}

[[ $# -eq 2 ]] || { usage; exit 1; }

src="$1"
tag="$2"

[[ -f "$src" ]] || { echo "No such file: $src" >&2; exit 1; }
[[ "$tag" == ceos:* ]] || { echo "Tag must look like ceos:4.34.2F" >&2; exit 1; }

docker_cmd=(docker)
if ! docker info >/dev/null 2>&1; then
  docker_cmd=(sudo docker)
fi

# xz magic bytes: FD 37 7A 58 5A 00
magic="$(head -c 6 "$src" | od -An -tx1 | tr -d ' \n')"
tmp=""
trap 'if [[ -n "$tmp" ]]; then rm -f "$tmp"; fi' EXIT

if [[ "$magic" == "fd377a585a00" ]]; then
  tmp="$(mktemp "${TMPDIR:-/tmp}/ceos.XXXXXX")"
  echo "Decompressing $src (xz) -> $tmp"
  xz -dc "$src" > "$tmp"
  src="$tmp"
fi

echo "Importing $src as $tag"
"${docker_cmd[@]}" image import "$src" "$tag"
"${docker_cmd[@]}" image ls "$tag"
