#!/usr/bin/env bash
#
# Verify that this Linux host can run netlab + containerlab labs.
# Run on the Ubuntu VM:  ./setup/check-host.sh
#
set -uo pipefail

pass=0
warn=0
fail=0

ok()   { printf '  \033[32mPASS\033[0m %s\n' "$*"; pass=$((pass+1)); }
warning() { printf '  \033[33mWARN\033[0m %s\n' "$*"; warn=$((warn+1)); }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$*"; fail=$((fail+1)); }

echo
echo "netlab host check"
echo "-----------------"

# --- OS ---------------------------------------------------------------------
if [[ "$(uname -s)" == "Linux" ]]; then
  ok "Linux kernel $(uname -r)"
else
  bad "netlab must run on Linux (found $(uname -s)). Use the Ubuntu VM, not macOS."
fi

if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  if [[ "${ID:-}" == "ubuntu" || "${ID:-}" == "debian" ]]; then
    ok "Distro: ${PRETTY_NAME:-$ID}"
  else
    warning "Distro: ${PRETTY_NAME:-unknown}. netlab is tested on Ubuntu/Debian."
  fi
fi

# --- Virtualization ---------------------------------------------------------
if command -v systemd-detect-virt >/dev/null 2>&1; then
  virt="$(systemd-detect-virt || true)"
  case "$virt" in
    kvm|none) ok "Virtualization type: $virt" ;;
    lxc|openvz) warning "Running in $virt; nested VMs and some kernel modules may be unavailable" ;;
    *) warning "Virtualization type: $virt" ;;
  esac
fi

if [[ -e /dev/kvm ]]; then
  if [[ -r /dev/kvm && -w /dev/kvm ]]; then
    ok "/dev/kvm present and accessible"
  else
    warning "/dev/kvm present but not accessible to $USER (add user to kvm group)"
  fi
else
  warning "/dev/kvm missing (fine for IOL/cEOS/cRPD; required for FortiGate/IOSv/vJunos vrnetlab images)"
fi

if grep -Eq '(vmx|svm)' /proc/cpuinfo 2>/dev/null; then
  ok "CPU exposes virtualization extensions (vmx/svm)"
else
  warning "No vmx/svm in /proc/cpuinfo; VM-in-container images will not work"
fi

nested=""
if [[ -r /sys/module/kvm_intel/parameters/nested ]]; then
  nested="$(cat /sys/module/kvm_intel/parameters/nested)"
  if [[ "$nested" == "Y" || "$nested" == "1" ]]; then
    ok "Intel nested virtualization enabled"
  else
    warning "Intel nested virtualization disabled (needed for IOSv/vJunos only)"
  fi
elif [[ -r /sys/module/kvm_amd/parameters/nested ]]; then
  nested="$(cat /sys/module/kvm_amd/parameters/nested)"
  if [[ "$nested" == "Y" || "$nested" == "1" ]]; then
    ok "AMD nested virtualization enabled"
  else
    warning "AMD nested virtualization disabled (needed for IOSv/vJunos only)"
  fi
else
  warning "kvm_intel/kvm_amd nested parameter not visible (normal in some VMs)"
fi

# --- Tools ------------------------------------------------------------------
if command -v netlab >/dev/null 2>&1; then
  ok "netlab: $(netlab version 2>/dev/null | head -n 1)"
else
  bad "netlab not found on PATH (run bootstrap-ubuntu.sh, then re-login)"
fi

if command -v docker >/dev/null 2>&1; then
  if docker info >/dev/null 2>&1; then
    ok "Docker server $(docker version --format '{{.Server.Version}}' 2>/dev/null)"
  else
    bad "docker found but not usable by $USER (group membership? log out/in)"
  fi
else
  bad "docker not installed"
fi

if command -v containerlab >/dev/null 2>&1; then
  ok "containerlab installed"
else
  bad "containerlab not installed"
fi

# --- Ansible (required for FortiGate / fortios) -----------------------------
if command -v ansible-galaxy >/dev/null 2>&1; then
  ok "Ansible installed"
  if ansible-galaxy collection list fortinet.fortios 2>/dev/null | grep -q '^fortinet\.fortios'; then
    ok "Ansible collection fortinet.fortios installed"
  else
    warning "fortinet.fortios collection missing (FortiGate only): ansible-galaxy collection install 'fortinet.fortios:>=2.3.6'"
  fi
else
  warning "Ansible not installed (needed for FortiGate only): WITH_ANSIBLE=1 ./setup/bootstrap-ubuntu.sh"
fi

# --- Group membership -------------------------------------------------------
for g in docker clab_admins; do
  if getent group "$g" >/dev/null 2>&1; then
    if id -nG "$USER" 2>/dev/null | tr ' ' '\n' | grep -qx "$g"; then
      ok "User in '$g' group"
    else
      bad "User not in '$g' group: sudo usermod -aG $g $USER  (then re-login)"
    fi
  else
    warning "Group '$g' does not exist yet (containerlab install creates clab_admins)"
  fi
done

# --- Kernel modules used by optional config modules -------------------------
for m in vrf mpls_router mpls_iptunnel vxlan; do
  if lsmod 2>/dev/null | grep -q "^${m} "; then
    ok "Kernel module loaded: $m"
  else
    warning "Kernel module not loaded: $m (netlab loads it on demand)"
  fi
done

# --- Juniper cRPD host tuning -----------------------------------------------
rnd_bits="$(sysctl -n vm.mmap_rnd_bits 2>/dev/null || echo "")"
if [[ "$rnd_bits" =~ ^[0-9]+$ ]] && (( rnd_bits > 28 )); then
  warning "vm.mmap_rnd_bits=$rnd_bits (>28): cRPD mgd/SSH may fail. Fix: sudo sysctl -w vm.mmap_rnd_bits=28 (or rerun bootstrap)"
else
  ok "vm.mmap_rnd_bits=${rnd_bits:-unknown} (cRPD-compatible)"
fi

# --- Resources --------------------------------------------------------------
cpus="$(nproc 2>/dev/null || echo 0)"
mem="$(awk '/MemTotal/{printf "%d", $2/1024/1024}' /proc/meminfo 2>/dev/null || echo 0)"
ok "Resources: ${cpus} vCPU, ${mem} GB RAM"
[[ "$cpus" -ge 4 ]] || warning "Fewer than 4 vCPU; labs will start slowly"
[[ "$mem" -ge 15 ]] || warning "Less than 16 GB RAM; cEOS/cRPD labs may be tight"

echo
echo "Summary: $pass passed, $warn warnings, $fail failures"
[[ "$fail" -eq 0 ]]
