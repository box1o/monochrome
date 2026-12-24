# Private domains

Use one dedicated Core VM. The wizard supports a Cloudflare-hosted DNS zone
and one level of names such as `photos.example.org`. A domain registered elsewhere
can work if Cloudflare already hosts its DNS. If Vercel still runs DNS, stop.
Do not change nameservers without checking existing sites, email and DNSSEC.

## 1. Prepare Core

Open **Post-install**, select Core and verify its SSH fingerprint.
Run **System → Base**, then **System → Tailscale → Browser**. Open the printed
link and approve Core in your own tailnet. Run **Core → Pi-hole → Loopback**.
Keep Core online. Its Tailscale IPv4 address must remain stable.

## 2. Authorize certificate renewal

1. In the [Cloudflare dashboard](https://dash.cloudflare.com/), check the zone is Active.
2. Open [API Tokens](https://dash.cloudflare.com/profile/api-tokens) → Create Token → Edit zone DNS.
3. Allow Zone DNS Edit only for the specific zone. Create and copy the token.
   This allows changes to all records in that zone. Keep it private.
4. On Core in the wizard, choose **Core → Domains → Set up HTTPS**.
   Enter the zone and your email. Review the subscriber agreement, type
   `ACCEPT`, then paste the token into the hidden prompt.

Certbot stores the token on Core in `/srv/monochrome/domains/cloudflare.ini`
with owner-only access. DNS-01 creates temporary public TXT records. The
wildcard appears in certificate transparency logs. No public service A or
AAAA records, port forwarding or Funnel are required.

## 3. Connect an application

Install the app first. Return to **Post-install → Core VM → Core → Domains
→ Add a route**. Enter just the label, for example `photos`.

| Location | Choose | Enter |
| --- | --- | --- |
| Core | Core loopback HTTP | Local port, e.g. Homepage 3000 or Pi-hole 8081 |
| Another VM | Tailscale Serve HTTPS | Full guest machine name and Serve port, e.g. Immich 8443 or Jellyfin 8444 |

For another VM, first enable HTTPS certificates in [Tailscale DNS](https://login.tailscale.com/admin/dns),
enroll the guest and select Tailscale when installing the app. Copy its
name from [Machines](https://login.tailscale.com/admin/machines). Allow Core
to reach that Serve port. Use trusted HTTP apps only. Every client allowed
to reach Core on TCP 443 can reach **all** its routes. Apply app authentication
and tailnet access rules before adding a route. Type `ROUTE` to confirm.

## 4. Point clients to Pi-hole

1. In [Tailscale DNS](https://login.tailscale.com/admin/dns) choose Nameservers → Add nameserver → Custom.
2. Enter the Core Tailscale IPv4 printed by the wizard. Enable **Restrict to domain**.
3. Enter the exact hostname, e.g. `photos.example.org`. Save. Repeat for each
   hostname so unrelated public sites keep working. Leave global override off.
4. Allow trusted clients to reach Core on TCP/UDP 53 and TCP 443. Enable
   Tailscale DNS on the client and open the HTTPS URL. The installer disables
   DNS acceptance on server VMs to avoid resolver loops.

## Checks and recovery

Use **Show routes** for the list. On Core run `sudo certbot renew --dry-run`
and `systemctl status certbot.timer`. Caddy starts on the first route and
restarts briefly for changes and renewals. Check `sudo docker logs mono-private-proxy`
if HTTPS fails. After a reboot verify Pi-hole is running once Tailscale is up.
If DNS fails, remove the exact split DNS rule to undo the client change.
A failed check can leave partial configuration. Inspect the files under
`/srv/monochrome/domains/proxy/routes` and the Pi-hole volume under
`/etc/pihole/hosts/mono-*.list` before retrying. Existing routes with a
different target are rejected. Use a new label if moving a service.
