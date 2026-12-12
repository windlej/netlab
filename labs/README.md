# Labs

Run each lab from its own directory:

```bash
cd labs/<name>
netlab up
netlab status
netlab connect <node>
netlab down
```

| Lab | Devices | Module | Image prerequisites |
| --- | --- | --- | --- |
| `00-smoke-frr` | 2x FRR | OSPF | none (public image) |
| `01-cisco-iol` | 2x Cisco IOS | OSPF | `vrnetlab/cisco_iol` |
| `02-arista-eos` | 3x Arista EOS | OSPF | `ceos` |
| `03-juniper-crpd` | 2x Junos cRPD | OSPF | `crpd` |
| `04-multivendor-ospf` | Cisco + Arista + Junos | OSPF | all three |
| `05-multivendor-bgp` | Cisco + Arista + Junos | eBGP | all three |
| `06-multivendor-fortigate` | Cisco + FortiGate + Junos | OSPF | `cisco_iol`, `vr-fortios`, `crpd` + Ansible, nested virt, FortiGate license |

Every topology loads the shared defaults with:

```yaml
defaults.sources.extra: [ ../../defaults.yml ]
```

`defaults.yml` at the repo root pins image tags and the loopback pool. Edit it
after importing images.

## Suggested path

1. `00-smoke-frr` — prove Docker/containerlab/netlab work.
2. One vendor at a time: `01`, `02`, `03`.
3. `04-multivendor-ospf` — cross-vendor OSPF adjacency.
4. `05-multivendor-bgp` — cross-vendor eBGP.
5. `06-multivendor-fortigate` — OSPF through a FortiGate (sort out the license first).

## Where to go next

- Add a host: `device: linux` (and `role: host` for a pure host).
- Add VLANs/EVPN: `module: [ vlan, vrf, bgp, evpn ]` (check per-vendor support).
- Add MPLS/SR: `module: [ ospf, mpls, sr-mpls ]`.
- Validate the lab: netlab has a validation framework — see
  <https://netlab.tools/topology/validate/>.
- Custom config: drop Jinja2 templates in `templates/` and use `netlab config`.

Check per-platform feature support before designing a big lab:
<https://netlab.tools/platforms/>.
