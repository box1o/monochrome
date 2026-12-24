# Guided Proxmox setup

## Try it first

```bash
bash ~/homelab.sh --dry-run
```

Choose **Default config** to load the private JSON or bundled preset, **Add VM** to enter resources or **Browse services** to try the
menus and compare access options. Back returns to the service categories,
then to the rehearsal menu. Rehearsal never asks for keys, connects to a VM
or runs installers. It does not save choices. The domain options explain
the live steps. To deploy later, run the bundle without flags on Proxmox.

Run `bash homelab.sh --preview` from the repository for a list of required fields.
Use `--plan` to build a temporary plan from scratch. Neither mode contacts Proxmox.
Run `bash homelab.sh` from a checkout on the node to open the wizard.
An installed Monochrome CLI also accepts `monochrome homelab`.
The UI uses the shared menu library with Gum if available. Set
`MONO_PLAIN=1` for numbered Bash menus.

For private HTTPS, start with the [Core setup and browser steps](DOMAINS.md).

## Transport

Build a standalone file on your workstation, then copy it to the Proxmox
node and run it as root. Only the installer and shell library are bundled.
The embedded checksum detects corruption. Verify the file's origin separately.

```bash
bash scripts/homelab/bundle.sh > ~/homelab.sh
bash ~/homelab.sh --preview
```

The repository is private. Clone it on your authenticated workstation with
`gh repo clone box1o/monochrome`. Build the bundle there and transfer it over
SSH. The Proxmox host needs no GitHub token. Use `bash homelab.sh --defaults`
to inspect the bundled plan without contacting a node.

## First launch on Proxmox

Run the standalone file from the node shell as root. If Gum is missing,
type `GUM` to install the verified amd64 package or press Enter for numbered
menus. Use arrow keys and Enter with Gum. Offline mode never installs packages.
If the node needs jq for inventory, the wizard asks separately.

## Provision

1. Use a standalone node with existing local Debian 13 or Ubuntu
   24.04 Cloud-Init templates. Check that scsi0 is the OS drive, net0
   is on the intended DHCP network, the template has no passthrough devices
   or extra data disks, and Cloud-Init enables key-only SSH and passwordless
   sudo for the configured user. Guests inherit the template display. Install jq if
   prompted. A node without those templates needs preparation first.
2. Use **List VMs** to see running and stopped VMs and template IDs on this node.
   Choose **Add VM** and pick an active VM storage pool by name and free space.
   Offline sessions defer storage selection. Enter each VM’s
   ID, hostname, vCPUs, RAM in MiB, disk in GiB and template ID. No fields
   are prefilled. Repeat **Add VM** as needed. **Undo last VM** removes
   only a draft. **Change storage** applies to the whole batch.
   Select **Create VMs** and review the totals,
   target storage and any CPU overcommit before typing CREATE. Clones use
   host CPU, DHCP, automatic startup and the mono user. The node keeps its
   generated key and known hosts under /root/.config/monochrome/homelab.
3. Creation stops on failure. Inspect any partial VM in Proxmox before
   continuing. Existing IDs and names are rejected. Skip previously created
   VMs when returning. Nothing is automatically deleted.
4. Choose **Post-install**. Verify its first SSH fingerprint against the
   console. Enter the guest’s private IPv4 address from your DHCP leases.
   Start with **System → Base** and reserve the guest's IP in your router.
   Each installation requires INSTALL. The service menu stays open afterward.

## Services

Use fresh, single-NIC guests. Docker and application setup install an nftables
guard on the guest's primary interface before Docker starts. New inbound LAN
TCP/UDP is blocked except SSH, DHCP and Tailscale transport. Existing custom
firewalls, multi-NIC setups and public hosting require separate review.

- **System** offers Docker, developer tools and Tailscale. Browser login is
  recommended. Alternatively use a short-lived single-use auth key. Existing
  enrollment is retained. No subnet routes or public Funnel are configured.
- **Core** offers Homepage, Pi-hole, Uptime Kuma and Domains. Enroll before
  Pi-hole. DNS binds to the guest's tailnet address. Pi-hole may need a
  container restart if Docker beats Tailscale at boot. See the
  [private domain guide](DOMAINS.md) for wildcard HTTPS and split DNS.
- **Media** offers Immich and Jellyfin. **Media tools** groups Seerr,
  Sonarr, Radarr and Prowlarr.
  Immich uses a separate pinned Compose stack with PostgreSQL, Valkey and
  machine learning. Keep original photos until independent backups work.
  Jellyfin reads /srv/media. The other media tools share a Docker network
  with Jellyfin. Link them manually using names such as mono-jellyfin:8096.
- **Automation** offers Home Assistant Container (no Supervisor or OS add-ons)
  and a loopback MQTT broker on 1883. Discovery and USB devices require
  separate configuration. MQTT uses the mono account.
- **Development** offers Gitea, the official Coolify installer, PostgreSQL, Redis
  and single-node Garage. Use a fresh dedicated VM for Coolify. Manage
  project databases in Coolify or use the separate local containers. Garage
  uses region garage and default-bucket with no replication. Service secrets
  are under /srv/monochrome/mono-<lowercase-service>/ on the guest.

For web apps choose loopback or Tailscale Serve. Enroll first and enable
tailnet HTTPS for Serve. Review tailnet access rules and finish first-admin
registration promptly. Use loopback plus an SSH tunnel for initial setup
on a shared tailnet. Selecting loopback later does not remove an existing
Serve route. Use tailscale serve status to check routes. Third-party images
and vendor scripts can change. Inspect them before use. This wizard installs
services. It does not migrate data, link accounts, install a desktop or
configure public DNS. Run `bash checks/homelab.sh` for offline regression tests.


## More apps

Use **Loopback** for first-time setup on a shared tailnet. The URL shown
belongs to the guest. Use a local SSH tunnel or configure a private route
from Core. For **Tailscale**, use the guest’s full tailnet name and the HTTPS
port below. Each app installs separately.

| Menu | App | Guest port | HTTPS | First use |
| --- | --- | ---: | ---: | --- |
| Development | [Gitea](https://docs.gitea.com/installation/install-with-docker/) | 3100 | 8455 | Choose SQLite, set the external URL and create the admin during setup. Git over HTTPS only. |
| Productivity | [FreshRSS](https://github.com/FreshRSS/FreshRSS/tree/edge/Docker) | 8180 | 8456 | Choose SQLite and create a user. |
| Productivity | [Linkding](https://linkding.link/installation/) | 9090 | 8457 | Create the first admin using the guest command below. |
| Productivity | [Excalidraw](https://github.com/excalidraw/excalidraw) | 8181 | 8458 | Export drawings. No collaboration server is installed. |
| Utilities | [ITTools](https://github.com/CorentinTh/it-tools) | 8182 | 8459 | Open the toolbox in the browser. |
| Utilities | [CyberChef](https://github.com/gchq/CyberChef) | 8183 | 8460 | Open a recipe in the browser. |

On the Linkding VM run

```bash
sudo docker exec -it mono-linkding python manage.py createsuperuser
```

Back up the Docker volumes `mono-gitea`, `mono-freshrss`,
`mono-freshrss-extensions` and `mono-linkding` for installed services.
The three browser tools have no server-side data volume or login gate.

## Default config

The [portable preset](default.json) uses local-lvm, vmbr0 and templates
9000 (Debian) and 9001 (Ubuntu). Choose **Default config** with an empty
draft. A private profile takes precedence. **Portable preset** lets you
preview the shared layout when a private profile exists. VMs without an IP
and MAC pair use DHCP with a new MAC. Check the router lease at post-install.

The five clones total 26 GiB RAM and 688 GiB disk. Restore Home Assistant OS
separately as VM 140 with 2 GiB RAM and 32 GiB disk or more if required by
the backup. Budget 28 GiB RAM and 720 GiB disk before host overhead. Keep
that ID free. Restore the coordinator data and attach the USB dongle only
after stopping the previous coordinator. Configure Zigbee2MQTT to use the
separate Mosquitto broker. Skip the Home Assistant container.

The service lists are suggestions. **Create VMs** requires CREATE and
**Post-install** requires INSTALL for each service. Use either Coolify-managed
data services or the standalone PostgreSQL, Redis and Garage installers.
Avoid duplicates. Provision the Agents desktop and T3 separately. The preset
contains no private DNS settings, credentials or backups.

Loading a profile alone makes no changes. Existing VM IDs and names block
creation. The wizard never removes VMs.

Store the JSON outside Git at `~/.config/monochrome/homelab/default.json`
on the machine running the wizard. Override with `MONO_HOMELAB_CONFIG`.
Use a separate copy on your workstation for offline planning. Example with
fictional network values for one guest:

```json
{
  "storage": "local-lvm",
  "bridge": "vmbr0",
  "vms": [
    {
      "id": 100, "name": "core", "cores": 2, "ramMiB": 2048,
      "diskGiB": 32, "template": 9000,
      "mac": "02:00:00:00:00:01", "ip": "192.168.0.10",
      "services": ["Base", "Tailscale", "Docker"]
    }
  ]
}
```

Use only MACs reserved for these VMs. DHCP supplies each address. The IP
is used for SSH when ID, name and MAC match. Post-install shows the service
order for manual selection. Verify the SSH fingerprint after every rebuild.
Keep credentials out of the file and back up the profile separately.
