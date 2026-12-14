# Vendor images

netlab does not download Cisco/Arista/Juniper/Fortinet images for you. It references them
by **Docker image name + tag**. You obtain each vendor image, import it into
Docker, then make the tag match `defaults.yml`.

Check the current mismatch any time with:

```bash
./images/check-images.sh
```

`netlab show images -d <device>` is the source of truth for the netlab version
you installed.

## What's in this folder

Vendor files are gitignored, because the EULAs forbid redistribution and some
files exceed GitHub's size limits. `make sync` copies them to the VM with
rsync instead (see [Syncing to the VM](#syncing-to-the-vm)).

| File | Device | Docker tag |
| --- | --- | --- |
| `refplat-20261113-free-iso/refplat-20261113-free.iso` | source of the two IOL archives below | — |
| `iol-xe-26.02.01.tar.gz` | `iol` | `vrnetlab/cisco_iol:26.02.01` |
| `ioll2-xe-26.02.01.tar.gz` | `ioll2` | `vrnetlab/cisco_iol:L2-26.02.01` |
| `cEOS-lab-4.37.0F.tar.xz` | `eos` | `ceos:4.37.0F` |
| `junos-routing-crpd-docker-amd64-23.4R2-S6.9.tgz` | `crpd` | `crpd:23.4R2-S6.9` |
| `fortios-v7.6.8.qcow2` (FortiGate-VM64-KVM 7.6.8 build 3744, from EVE-NG) | `fortios` | `vrnetlab/vr-fortios:7.6.8` |

`defaults.yml` already points at these tags. `install-images.sh` derives each
tag from the file name, so keep the vendor names, and name FortiGate disks
`fortios-v<version>.qcow2`.

The refplat ISO's signature was checked with `openssl dgst -sha512 -verify`
against the bundled `CML-IMG-REL-CCO_RELEASE.pem`. For a full chain check, run
the bundled `cisco_x509_verify_release.py3` as its `.README` describes. The ISO
itself stays on the Mac; `make sync` extracts the IOL archives from it (about
185 MB instead of 3 GB).

## Syncing to the VM

From the Mac:

```bash
cp setup/sync.env.example setup/sync.env   # once: set NETLAB_VM=user@host
make sync          # push branch, update the VM's clone, rsync images + licenses/
make sync-build    # same, then run images/install-images.sh on the VM
```

`setup/sync-to-vm.sh` does the work:

1. On the first run, extracts `iol-xe-*.tar.gz` / `ioll2-xe-*.tar.gz` from the
   refplat ISO into `images/` (macOS `hdiutil`).
2. Runs `git push -u origin <current branch>`. Uncommitted changes don't sync,
   and the script warns about them.
3. On the VM: clones the repo into `~/netlab` if it's missing, checks out the
   same branch and fast-forwards it. The VM needs read access to the GitHub
   repo (SSH key or deploy key).
4. rsyncs the vendor images in `images/` and `licenses/` (if present). rsync
   only sends changed files, so re-runs are quick.
5. `--build` / `make sync-build`: runs `images/install-images.sh` on the VM,
   which builds or imports every image Docker doesn't have yet and then runs
   `check-images.sh`. You can also run it on the VM with `make install-images`.

To build one image by hand, the individual scripts still work:
`build-iol.sh`, `import-ceos.sh`, `import-crpd.sh`, `build-fortigate.sh`.

---

## Cisco IOS — IOL (recommended)

**What it is:** Cisco IOS/IOS-XE packaged as a Linux binary, not a VM. Very light
(~1 GB RAM, ~1 vCPU) and starts fast. `iol` is L3; `ioll2` adds switching.

**Where it comes from:** the Cisco Modeling Labs (CML) **refplat ISO**. This is
the catch — you need CML access. If you do not have it, use IOSv below.

1. Locate the IOL files in the CML refplat ISO, under `virl-base-images/`:
   - CML 2.10+: `iol-xe-<version>.tar.gz` and `ioll2-xe-<version>.tar.gz`
     (OCI image archives; vrnetlab extracts the IOL binary from them). Skip
     `iol-xe-serial-4eth-*`, which holds a copy of the same archive.
   - CML 2.9 and older: a loose binary such as
     `x86_64_crb_linux-adventerprisek9-ms`

2. Build the containers with the helper, which wraps
   [srl-labs/vrnetlab](https://github.com/srl-labs/vrnetlab) `cisco/iol`:

   ```bash
   # straight from the ISO (mounts it with sudo)
   ./images/build-iol.sh images/refplat-20261113-free-iso/refplat-20261113-free.iso

   # or from the two archives
   ./images/build-iol.sh iol-xe-26.02.01.tar.gz ioll2-xe-26.02.01.tar.gz
   ```

   Manual equivalent (CML 2.10+, keep the archive names):

   ```bash
   git clone https://github.com/srl-labs/vrnetlab.git
   cd vrnetlab/cisco/iol
   cp /path/to/iol-xe-26.02.01.tar.gz /path/to/ioll2-xe-26.02.01.tar.gz .
   make docker-image          # use `sudo make docker-image` if Docker needs root
   docker images | grep cisco_iol
   ```

   **IOS XE 26.x archives need `build-iol.sh`.** In refplat 20261113 the
   `binary.iol` entry is a symlink to `x86_64_crb_linux[-l2]-adventerprisek9-ms`,
   and vrnetlab's extractor only matches regular `*.iol` files. It fails with
   `no IOL binary (*.iol) found in any layer`. `build-iol.sh` pulls the real
   binary out of the layer and stages it as `cisco_iol-<ver>.bin`, so the manual
   `make docker-image` recipe above only works for older archives.

   Older refplat (loose binary): rename the files the way the build expects.
   `build-iol.sh` doesn't handle this case.

   ```bash
   cp /path/to/binary cisco_iol-17.12.01.bin
   cp /path/to/binary cisco_iol-L2-17.12.01.bin
   make docker-image
   ```

3. vrnetlab takes the tag from the archive name: `iol-xe-26.02.01.tar.gz` →
   `vrnetlab/cisco_iol:26.02.01`, and `ioll2-xe-26.02.01.tar.gz` →
   `vrnetlab/cisco_iol:L2-26.02.01`. `defaults.yml` is already set to these.
   For another version, change the tags there or retag:

   ```bash
   docker tag vrnetlab/cisco_iol:<built> vrnetlab/cisco_iol:26.02.01
   ```

   IOS XE 26.x is newer than netlab's default IOL tag (17.16.01a). Run
   `labs/01-cisco-iol` to check it before you build larger labs on it.

**Caveats:** IOL is fixed at 1500-byte MTU (no jumbo frames). Use `ioll2` for
VLAN/STP labs.

---

## Cisco IOSv (fallback, no CML)

Use this if you cannot get the CML refplat ISO. IOSv is a real VM inside a
container, so it needs nested virtualization and more RAM.

1. Download the IOSv qcow2/vmdk from Cisco CCO. The CML refplat ISO in this
   folder also has one: `virl-base-images/iosv-159-3-m14/` (and IOSvL2 in
   `iosvl2-2020/`).
2. Build it with `vrnetlab/cisco/vios`, following the containerlab vrnetlab
   instructions for your image version.
3. Set the image tag in `defaults.yml`:

   ```yaml
   devices:
     iosv:
       clab:
         image: vrnetlab/cisco_vios:15.9.3
   ```

4. In a lab topology, use `device: iosv` instead of `device: iol`.

IOSv has legacy SSH algorithms; `setup/bootstrap-ubuntu.sh` installs netmiko,
which netlab uses to reach it. IOSv is support level *minimal* in netlab.

---

## Arista EOS — cEOS (recommended)

**What it is:** a native container running Arista EOS. No nested VM.

1. Register for a free account at <https://www.arista.com/en/login>.
2. Download `cEOS64-lab-<version>.tar.xz` from the
   [software download page](https://www.arista.com/en/support/software-download).
   Chrome on macOS may save it as `.tar` even though it's still xz-compressed.
   The helper checks the file contents, so either name works. `cEOS-lab-*`
   (32-bit userspace) and `cEOS64-lab-*` both run on x86_64 hosts.
3. Import it with the helper:

   ```bash
   ./images/import-ceos.sh cEOS64-lab-4.34.2F.tar.xz ceos:4.34.2F
   ```

   Or manually:

   ```bash
   unxz cEOS64-lab-4.34.2F.tar.xz          # add -k to keep the .xz
   docker import cEOS64-lab-4.34.2F.tar ceos:4.34.2F
   ```

4. Set the tag in `defaults.yml` if it differs from `ceos:4.34.2F`.

**Caveats:** use cEOS 4.32+ for cgroups v2 hosts (Ubuntu 24.04). Old releases
need cgroups v1. cEOS 4.32+ supports up to ~50 nodes per host.

---

## Juniper Junos — cRPD (recommended)

**What it is:** Junos control plane as a native container, running on the Linux
kernel. No nested VM, ~2 GB RAM.

1. Sign in to Juniper support and download
   `junos-routing-crpd-docker-<version>.tgz`.
2. Load it:

   ```bash
   ./images/import-crpd.sh junos-routing-crpd-docker-26.2R1.7.tgz
   ```

   Or manually:

   ```bash
   docker load -i junos-routing-crpd-docker-26.2R1.7.tgz
   docker images | grep crpd
   ```

3. Set the tag in `defaults.yml` if it differs from `crpd:26.2R1.7`.

**License:** cRPD runs basic labs without a license. Some features need a
Juniper license file. Attach it to a node with `clab.license`:

```yaml
nodes:
  juniper:
    device: crpd
    clab.license: licenses/junos_sfnt.lic
```

Keep license files out of git.

**Caveats:** cRPD does not support EVPN in netlab, and has no unnumbered IPv4.
It is a control-plane-only router by design.

On Linux kernel 6.8+ (Ubuntu 24.04), cRPD's **mgd**/SSH can fail with
*"fatal error - could not reserve address space"*. Fix it on the host with:

```bash
echo "vm.mmap_rnd_bits = 28" | sudo tee /etc/sysctl.d/99-netlab-crpd.conf
sudo sysctl --system
```

`setup/bootstrap-ubuntu.sh` applies this automatically.

---

## Juniper vJunos Router/Switch (fallback)

Use when you need a full Junos VM (data plane, EVPN, etc.). Requires nested
virtualization and 4–6 GB RAM per node.

1. Download the vJunos qcow2 from Juniper.
2. Build it with `vrnetlab/juniper/vjunos-router` or
   `vrnetlab/juniper/vjunos-switch`.
3. Set the image tag and use `device: vjunos-router` or
   `device: vjunos-switch`:

   ```yaml
   devices:
     vjunos-router:
       clab:
         image: vrnetlab/juniper_vjunos-router:26.2R1.7
   ```

---

## Juniper vSRX (optional firewall)

A Junos firewall to compare with the FortiGate. It's a VM inside a container
(nested virtualization, ~4 GB RAM).

1. Download the vSRX 3.0 KVM `.qcow2` (trial) from Juniper.
2. Put it in `vrnetlab/juniper/vsrx/` and run `make`. The result is
   `vrnetlab/juniper_vsrx:<version>`.
3. Uncomment `vsrx` in `defaults.yml` and set the tag. Use `device: vsrx`.

---

## Fortinet FortiGate — vrnetlab (VM in a container)

**What it is:** the FortiGate-VM (FortiOS) KVM image wrapped in a vrnetlab
container. Unlike IOL/cEOS/cRPD, it **needs nested virtualization** (`/dev/kvm`).
About 1 vCPU and 2 GB RAM per node.

netlab device: `fortios`. Expected image: `vrnetlab/vr-fortios:7.6.8`.
netlab support level: *minimal* (netlab doesn't test FortiOS in CI because of
the licensing).

### 1. Get the qcow2

Either:

- **Fortinet support portal** (FortiCare account): Support → VM Images →
  FortiGate → KVM → `FGT_VM64_KVM-v7.4.x.Mxxxx-FORTINET.out.kvm.zip`. Unzip it
  to get `fortios.qcow2`.
- **An existing EVE-NG image** (see [Reusing EVE-NG images](#reusing-eve-ng-images)):
  `/opt/unetlab/addons/qemu/fortinet-FGT-v7.4.x*/virtioa.qcow2`.

Save it in `images/` as `fortios-v<version>.qcow2` (e.g. `fortios-v7.6.8.qcow2`)
so `make sync` and `install-images.sh` pick it up and tag it correctly.

vrnetlab has been tested with FortiOS 6.4.16, 7.0.19, 7.4.12, 7.6.6 and 8.0.0.

### 2. Build the container

```bash
./images/build-fortigate.sh images/fortios-v7.6.8.qcow2 7.6.8
```

The script clones `srl-labs/vrnetlab` to `~/vrnetlab` if it's missing. It
copies the image in as `fortinet/fortigate/fortios-v7.6.8.qcow2`, builds it, and
tags it `vrnetlab/vr-fortios:7.6.8`.

Manual equivalent:

```bash
cd ~/vrnetlab/fortinet/fortigate
cp /path/to/fortios.qcow2 fortios-v7.6.8.qcow2
make docker-build-fortigate REGISTRY=vrnetlab/
```

Current vrnetlab already defaults `REGISTRY` to `vrnetlab/`, and passing it
explicitly guards against an exported `DOCKER_REGISTRY`. If a build ends up as
`vr-fortios:7.6.8`, retag it or change `defaults.yml`.

7.6.8 is newer than the 7.6.6 that vrnetlab lists as tested. It's a patch
release on the same branch, but this combination hasn't been confirmed yet.

If your version isn't 7.6.8, set `devices.fortios.clab.image` in `defaults.yml`.

### 3. Install Ansible + the FortiOS collection

netlab pushes FortiGate config through Ansible, unlike the netmiko-based
devices above:

```bash
WITH_ANSIBLE=1 ./setup/bootstrap-ubuntu.sh
# or, if Ansible is already installed:
ansible-galaxy collection install 'fortinet.fortios:>=2.3.6'
```

`./setup/check-host.sh` reports whether both are present.

### 4. Licensing (read this first)

| FortiOS | Without a license file |
| --- | --- |
| 7.0.x | 15-day evaluation, limited features, one VDOM, **no HTTPS**. Uncomment the HTTP settings under `fortios.group_vars` in `defaults.yml`. |
| 7.2+ (7.4, 7.6) | **Unlicensed.** Register one VM per FortiCare account for a permanent evaluation license: max **3 interfaces, 3 firewall policies, 3 routes**. |

- The license is tied to the VM serial number and UUID. Pin the UUID on the
  node so a rebuilt container still matches. netlab's docs call the variable
  `FORTIGATE_UUID` and vrnetlab's README calls it `UUID`, so set both (see
  `labs/06-multivendor-fortigate/topology.yml`).
- License file: `clab.license: <path>` on the node. vrnetlab loads it as
  `/tftpboot/appliance.lic` on boot. Keep `.lic` files in `licenses/`, which is
  gitignored.
- Default credentials after bootstrap: `admin` / `admin`.

### Caveats

- A FortiGate **forwards nothing by default**. `defaults.yml` sets
  `netlab_default_policy: True` so netlab adds an allow policy.
- MTU defaults to 1500 on 7.4/7.6.
- Extra loopbacks may fail (the template doesn't set the interface type).
- BGP graceful restart: only enable/disable, timers 1–3600.
- Plan for **one FortiGate per lab** with the 7.2+ eval license.

---

## Reusing EVE-NG images

You can reuse most EVE-NG images, because EVE keeps clean base images on disk.
A running node writes to an overlay under `/opt/unetlab/tmp/`, so the base image
stays untouched. The exception is any image you "committed" a node back into.

List what EVE has:

```bash
ssh root@<eve-ng> 'ls /opt/unetlab/addons/qemu/ /opt/unetlab/addons/iol/bin/'
```

Copy an image to the netlab VM, e.g. FortiGate:

```bash
scp root@<eve-ng>:/opt/unetlab/addons/qemu/fortinet-FGT-v7.6.8/virtioa.qcow2 \
    ~/images/fortios-v7.6.8.qcow2
./images/build-fortigate.sh ~/images/fortios-v7.6.8.qcow2 7.6.8
```

| EVE-NG folder | Use for | Notes |
| --- | --- | --- |
| `qemu/fortinet-FGT-v*` → `virtioa.qcow2` | `fortios` | Use the version in the folder name. |
| `iol/bin/x86_64_crb_linux-adventerprisek9-ms*` | `iol` | Loose-binary path above; rename to `cisco_iol-<ver>.bin`. |
| `iol/bin/i86bi_linux-*` | — | Old 32-bit IOL. vrnetlab doesn't document support for it; don't count on it. |
| `qemu/vios-*` / `qemu/viosl2-*` → `virtioa.qcow2` | `iosv` / `iosvl2` | Build with `vrnetlab/cisco/vios`. |
| `qemu/vsrxng-*` → `virtioa.qcow2` | `vsrx` | Build with `vrnetlab/juniper/vsrx`. |
| `qemu/vjunosrouter-*` / `qemu/vjunosswitch-*` | `vjunos-*` | Build with `vrnetlab/juniper/vjunosrouter` / `vjunosswitch`. |
| `qemu/veos-*` | — | vEOS VM. Use cEOS instead, which is a native container. |

For any vrnetlab build, check that directory's README for the expected input
filename. vrnetlab derives the image tag from it.

---

## After importing

```bash
./images/check-images.sh
cd labs/00-smoke-frr && netlab up      # toolchain, no vendor images
cd ../01-cisco-iol && netlab up        # Cisco
cd ../02-arista-eos && netlab up       # Arista
cd ../03-juniper-crpd && netlab up     # Juniper
cd ../04-multivendor-ospf && netlab up # all three
cd ../06-multivendor-fortigate && netlab up # Cisco + FortiGate + Juniper
```

If an image is missing, netlab fails at `netlab up` with a Docker "image not
found" or "pull access denied" error. Vendor images are not on public registries.
