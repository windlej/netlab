#!/usr/bin/env bash
#
# Build Cisco IOL (L3) and IOL-L2 container images with srl-labs/vrnetlab.
#
#   ./images/build-iol.sh <refplat.iso>
#   ./images/build-iol.sh iol-xe-26.02.01.tar.gz ioll2-xe-26.02.01.tar.gz
#
# Takes either a CML refplat ISO (2.10+ format) or the iol-xe / ioll2-xe
# .tar.gz archives from its virl-base-images/ folder. Mounting an ISO needs
# sudo on Linux.
#
# Result: vrnetlab/cisco_iol:<ver> and vrnetlab/cisco_iol:L2-<ver>.
# vrnetlab derives <ver> from the archive name (iol-xe-26.02.01 -> 26.02.01).
#
# vrnetlab is cloned to $VRNETLAB_DIR (default ~/vrnetlab) if missing.
#
set -euo pipefail

usage() {
  echo "Usage: $0 <refplat.iso> | <iol-xe-X.tar.gz> [ioll2-xe-X.tar.gz]" >&2
}

[[ $# -ge 1 ]] || { usage; exit 1; }

VRNETLAB_DIR="${VRNETLAB_DIR:-$HOME/vrnetlab}"

docker_cmd=(docker)
sudo_cmd=()
if ! docker info >/dev/null 2>&1; then
  docker_cmd=(sudo docker)
  sudo_cmd=(sudo)
fi

mnt=""
cleanup() {
  if [[ -n "$mnt" ]]; then
    sudo umount "$mnt" 2>/dev/null || true
    rmdir "$mnt" 2>/dev/null || true
  fi
}
trap cleanup EXIT

archives=()
for src in "$@"; do
  [[ -f "$src" ]] || { echo "No such file: $src" >&2; exit 1; }
  case "$src" in
    *.iso)
      [[ -z "$mnt" ]] || { echo "Pass only one ISO." >&2; exit 1; }
      mnt="$(mktemp -d)"
      echo "Mounting $src at $mnt"
      sudo mount -o loop,ro "$src" "$mnt"
      # The serial-4eth folder repeats the iol-xe archive; skip it.
      while IFS= read -r f; do
        archives+=("$f")
      done < <(find "$mnt/virl-base-images" -name 'iol*-xe-*.tar.gz' \
                 -not -path '*serial*' | sort)
      [[ ${#archives[@]} -gt 0 ]] \
        || { echo "No iol-xe/ioll2-xe archives in $src (pre-2.10 refplat?)" >&2; exit 1; }
      ;;
    iol-xe-*.tar.gz|ioll2-xe-*.tar.gz|*/iol-xe-*.tar.gz|*/ioll2-xe-*.tar.gz)
      archives+=("$src")
      ;;
    *)
      echo "Not an ISO or iol-xe/ioll2-xe archive: $src" >&2
      exit 1
      ;;
  esac
done

if [[ ! -d "$VRNETLAB_DIR/cisco/iol" ]]; then
  echo "Cloning srl-labs/vrnetlab into $VRNETLAB_DIR"
  git clone --depth 1 https://github.com/srl-labs/vrnetlab.git "$VRNETLAB_DIR"
fi

build_dir="$VRNETLAB_DIR/cisco/iol"

# vrnetlab builds every *.bin / *.tar.gz in the directory; keep only ours.
wanted=()
for a in "${archives[@]}"; do wanted+=("$(basename "$a")"); done
shopt -s nullglob
for f in "$build_dir"/*.bin "$build_dir"/*.tar.gz; do
  name="$(basename "$f")"
  if [[ ! " ${wanted[*]} " =~ " ${name} " ]]; then
    echo "ERROR: $f is also in the build directory. Move it out and retry." >&2
    exit 1
  fi
done
shopt -u nullglob

for a in "${archives[@]}"; do
  echo "Copying $(basename "$a") -> $build_dir/"
  cp "$a" "$build_dir/"
done

echo "Building IOL images"
"${sudo_cmd[@]}" make -C "$build_dir" docker-image

for a in "${archives[@]}"; do rm -f "$build_dir/$(basename "$a")"; done

echo
"${docker_cmd[@]}" image ls vrnetlab/cisco_iol
echo
echo "Check that devices.iol / devices.ioll2 in defaults.yml match the tags above."
