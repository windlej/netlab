#!/usr/bin/env bash
#
# Sync this repo and the vendor images from your Mac to the netlab Ubuntu VM.
#
#   ./setup/sync-to-vm.sh [--build] [--no-push] [user@host]
#   make sync VM=user@host          # same, via the Makefile
#   make sync-build VM=user@host    # also build/import images on the VM
#
# What it does:
#   1. Extracts the IOL archives from the CML refplat ISO (macOS, first run only),
#      so the 3 GB ISO doesn't have to be copied.
#   2. Pushes the current branch to origin.
#   3. On the VM: clones the repo if needed, checks out the same branch and
#      fast-forwards it.
#   4. rsyncs the vendor images in images/ and any licenses/ to the VM. Git
#      never carries these; they're gitignored on purpose (vendor EULAs, size).
#   5. With --build: runs images/install-images.sh on the VM, which builds or
#      imports every image Docker doesn't have yet.
#
# Settings: pass user@host, or set them in setup/sync.env (gitignored), see
# setup/sync.env.example.
#   NETLAB_VM       user@host of the Ubuntu VM
#   NETLAB_VM_DIR   repo path on the VM, relative to the remote home (default: netlab)
#
# The VM needs read access to the git remote (SSH key or deploy key).
#
set -euo pipefail

cd "$(dirname "$0")/.."

# shellcheck disable=SC1091
[[ -f setup/sync.env ]] && source setup/sync.env

build=0
push=1
vm="${NETLAB_VM:-}"
for arg in "$@"; do
  case "$arg" in
    --build) build=1 ;;
    --no-push) push=0 ;;
    -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
    -*) echo "Unknown option: $arg" >&2; exit 1 ;;
    *) vm="$arg" ;;
  esac
done
vm_dir="${NETLAB_VM_DIR:-netlab}"

[[ -n "$vm" ]] || {
  echo "No VM given. Use: $0 user@host, or set NETLAB_VM in setup/sync.env" >&2
  exit 1
}

step() { printf '\n==> %s\n' "$*"; }

# --- 1. Stage IOL archives from the refplat ISO ------------------------------
shopt -s nullglob
iol_archives=(images/iol-xe-*.tar.gz images/ioll2-xe-*.tar.gz)
isos=(images/refplat-*/refplat-*.iso images/refplat-*.iso)
shopt -u nullglob

if [[ ${#iol_archives[@]} -eq 0 && ${#isos[@]} -gt 0 ]]; then
  if command -v hdiutil >/dev/null 2>&1; then
    step "Extracting IOL archives from ${isos[0]}"
    mnt="$(mktemp -d)"
    hdiutil attach -readonly -nobrowse -mountpoint "$mnt" "${isos[0]}" >/dev/null
    find "$mnt/virl-base-images" -name 'iol*-xe-*.tar.gz' -not -path '*serial*' \
      -exec cp -v {} images/ \;
    hdiutil detach "$mnt" >/dev/null
    rmdir "$mnt"
  else
    echo "WARN: no hdiutil; the refplat ISO won't be synced. Extract the" >&2
    echo "      iol-xe/ioll2-xe .tar.gz files into images/ by hand." >&2
  fi
fi

# --- 2. Push -----------------------------------------------------------------
branch="$(git rev-parse --abbrev-ref HEAD)"
origin="$(git remote get-url origin)"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "WARN: uncommitted changes won't reach the VM; commit them first:" >&2
  git status --short >&2
fi

if [[ $push -eq 1 ]]; then
  step "Pushing $branch to origin"
  git push -u origin "$branch"
fi

# --- 3. Update the repo on the VM ---------------------------------------------
step "Updating $vm:$vm_dir to $branch"
ssh "$vm" bash -s -- "$vm_dir" "$origin" "$branch" <<'REMOTE'
set -euo pipefail
dir="$1"; origin="$2"; branch="$3"
if [[ ! -d "$dir/.git" ]]; then
  if [[ -e "$dir" ]] && [[ -n "$(ls -A "$dir")" ]]; then
    echo "ERROR: $dir exists on the VM but isn't a git clone. Move it aside." >&2
    exit 1
  fi
  git clone "$origin" "$dir"
fi
cd "$dir"
git fetch origin
git checkout "$branch"
git pull --ff-only origin "$branch"
git log --oneline -1
REMOTE

# --- 4. Copy vendor images and licenses --------------------------------------
shopt -s nullglob
files=(images/*.qcow2 images/*.tar images/*.tar.xz images/*.tgz
       images/*.tar.gz images/*.bin)
shopt -u nullglob

if [[ ${#files[@]} -gt 0 ]]; then
  step "Copying ${#files[@]} vendor image(s) to $vm:$vm_dir/images/"
  rsync -avh --progress "${files[@]}" "$vm:$vm_dir/images/"
else
  echo "No vendor images in images/ to copy."
fi

if [[ -d licenses ]]; then
  step "Copying licenses/"
  rsync -avh licenses/ "$vm:$vm_dir/licenses/"
fi

# --- 5. Build/import on the VM -----------------------------------------------
if [[ $build -eq 1 ]]; then
  step "Building/importing images on $vm"
  ssh -t "$vm" "cd '$vm_dir' && ./images/install-images.sh"
else
  printf '\nDone. To build/import the images on the VM:\n'
  printf '  make sync-build VM=%s\n' "$vm"
  printf '  # or on the VM: cd %s && ./images/install-images.sh\n' "$vm_dir"
fi
