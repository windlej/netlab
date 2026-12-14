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
# CML 2.10+ ships IOL as an OCI image archive. In newer archives (IOS XE 26.x)
# the .iol entry is a *symlink* to a file named
# x86_64_crb_linux[-l2]-adventerprisek9-ms, which vrnetlab's own extractor
# (it only matches regular *.iol files) cannot find. This script pulls the real
# binary out of the layer and hands vrnetlab the loose-binary path instead.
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

# --- Extract the IOL binary from a CML OCI image archive ---------------------
# Returns the tar member name of the real binary, preferring a regular *.iol
# and falling back to the adventerprisek9 ELF (the symlink target in 26.x).
pick_iol_member() {
  awk '$1 ~ /^-/ && ($NF ~ /\.iol$/ || $NF ~ /crb_linux.*-ms$/) { print $NF }' | tail -1
}

layer_is_gzip() {
  [[ "$(od -An -tx1 -N2 "$1" | tr -d ' \n')" == "1f8b" ]]
}

stage_oci_binary() { # <archive> <destination .bin> <scratch dir>
  local archive="$1" dest="$2" tmp="$3" blob layer member

  for blob in $(tar -xzOf "$archive" manifest.json 2>/dev/null |
                grep -o 'blobs/sha256/[0-9a-f]\{64\}'); do
    layer="$tmp/layer"
    tar -xzOf "$archive" "$blob" > "$layer" 2>/dev/null || continue
    [[ -s "$layer" ]] || continue

    if layer_is_gzip "$layer"; then
      member="$(gzip -dc "$layer" | tar -tvf - 2>/dev/null | pick_iol_member)"
    else
      member="$(tar -tvf "$layer" 2>/dev/null | pick_iol_member)"
    fi
    [[ -n "$member" ]] || continue

    echo "    found $member in $blob"
    if layer_is_gzip "$layer"; then
      gzip -dc "$layer" | tar -xOf - "$member" > "$dest"
    else
      tar -xOf "$layer" "$member" > "$dest"
    fi
    [[ -s "$dest" ]] && return 0
  done
  return 1
}

# Archive name -> loose-binary name that vrnetlab can version-parse:
#   iol-xe-26.02.01.tar.gz    -> cisco_iol-26.02.01.bin
#   ioll2-xe-26.02.01.tar.gz  -> cisco_iol-L2-26.02.01.bin
staged_name() { # <basename>
  local base="$1" ver
  case "$base" in
    ioll2-xe-*.tar.gz)
      ver="$(echo "${base#ioll2-xe-}" | sed -e 's/\.tar\.gz$//' -e 's/-/./g')"
      echo "cisco_iol-L2-${ver}.bin"
      ;;
    iol-xe-*.tar.gz)
      ver="$(echo "${base#iol-xe-}" | sed -e 's/\.tar\.gz$//' -e 's/-/./g')"
      echo "cisco_iol-${ver}.bin"
      ;;
    *) return 1 ;;
  esac
}

staged=()
for a in "${archives[@]}"; do
  base="$(basename "$a")"
  case "$base" in
    *.tar.gz)
      if tar -tzf "$a" 2>/dev/null | grep -qx 'manifest.json'; then
        name="$(staged_name "$base")"
        echo "Extracting IOL binary from $base -> $build_dir/$name"
        tmp="$(mktemp -d)"
        if ! stage_oci_binary "$a" "$build_dir/$name" "$tmp"; then
          rm -rf "$tmp"
          echo "ERROR: no IOL binary (*.iol) found in any layer of $base" >&2
          exit 1
        fi
        rm -rf "$tmp"
        staged+=("$name")
      else
        cp "$a" "$build_dir/"
        staged+=("$base")
      fi
      ;;
  esac
done

# vrnetlab builds every *.bin / *.tar.gz in the directory; keep only ours.
shopt -s nullglob
for f in "$build_dir"/*.bin "$build_dir"/*.tar.gz; do
  name="$(basename "$f")"
  if [[ ! " ${staged[*]} " =~ " ${name} " ]]; then
    echo "ERROR: $f is also in the build directory. Move it out and retry." >&2
    exit 1
  fi
done
shopt -u nullglob

echo "Building IOL images"
"${sudo_cmd[@]}" make -C "$build_dir" docker-image

for name in "${staged[@]}"; do rm -f "$build_dir/$name"; done

echo
"${docker_cmd[@]}" image ls vrnetlab/cisco_iol
echo
echo "Check that devices.iol / devices.ioll2 in defaults.yml match the tags above."
