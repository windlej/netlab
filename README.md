# netlab lab workspace

Container-based network labs with [netlab](https://netlab.tools/) + [containerlab](https://containerlab.dev/), running on an Ubuntu VM on Proxmox.

This replaces an EVE-NG workflow for these vendors:

| Vendor | netlab device | Container image | How you get it |
| --- | --- | --- | --- |
| Cisco IOS | `iol` / `ioll2` | `vrnetlab/cisco_iol` | Build from the Cisco CML refplat ISO (light, native container) |
| Arista EOS | `eos` | `ceos` | Free Arista account, download cEOS |
| Juniper Junos | `crpd` | `crpd` | Juniper account, download cRPD |
| Fortinet FortiGate | `fortios` | `vrnetlab/vr-fortios` | FortiGate-VM KVM qcow2 (Fortinet portal or EVE-NG), built with vrnetlab. **VM in a container**: nested virt + Ansible + license |
| FRR | `frr` | `quay.io/frrouting/frr` | Public, pulled automatically |

**Fallbacks** when you need a real VM inside a container:

| Vendor | Device | Image | Requires |
| --- | --- | --- | --- |
| Cisco IOSv | `iosv` / `iosvl2` | `vrnetlab/cisco_vios` | CCO download + nested virtualization |
| Juniper vJunos | `vjunos-router` / `vjunos-switch` | `vrnetlab/juniper_vjunos-*` | Juniper download + nested virtualization |
| Juniper vSRX | `vsrx` | `vrnetlab/juniper_vsrx` | Juniper download + nested virtualization |

`iol`, `eos` (cEOS), and `crpd` are all **native containers** — no nested VM, fast startup, low RAM. That is the sweet spot for this setup. Nested virtualization is only needed for FortiGate and the VM-in-container fallbacks.

---

## Architecture

```
macOS / your desk                      Proxmox node
┌──────────────────┐     SSH + git    ┌──────────────────────────────────────────┐
│ editor / browser │ ───────────────▶ │ Ubuntu 24.04 VM ("netlab control node")  │
│ this repo        │                  │   netlab + Docker + containerlab         │
└──────────────────┘                  │    ├── clab-...-cisco   (IOL)            │
                                      │    ├── clab-...-arista  (cEOS)           │
                                      │    └── clab-...-juniper (cRPD)           │
                                      └──────────────────────────────────────────┘
```

netlab is a **Linux-only** tool. You can edit this repo on macOS, but `netlab up` must run on the Ubuntu VM. `make sync` pushes the repo through git and rsyncs the vendor images (which git never carries) to the VM.

netlab does not replace containerlab — it sits on top of it. netlab compiles the
YAML topology into a containerlab topology, drives `containerlab deploy`, and
then pushes device configuration.

Already have an Ubuntu containerlab VM? Skip VM creation and run
`setup/bootstrap-ubuntu.sh` on it.

---

## What you need

- **Ubuntu 24.04 VM on Proxmox** (recommended), CPU type `host`, nested virtualization on.
  - Minimum: 4 vCPU / 16 GB RAM / 100 GB disk
  - Comfortable multi-vendor lab: 8 vCPU / 32 GB RAM / 200 GB disk
- Outbound internet from the VM (packages, public images).
- Vendor accounts to download images: Cisco CCO/CML, Arista, Juniper, Fortinet (FortiCare).
- Ansible + `fortinet.fortios` collection if you use FortiGate (`WITH_ANSIBLE=1 ./setup/bootstrap-ubuntu.sh`).

VM setup details: [docs/proxmox-vm.md](docs/proxmox-vm.md).

---

## Quick start

### 1. Get this repo and the images onto the VM

From your Mac:

```bash
cp setup/sync.env.example setup/sync.env   # set NETLAB_VM=user@host
make sync
```

This pushes the current branch, clones or updates `~/netlab` on the VM, and
rsyncs the vendor images and `licenses/`. The VM needs read access to the
GitHub repo (SSH key or deploy key). Details:
[images/README.md](images/README.md#syncing-to-the-vm).

### 2. Bootstrap the control node

```bash
./setup/bootstrap-ubuntu.sh
# log out and back in (or `source ~/.bashrc`) so `netlab` is on PATH
./setup/check-host.sh
```

The script installs netlab in a Python venv, then Docker, containerlab, and netmiko.
Set `WITH_ANSIBLE=1 ./setup/bootstrap-ubuntu.sh` if you also want Ansible-based config deployment.

### 3. Import vendor images

```bash
# on the VM
make install-images      # or, from the Mac: make sync-build
```

This builds or imports every image in `images/` that Docker doesn't have yet.
`defaults.yml` already matches the images in this repo; see
[images/README.md](images/README.md) for where each one comes from.

### 4. Validate the toolchain (no vendor images needed)

```bash
cd labs/00-smoke-frr
netlab up
netlab connect r1
netlab down
```

FRR uses a public image, so this proves Docker + containerlab + netlab work before
you deal with vendor downloads and licenses.

### 5. Run a vendor lab

```bash
cd labs/04-multivendor-ospf
netlab up
netlab status
netlab connect cisco
netlab connect arista
netlab connect juniper
netlab down
```

---

## Repo layout

```
defaults.yml                 project-wide netlab defaults (images, addressing)
setup/
  bootstrap-ubuntu.sh        install netlab + Docker + containerlab + netmiko
  check-host.sh              verify virtualization, Docker, groups, modules
  sync-to-vm.sh              (Mac) push repo + rsync vendor images to the VM
  sync.env.example           copy to sync.env (gitignored) and set NETLAB_VM
images/
  README.md                  obtain/import Cisco, Arista, Juniper, Fortinet images
  install-images.sh          (VM) build/import every image Docker doesn't have yet
  build-iol.sh               build Cisco IOL/IOL-L2 vrnetlab images from the CML refplat ISO
  import-ceos.sh             helper for Arista cEOS tar archives
  import-crpd.sh             helper for Juniper cRPD tgz images
  build-fortigate.sh         build the FortiGate vrnetlab image from a qcow2
  check-images.sh            compare netlab-expected images with docker images
labs/
  00-smoke-frr/              toolchain test, no licenses or vendor images
  01-cisco-iol/              2x Cisco IOS, OSPF
  02-arista-eos/             3x Arista EOS triangle, OSPF
  03-juniper-crpd/           2x Junos cRPD, OSPF
  04-multivendor-ospf/       Cisco + Arista + Junos triangle, OSPF
  05-multivendor-bgp/        Cisco + Arista + Junos triangle, eBGP
  06-multivendor-fortigate/  Cisco - FortiGate - Junos chain, OSPF
docs/
  proxmox-vm.md              VM sizing, nested virtualization, networking
  eve-ng-to-netlab.md        concept mapping and workflow differences
Makefile                     shortcuts for common operations
```

Each lab is self-contained: `cd labs/<name> && netlab up`. All labs load
`../../defaults.yml` through `defaults.sources.extra`.

---

## Everyday commands

Run from inside a lab directory:

| Command | What it does |
| --- | --- |
| `netlab up` | Build configs, start containers, deploy initial config |
| `netlab status` | Containers, management IPs, SSH ports |
| `netlab connect <node>` | SSH into a node |
| `netlab initial` | Re-run initial configuration |
| `netlab collect` | Save running configs into the lab directory |
| `netlab graph` | Draw the topology (needs graphviz/d2) |
| `netlab down` | Stop and remove the lab |
| `netlab down --cleanup` | Stop, remove, and delete generated files |
| `netlab up --snapshot` | Restart an existing lab after a reboot |
| `netlab show images` | Image names netlab expects |
| `netlab show devices` | Supported device types |

Or from the repo root:

```bash
make check
make images
make smoke
make up LAB=labs/01-cisco-iol
make status
make connect LAB=labs/01-cisco-iol NODE=r1
make down LAB=labs/01-cisco-iol
```

---

## Adding a lab

```bash
mkdir labs/my-lab
cat > labs/my-lab/topology.yml <<'YAML'
defaults.sources.extra: [ ../../defaults.yml ]

provider: clab
module: [ ospf ]

nodes:
  r1:
    device: eos
  r2:
    device: iol
  r3:
    device: crpd

links:
  - r1-r2
  - r2-r3
  - r3-r1
YAML
cd labs/my-lab && netlab up
```

- Set `device:` per node; mixing vendors on the same link is fine.
- Common modules: `ospf`, `bgp`, `isis`, `eigrp` (Cisco only), `vlan`, `vrf`,
  `evpn`, `vxlan`, `mpls`, `sr-mpls`. See the
  [module reference](https://netlab.tools/module-reference/).
- netlab allocates loopbacks and link subnets automatically. Override with
  `addressing` pools in `defaults.yml` or per node.
- Custom configuration: add Jinja2 templates under `templates/` in the lab dir.

---

## EVE-NG → netlab cheat sheet

| EVE-NG | netlab |
| --- | --- |
| Add a node, pick an image | `nodes: { r1: { device: eos } }` |
| Draw a point-to-point link | `links: [ r1-r2 ]` |
| Multi-point / network cloud | `links` entry with more than two endpoints |
| Connect to outside world | `clab.uplink: <host-nic>` on a node interface |
| Start all nodes | `netlab up` |
| Stop / wipe all nodes | `netlab down` or `netlab down --cleanup` |
| Console into a node | `netlab connect r1` |
| Startup configs | `module:` + `netlab initial`; custom templates in `templates/` |
| Hand-made IP plan | `addressing` pools; netlab allocates addresses |
| Export running configs | `netlab collect` |
| Snapshots | `netlab collect` then `netlab up --reload-config <dir>` |

More detail: [docs/eve-ng-to-netlab.md](docs/eve-ng-to-netlab.md).

---

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `netlab: command not found` | `source ~/.bashrc`, or use the full venv path `~/.venvs/netlab/bin/netlab` |
| `permission denied ... docker.sock` | Log out/in after the installer adds you to `docker`; check `id -nG` |
| `pull access denied for ceos` / `crpd` | Vendor images are not public. Import them and fix the tag in `defaults.yml` |
| `Cannot load Linux kernel module` | Run on the Ubuntu VM, not in an LXC; `sudo apt install linux-modules-extra-$(uname -r)` |
| Management subnet `192.168.121.0/24` clashes | Change `addressing.mgmt.ipv4` in `defaults.yml` |
| cEOS container exits immediately | Use cEOS 4.32+ (cgroups v2 support), or switch the VM to cgroups v1 |
| IOL/Junos unreachable after `netlab up` | `netlab status`, then `docker logs <container>`; check `netlab connect` |
| cRPD mgd/SSH fails with "could not reserve address space" | `echo "vm.mmap_rnd_bits = 28" \| sudo tee /etc/sysctl.d/99-netlab-crpd.conf && sudo sysctl --system` |
| FortiGate passes no traffic | `netlab_default_policy: True` (set in `defaults.yml`) |
| FortiGate config fails at Ansible step | Install `fortinet.fortios` >= 2.3.6; check the license; on 7.0 use HTTP (see `defaults.yml`) |
| Large/VM image labs time out | Raise `defaults.providers.clab.healthy_timeout` and `netlab_check_retries` |
| `netlab up` says lab already running elsewhere | `netlab status --all`, then `netlab down -i <instance>` |

---

## Notes and caveats

- **IOL is fixed at 1500-byte MTU** and cannot do jumbo frames.
- **IOL comes from the Cisco CML refplat ISO**, not a plain CCO download. If you
  do not have CML access, use IOSv instead (needs nested virtualization).
- **cEOS** requires a free Arista account. Import the tar as a Docker image.
- **cRPD** runs basic labs without a license; some features need a Juniper
  license file (`clab.license` on the node).
- **FortiGate** is a VM in a container. FortiOS 7.2+ needs a license (the free
  eval allows 3 interfaces/policies/routes), and netlab configures it through
  Ansible. See [images/README.md](images/README.md#fortinet-fortigate--vrnetlab-vm-in-a-container).
- **Management network** is `192.168.121.0/24` by default. Change it if it
  overlaps anything on your network.
- netlab writes generated files (`clab.yml`, `netlab.snapshot.*`, `node_files/`,
  etc.) into each lab directory; they are gitignored.
- This repo pins image tags in `defaults.yml` to netlab's defaults at the time of
  writing. `netlab show images` is the source of truth for your installed version.

---

## Links

- netlab docs: <https://netlab.tools/>
- Containerlab docs: <https://containerlab.dev/>
- vrnetlab (VM-in-container builds): <https://github.com/srl-labs/vrnetlab>
- Arista cEOS install notes: <https://netlab.tools/labs/ceos/>
- Containerlab cRPD: <https://containerlab.dev/manual/kinds/crpd/>
- Containerlab Cisco IOL: <https://containerlab.dev/manual/kinds/cisco_iol/>
- Platform caveats: <https://netlab.tools/caveats/>
