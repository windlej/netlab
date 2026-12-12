#!/usr/bin/env bash
#
# Build or import every vendor image in images/ that Docker doesn't have yet.
# Run it on the Ubuntu VM after setup/sync-to-vm.sh has copied the files.
#
#   ./images/install-images.sh
#
# The file name determines the Docker tag, so keep the vendor names:
#   iol-xe-26.02.01.tar.gz                           -> vrnetlab/cisco_iol:26.02.01
#   ioll2-xe-26.02.01.tar.gz                         -> vrnetlab/cisco_iol:L2-26.02.01
#   cEOS-lab-4.37.0F.tar.xz (or cEOS64-lab-*)        -> ceos:4.37.0F
#   junos-routing-crpd-docker-amd64-23.4R2-S6.9.tgz  -> crpd:23.4R2-S6.9
#   fortios-v7.6.8.qcow2                             -> vrnetlab/vr-fortios:7.6.8
#
# Images already in Docker are skipped, so it's safe to re-run.
#
set -uo pipefail

cd "$(dirname "$0")"

docker_cmd=(docker)
if ! docker info >/dev/null 2>&1; then
  docker_cmd=(sudo docker)
fi

have() { "${docker_cmd[@]}" image inspect "$1" >/dev/null 2>&1; }
ok()   { printf 'OK    %s\n' "$1"; }
fail=0
failed() { printf 'FAIL  %s\n' "$1" >&2; fail=1; }

shopt -s nullglob

# --- Cisco IOL / IOL-L2 ------------------------------------------------------
need=()
for a in iol-xe-*.tar.gz ioll2-xe-*.tar.gz; do
  base="${a%.tar.gz}"
  case "$a" in
    ioll2-xe-*) tag="vrnetlab/cisco_iol:L2-$(tr - . <<<"${base#ioll2-xe-}")" ;;
    *)          tag="vrnetlab/cisco_iol:$(tr - . <<<"${base#iol-xe-}")" ;;
  esac
  if have "$tag"; then ok "$tag"; else need+=("$a"); fi
done
if [[ ${#need[@]} -gt 0 ]]; then
  ./build-iol.sh "${need[@]}" || failed "IOL build (${need[*]})"
fi

# --- Arista cEOS -------------------------------------------------------------
for f in cEOS*-lab-*.tar.xz cEOS*-lab-*.tar; do
  ver="${f#cEOS*-lab-}"; ver="${ver%.xz}"; ver="${ver%.tar}"
  tag="ceos:$ver"
  if have "$tag"; then ok "$tag"; continue; fi
  ./import-ceos.sh "$f" "$tag" || failed "$tag"
done

# --- Juniper cRPD ------------------------------------------------------------
for f in junos-routing-crpd-docker-*.tgz; do
  ver="${f#junos-routing-crpd-docker-}"; ver="${ver#amd64-}"; ver="${ver%.tgz}"
  tag="crpd:$ver"
  if have "$tag"; then ok "$tag"; continue; fi
  ./import-crpd.sh "$f" || { failed "$tag"; continue; }
  have "$tag" || failed "$tag (archive loaded under a different tag; see above)"
done

# --- Fortinet FortiGate ------------------------------------------------------
for f in fortios-v*.qcow2; do
  ver="${f#fortios-v}"; ver="${ver%.qcow2}"
  tag="vrnetlab/vr-fortios:$ver"
  if have "$tag"; then ok "$tag"; continue; fi
  if [[ ! -e /dev/kvm ]]; then
    failed "$tag (no /dev/kvm: enable nested virtualization on the VM)"
    continue
  fi
  ./build-fortigate.sh "$f" "$ver" || failed "$tag"
done
for f in *.qcow2; do
  [[ "$f" == fortios-v*.qcow2 ]] && continue
  echo "SKIP  $f (rename FortiGate disks to fortios-v<version>.qcow2)"
done

shopt -u nullglob

echo
if command -v netlab >/dev/null 2>&1; then
  ./check-images.sh
fi

exit "$fail"
