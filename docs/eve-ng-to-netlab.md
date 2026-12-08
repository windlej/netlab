# EVE-NG → netlab

netlab is not a GUI hypervisor. It is a **topology compiler + orchestrator**:
you describe the lab in YAML, netlab generates containerlab (or Vagrant) and
Ansible configuration, starts the lab, and pushes initial configuration.

You still get a CLI on every device. You just stop hand-building the underlay.

## Concept mapping

| EVE-NG | netlab |
| --- | --- |
| Node | `nodes` entry |
| Image / template | `device` (`iol`, `eos`, `crpd`) + image tag in `defaults.yml` |
| Point-to-point link | `links: [ r1-r2 ]` |
| Network cloud / multi-point | `links` entry with 3+ endpoints |
| Startup config | `module:` + templates; `netlab initial` deploys it |
| Console (telnet) | `netlab connect r1` (SSH) |
| Wipe the lab | `netlab down --cleanup` |
| Snapshots | `netlab collect`, then `netlab up --reload-config <dir>` |
| Export running configs | `netlab collect` |
| IP plan by hand | `addressing` pools; netlab allocates |
| Link labels / notes | interface/link `description` attributes |

## Workflow difference

EVE-NG: click nodes, wire them, boot, configure by hand.

netlab: declare intent, let modules generate config, then verify.

Example — three routers, OSPF, with loopbacks:

```yaml
provider: clab
module: [ ospf ]

nodes:
  cisco:
    device: iol
  arista:
    device: eos
  juniper:
    device: crpd

links:
  - cisco-arista
  - arista-juniper
  - juniper-cisco
```

`netlab up` allocates loopbacks and link subnets, writes per-vendor interface
and OSPF configuration, and deploys it. You do not configure the underlay by
hand.

## When you still need the CLI

- Troubleshooting or one-off changes: `netlab connect <node>`.
- `netlab collect` saves running configs. Note that re-running `netlab initial`
  may overwrite manual changes.
- For permanent custom config, add a Jinja2 template under `templates/` and
  deploy it with `netlab config <template>`.

## Links and networks

| EVE-NG | netlab |
| --- | --- |
| Drag a cable between two nodes | `links: [ r1-r2 ]` |
| Add multiple nodes to one segment | `links: [ { r1: {}, r2: {}, r3: {} } ]` or the `interfaces` list form |
| Bridge to the outside | `clab.uplink: <host-nic>` on a node's link |
| VLAN trunk | `module: [ vlan ]` + link/VLAN attributes |

Multi-access example:

```yaml
links:
  - interfaces: [ r1, r2, r3 ]
```

## Multi-vendor gotchas

- Cisco `iol` is fixed at 1500-byte MTU.
- cEOS and cRPD are native containers; no nested VM.
- IOSv / vJunos VM images need nested virtualization and more RAM.
- Feature support differs by vendor. Check
  <https://netlab.tools/platforms/> and <https://netlab.tools/caveats/> before
  designing a large lab.

## Useful commands

| Command | Use |
| --- | --- |
| `netlab create` | generate configs without starting anything |
| `netlab up` | create + start + configure |
| `netlab status` | show running containers and management IPs |
| `netlab connect r1` | SSH into a node |
| `netlab collect` | save running configs |
| `netlab graph` | draw the topology |
| `netlab down` | stop the lab |
| `netlab show devices` | list supported device types |
| `netlab show images` | list expected image names |
