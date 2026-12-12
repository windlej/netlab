#!/usr/bin/env bash
#
# Build a FortiGate (FortiOS) container image with srl-labs/vrnetlab.
#
#   ./images/build-fortigate.sh <fortios.qcow2> <version>
#   ./images/build-fortigate.sh ~/images/virtioa.qcow2 7.4.8
#
# The qcow2 can be the FortiGate-VM KVM image from support.fortinet.com
# (FGT_VM64_KVM-v7.4.8.Mxxx-FORTINET.out.kvm.zip -> fortios.qcow2), or the
# virtioa.qcow2 from an EVE-NG node folder such as
# /opt/unetlab/addons/qemu/fortinet-FGT-v7.4.8/virtioa.qcow2.
#
# Result: vrnetlab/vr-fortios:<version>, the name netlab expects.
#
# vrnetlab is cloned to $VRNETLAB_DIR (default ~/vrnetlab) if missing.
#
set -euo pipefail

usage() {
  echo "Usage: $0 <fortios.qcow2> <version, e.g. 7.4.8>" >&2
}

[[ $# -eq 2 ]] || { usage; exit 1; }

src="$1"
version="$2"
VRNETLAB_DIR="${VRNETLAB_DIR:-$HOME/vrnetlab}"

[[ -f "$src" ]] || { echo "No such file: $src" >&2; exit 1; }
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
  || { echo "Version must look like 7.4.8 (got: $version)" >&2; exit 1; }

if command -v qemu-img >/dev/null 2>&1 \
   && ! qemu-img info "$src" 2>/dev/null | grep -q 'file format: qcow2'; then
  echo "WARN: $src does not look like a qcow2 image (qemu-img info)." >&2
fi

docker_cmd=(docker)
sudo_cmd=()
if ! docker info >/dev/null 2>&1; then
  docker_cmd=(sudo docker)
  sudo_cmd=(sudo)
fi

if [[ ! -d "$VRNETLAB_DIR/fortinet/fortigate" ]]; then
  echo "Cloning srl-labs/vrnetlab into $VRNETLAB_DIR"
  git clone --depth 1 https://github.com/srl-labs/vrnetlab.git "$VRNETLAB_DIR"
fi

build_dir="$VRNETLAB_DIR/fortinet/fortigate"

# The vrnetlab Makefile builds every fortios-v*.qcow2 it finds; keep only ours.
shopt -s nullglob
others=("$build_dir"/fortios-v*.qcow2)
shopt -u nullglob
for f in "${others[@]}"; do
  if [[ "$(basename "$f")" != "fortios-v${version}.qcow2" ]]; then
    echo "ERROR: $f is also in the build directory. Move it out and retry." >&2
    exit 1
  fi
done

dst="$build_dir/fortios-v${version}.qcow2"
echo "Copying $src -> $dst"
cp "$src" "$dst"

# REGISTRY is empty by default in vrnetlab, which would give vr-fortios:<ver>.
# Set it so the tag matches netlab's default (vrnetlab/vr-fortios:<ver>).
echo "Building vrnetlab/vr-fortios:${version}"
"${sudo_cmd[@]}" make -C "$build_dir" docker-build-fortigate REGISTRY=vrnetlab/

# Belt and braces: if the build still produced the short name, retag it.
if ! "${docker_cmd[@]}" image inspect "vrnetlab/vr-fortios:${version}" >/dev/null 2>&1 \
   && "${docker_cmd[@]}" image inspect "vr-fortios:${version}" >/dev/null 2>&1; then
  "${docker_cmd[@]}" tag "vr-fortios:${version}" "vrnetlab/vr-fortios:${version}"
fi

echo
"${docker_cmd[@]}" image ls --filter "reference=*vr-fortios*" \
  --filter "reference=*/vr-fortios*"
echo
echo "Set devices.fortios.clab.image in defaults.yml to vrnetlab/vr-fortios:${version}"
