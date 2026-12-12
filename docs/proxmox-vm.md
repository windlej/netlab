# Proxmox VM for netlab

netlab + containerlab run on a Linux **control VM**, not on the Proxmox host and
not on macOS. This is the layout that works well.

## VM settings

| Setting | Value | Why |
| --- | --- | --- |
| OS | Ubuntu 24.04 LTS | netlab's best-supported platform |
| CPU type | `host` | exposes vmx/svm so nested VMs work (IOSv/vJunos fallbacks) |
| vCPU | 4 min, 8 recommended | IOL ~1 vCPU each; cEOS/cRPD use more |
| RAM | 16 GB min, 32 GB recommended | cEOS 2–4 GB, cRPD ~2 GB, IOL ~1 GB |
| Disk | 100 GB min, 200 GB comfortable | image layers + lab artifacts |
| NIC | virtio on `vmbr0` | management access + internet |
| Nested virt | enabled | needed for FortiGate and vrnetlab fallbacks |

### Set the CPU type to host

Proxmox UI: **VM → Hardware → Processors → Type = host**.

CLI:

```bash
qm set <vmid> --cpu host
```

### Enable nested virtualization on the Proxmox host

Check the current state:

```bash
cat /sys/module/kvm_intel/parameters/nested   # Y or 1 = on
cat /sys/module/kvm_amd/parameters/nested     # Y or 1 = on
```

Intel, if disabled:

```bash
echo "options kvm-intel nested=1" | sudo tee /etc/modprobe.d/kvm-intel.conf
sudo modprobe -r kvm_intel && sudo modprobe kvm_intel
```

AMD, if disabled:

```bash
echo "options kvm-amd nested=1" | sudo tee /etc/modprobe.d/kvm-amd.conf
sudo modprobe -r kvm_amd && sudo modprobe kvm_amd
```

If the module is in use, reboot the Proxmox host instead of reloading it.

### Verify inside the VM

```bash
sudo apt install -y cpu-checker
kvm-ok
systemd-detect-virt        # should print: kvm
ls -l /dev/kvm
nproc && free -h
```

Nested virtualization is **not** required for `iol`, `eos` (cEOS), or `crpd` —
those are native containers. It is required for `fortios` (FortiGate) and if you switch to `iosv`,
`vjunos-*` or `vsrx` (VM-in-container images).

## Host tuning for Juniper cRPD

On Linux kernel 6.8+ (Ubuntu 24.04), cRPD's management daemon can fail with
*"fatal error - could not reserve address space"* because the host uses 32 bits
of mmap address randomization. Lower it to 28 and persist the setting:

```bash
echo "vm.mmap_rnd_bits = 28" | sudo tee /etc/sysctl.d/99-netlab-crpd.conf
sudo sysctl --system
```

`setup/bootstrap-ubuntu.sh` and `setup/check-host.sh` handle/verify this.

## Networking

- Give the VM one virtio NIC on `vmbr0`; use DHCP reservation or a static IP.
- netlab/containerlab create a Docker bridge for management on
  `192.168.121.0/24`. If that overlaps your LAN, change
  `addressing.mgmt.ipv4` in `defaults.yml`.
- Lab data-plane links are veth pairs or local Linux bridges. They do not touch
  your physical network unless you add `clab.uplink: <nic>` to a node interface.
- If the Proxmox firewall is enabled, allow SSH to the VM. Do not expose the lab
  management network to untrusted networks.
- If your LAN already uses `10.0.0.0/24`, the loopback pool in `defaults.yml`
  (`10.255.0.0/24`) keeps netlab clear of vrnetlab's internal management subnet.

## Sizing rule of thumb

| Device | RAM per node | Notes |
| --- | --- | --- |
| IOL / IOL-L2 | ~1 GB | ~1 vCPU, very light, fixed 1500 MTU |
| cEOS | 2–4 GB | use 4.32+ |
| cRPD | ~2 GB | license for advanced features |
| IOSv (fallback) | ~1 GB | nested VM, legacy SSH |
| vJunos-router (fallback) | 4–6 GB | nested VM, slow boot |
| FortiGate (`fortios`) | ~2 GB | nested VM, ~1 vCPU, license required on 7.2+ |
| vSRX | ~4 GB | nested VM |
| FRR | <256 MB | native container |

Start with 16 GB and add RAM before adding nodes. Containers start in parallel;
`defaults.providers.clab.batch_size` can smooth CPU spikes on big topologies.

## Access from macOS

- SSH: `ssh you@vm`
- VS Code: install **Remote - SSH**, connect to the VM, open `~/netlab`.
- Optional web UI: [netlab-ui](https://github.com/Muddyblack/netlab-ui) (an
  independent project; not required).

## Snapshot the control VM

Take a Proxmox snapshot:

1. after `setup/bootstrap-ubuntu.sh` succeeds, and
2. again after all vendor images are imported.

That makes Docker/containerlab/netlab upgrades cheap to undo.
