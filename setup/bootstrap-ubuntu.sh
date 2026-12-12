#!/usr/bin/env bash
#
# Bootstrap an Ubuntu/Debian VM as a netlab + containerlab control node.
# Run this ON THE UBUNTU VM, not on the Proxmox host and not on macOS.
#
#   ./setup/bootstrap-ubuntu.sh
#   WITH_ANSIBLE=1 ./setup/bootstrap-ubuntu.sh   # also install Ansible
#                                                # (required for FortiGate)
#
set -euo pipefail

VENV="${NETLAB_VENV:-$HOME/.venvs/netlab}"

log()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == "Linux" ]] || die "Run this on the Ubuntu VM, not on macOS."
[[ $EUID -ne 0 ]] || die "Run as your normal user, not root. The script uses sudo when needed."
command -v apt-get >/dev/null 2>&1 || die "This script targets Ubuntu/Debian."
# shellcheck disable=SC1091
. /etc/os-release
[[ "${ID:-}" == "ubuntu" || "${ID:-}" == "debian" ]] \
  || die "Unsupported distro: ${ID:-unknown}. Use Ubuntu 24.04 for best results."

log "Installing base packages"
sudo apt-get update
sudo apt-get install -y \
  python3 python3-venv python3-pip \
  git curl ca-certificates sshpass

log "Tuning vm.mmap_rnd_bits for Juniper cRPD (Linux 6.8+)"
# cRPD's mgd/SSH can fail with "fatal error - could not reserve address space"
# when the host uses 32 bits of mmap randomization. 28 bits is the documented fix.
rnd_bits="$(sysctl -n vm.mmap_rnd_bits 2>/dev/null || echo "")"
if [[ "$rnd_bits" =~ ^[0-9]+$ ]] && (( rnd_bits > 28 )); then
  echo "vm.mmap_rnd_bits = 28" | sudo tee /etc/sysctl.d/99-netlab-crpd.conf >/dev/null
  sudo sysctl --system >/dev/null
  echo "Set vm.mmap_rnd_bits: $rnd_bits -> $(sysctl -n vm.mmap_rnd_bits)"
else
  echo "vm.mmap_rnd_bits=${rnd_bits:-unknown}; no change needed"
fi

log "Creating/updating netlab virtual environment: $VENV"
python3 -m venv "$VENV"
"$VENV/bin/pip" install --upgrade pip
"$VENV/bin/pip" install --upgrade networklab

log "Installing Docker + containerlab (this takes a while)"
"$VENV/bin/netlab" install -y containerlab

log "Installing netmiko (Cisco IOS / Arista EOS config + readiness checks)"
"$VENV/bin/netlab" install -y netmiko

if [[ "${WITH_ANSIBLE:-0}" == "1" ]]; then
  log "Installing Ansible and networking libraries"
  "$VENV/bin/netlab" install -y ansible

  # netlab configures FortiGate through this collection (needs >= 2.3.6).
  log "Installing Ansible collection fortinet.fortios (FortiGate support)"
  galaxy="$(PATH="$VENV/bin:$PATH" command -v ansible-galaxy || true)"
  if [[ -n "$galaxy" ]]; then
    "$galaxy" collection install --upgrade 'fortinet.fortios:>=2.3.6'
  else
    warn "ansible-galaxy not found; install fortinet.fortios manually"
  fi
fi

log "Ensuring '$USER' is in the docker and clab_admins groups"
RELOGIN=0
for g in docker clab_admins; do
  if getent group "$g" >/dev/null 2>&1; then
    if ! id -nG "$USER" | tr ' ' '\n' | grep -qx "$g"; then
      sudo usermod -aG "$g" "$USER"
      RELOGIN=1
    fi
  else
    warn "Group '$g' does not exist (did containerlab install succeed?)"
  fi
done

log "Adding the venv to PATH in ~/.bashrc"
LINE="export PATH=\"$VENV/bin:\$PATH\""
if ! grep -qxF "$LINE" "$HOME/.bashrc" 2>/dev/null; then
  echo "$LINE" >> "$HOME/.bashrc"
fi
export PATH="$VENV/bin:$PATH"

log "Versions"
netlab version || true
docker version --format 'Docker server: {{.Server.Version}}' || true
containerlab version 2>/dev/null | head -n 3 || true

relogin_msg=""
if [[ "$RELOGIN" == "1" ]]; then
  relogin_msg="IMPORTANT: log out and back in so the new docker/clab_admins group membership takes effect."
fi

cat <<EOF

Bootstrap complete.

  netlab venv : $VENV
  shell PATH  : added to ~/.bashrc

$relogin_msg

Next:
  1. Import vendor images      -> images/README.md
  2. Match tags in defaults.yml to `docker images`
  3. Verify the host           -> ./setup/check-host.sh
  4. Test the toolchain        -> cd labs/00-smoke-frr && netlab up
EOF
