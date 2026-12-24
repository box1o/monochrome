# Home Assistant

Build a fresh restore directory on a workstation with Bash, jq, yq and GNU utilities.
The output contains no login data. The builder refuses an existing destination.

```bash
bash home-assistant/build.sh ~/mono-ha-restore
```

## Theme only

Copy `themes/mono.yaml` from the output into Home Assistant's `/config/themes/`.
Merge the frontend include from [configuration.example.yaml](configuration.example.yaml)
if necessary. Reload themes, then select **Mono** in your profile. The source is
[themes/mono.yaml](../themes/mono.yaml) and its [adapter](../themes/templates/home.yaml).
Use the builder to refresh it after palette changes.

## Full restore

1. Back up the existing instance and dashboard configuration. Test in a separate
   instance first. Avoid duplicate helpers, automations and dashboard paths.
2. Copy the desired packages, dashboards, scripts, theme and www files into the
   corresponding directories under `/config`. Merge only missing keys from the
   configuration example. The two dashboards use YAML mode and shared views.
   Keep the paths `dashboard-overview` and `dashboard-kiosk`. A storage-mode
   dashboard with the same path must be resolved before enabling these entries.
3. Register these JavaScript modules in dashboard resources, once each, under
   `/local/` — `mono-navigation.js`, `mono-water-heater.js`,
   `mono-pc-applications.js`, `mono-pc-layout.js` and `mono-pc-metrics.js`.
   Navigation imports `mono-more-info.js` directly. Install Mushroom, Bubble
   Card, mini-graph-card, Swiss Meteo, Kiosk Mode, PIN Lock Card and Media
   Gallery List Card separately. Verify that the installed versions support
   the card names in the YAML. The old presence bypass is intentionally omitted.
4. Adapt the entity names to your own devices. Configure MQTT, Zigbee2MQTT,
   Assist, calendars, weather, mobile notifications, the camera and media source,
   Actual Budget and to-do lists separately. The room selector covers lab, main,
   kitchen, bathroom and corridor. For an existing installation keep the current
   helper if it already exists. Configure the [desktop agent](../scripts/pc-control/README.md)
   and [Proxmox metrics](proxmox/README.md) before using those views.
5. Fill the private settings below, validate the Home Assistant configuration and
   restart. Verify the switches and power targets before enabling automations.
   Check the monthly meter instructions at the top of the water heater package.
   Choose overview as default and keep kiosk and Zigbee2MQTT in your sidebar.

## Private settings

Define these in the instance's own `secrets.yaml`. Skip unused packages and
remove their corresponding views or cards. Keep a separate encrypted backup
of the actual configuration and device pairings.

| Key | Required value |
| --- | --- |
| mono_pc_codes, mono_security_codes, mono_server_codes | Separate lists of quoted PIN strings |
| mono_dashboard_users | List of permitted dashboard user IDs for the restricted card |
| mono_calendars, mono_primary_calendar | List of calendar entity IDs and a single writable calendar ID |
| mono_proxmox_url, mono_budget_url, mono_planner_url | Private links without tokens |
| planner_telegram_url, planner_telegram_chat_id | Private bot endpoint and recipient |
| mono_gym_route | Walking directions URL or an empty string |
| mono_camera_check | Trusted local command invoking python /config/scripts/lab_camera_check.py with host and CA path |
| skidsteer_pc_auth | Bearer header for the desktop agent |

Dashboard values reach the browser even when referenced with `!secret`.
PIN cards and visibility filters are visual controls only. Restrict actual
access with authentication and network policy. Keep backend tokens out of
frontend URLs. No private service credentials or live device registry are included.
