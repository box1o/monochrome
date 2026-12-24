# Read-only Proxmox telemetry

Run on a trusted Linux host with systemd, Python 3 and mosquitto-clients.
Home Assistant must use the same private MQTT broker with discovery enabled.
The dashboard expects VMs 100, 110, 120, 130, 140 and container 150. Adjust
the view for other IDs. No guest power or host management commands are sent.

1. Create a separate Proxmox account and a privilege-separated API token.
   Grant only Sys.Audit, VM.Audit and Datastore.Audit to both on the relevant
   resources. Use a hostname matching the certificate and the correct node name.
2. Create a root-only directory `/etc/mono-pve` with mode 0700. Use mode 0600
   for its files. Put PVE_HOST and PVE_NODE assignments in node.env, the trusted
   CA in ca.pem and the complete user@realm!tokenid=value string in token.
   Configure mosquitto_pub in the same directory with broker address, port,
   authentication and TLS settings, one CLI option per line. Allow publishing
   to mono/proxmox/state and the exact homeassistant/sensor/mono_pve_NAME/config topics using
   broker-supported ACLs. MQTT wildcards must occupy an entire topic level.
3. Install metrics.py as `/usr/local/bin/mono-pve.py` and the service unit in
   `/etc/systemd/system`. Reload systemd and enable mono-pve.service. Confirm
   sensor.pve_status becomes online and the guest counts match Proxmox.

The service reads every 30 seconds. Measurements expire after 120 seconds.
Discovery entries are retained. Revoke the token and remove the retained
entries for this device if retiring the service.
