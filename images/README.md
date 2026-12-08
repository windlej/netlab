# Vendor images

netlab does not download Cisco/Arista/Juniper images for you. It references them
by **Docker image name + tag**. You obtain each vendor image, import it into
Docker, then make the tag match `defaults.yml`.

Check the current mismatch any time with:

```bash
./images/check-images.sh
```

`netlab show images -d <device>` is the source of truth for the netlab version
you installed.

---

## Cisco IOS — IOL (recommended)

**What it is:** Cisco IOS/IOS-XE packaged as a Linux binary, not a VM. Very light
(~1 GB RAM, ~1 vCPU) and starts fast. `iol` is L3; `ioll2` adds switching.

**Where it comes from:** the Cisco Modeling Labs (CML) **refplat ISO**. This is
the catch — you need CML access. If you do not have it, use IOSv below.

1. Mount the CML refplat ISO and locate the IOL files:
   - CML 2.10+: `iol-xe-<version>.tar.gz` and `ioll2-xe-<version>.tar.gz`
   - CML 2.9 and older: a loose binary such as
     `x86_64_crb_linux-adventerprisek9-ms`

2. Build the container with
   [srl-labs/vrnetlab](https://github.com/srl-labs/vrnetlab):

   ```bash
   git clone https://github.com/srl-labs/vrnetlab.git
   cd vrnetlab/cisco/iol

   # CML 2.10+: keep the archive name
   cp /path/to/iol-xe-17.18.02.tar.gz .
   cp /path/to/ioll2-xe-17.18.02.tar.gz .

   make docker-image          # use `sudo make docker-image` if Docker needs root
   docker images | grep cisco_iol
   ```

   Older refplat (loose binary) — rename the files as the build expects:

   ```bash
   cp /path/to/binary cisco_iol-17.12.01.bin
   cp /path/to/binary cisco_iol-L2-17.12.01.bin
   make docker-image
   ```

3. The build produces tags like `vrnetlab/cisco_iol:17.18.02` and
   `vrnetlab/cisco_iol:L2-17.18.02`. Point `defaults.yml` at your versions:

   ```yaml
   devices:
     iol:
       clab:
         image: vrnetlab/cisco_iol:17.18.02
     ioll2:
       clab:
         image: vrnetlab/cisco_iol:L2-17.18.02
   ```

   Or retag to netlab's default:

   ```bash
   docker tag vrnetlab/cisco_iol:17.18.02 vrnetlab/cisco_iol:17.16.01a
   ```

**Caveats:** IOL is fixed at 1500-byte MTU (no jumbo frames). Use `ioll2` for
VLAN/STP labs.

---

## Cisco IOSv (fallback, no CML)

Use this if you cannot get the CML refplat ISO. IOSv is a real VM inside a
container, so it needs nested virtualization and more RAM.

1. Download the IOSv qcow2/vmdk from Cisco CCO.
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
   (Chrome on macOS may save it as `.tar`; rename it to `.tar.xz`.)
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

## After importing

```bash
./images/check-images.sh
cd labs/00-smoke-frr && netlab up      # toolchain, no vendor images
cd ../01-cisco-iol && netlab up        # Cisco
cd ../02-arista-eos && netlab up       # Arista
cd ../03-juniper-crpd && netlab up     # Juniper
cd ../04-multivendor-ospf && netlab up # all three
```

If an image is missing, netlab fails at `netlab up` with a Docker "image not
found" or "pull access denied" error. Vendor images are not on public registries.
