# Health hub on jupiter

One place for the data from three services, checked against each other:

- **TrainerDay**: indoor rides
- **OMRON connect**: home blood pressure and weight
- **Garmin Connect**: sleep, HRV, resting HR, stress, Body Battery, training load

Garmin Connect is the hub: everything is copied there first. jupiter then
reads it back into InfluxDB, and from there into a Grafana dashboard at
<https://health.jupiter.vezzalini.org>. At **07:00** a short brief goes to
Telegram: the numbers, rule-based flags and 2–3 sentences from a model on
Venice (a fraction of a cent a day; the rest costs nothing).

```
TrainerDay ──(its own upload)──> intervals.icu ──[td-bridge, every 30 min]──> Garmin Connect
OMRON connect ──[omramin, hourly]─────────────────────────────────────────> Garmin Connect
Garmin Connect ──[garmin-fetch, always on]──> InfluxDB ──> Grafana (health.jupiter.vezzalini.org)
InfluxDB + intervals.icu ──[n8n "Health Brief", 07:00]──> Venice ──> Telegram
```

Private like every web UI on jupiter (the LAN, or Tailscale:
[jupiter-remote-access.md](jupiter-remote-access.md)). The Authelia login is the only one: nginx hands Grafana the
user Authelia let through (`Remote-User`), and Grafana signs that user in as an
admin (`services.health-hub.proxyLogin`, Grafana's `auth.proxy`). The `admin`
password in `secrets/jupiter.yaml` still works on Grafana's own login form.

## 0. How it is built

| Piece | What | Where | Tier ([adding-software.md](adding-software.md)) |
| --- | --- | --- | --- |
| InfluxDB 1.x | the database (`GarminStats`), no auth | `services.influxdb`, set by the module | 1 |
| Grafana | dashboards "Health cross-check" (home) and "Garmin Stats" | `services.grafana`, set by the module | 1 |
| garmin-fetch | Garmin → InfluxDB, every 5 min | container `garmin-fetch`, `pins/oci-images.json` | 2 |
| omramin | OMRON → Garmin (blood pressure, weight) | flake input `omramin`, `modules/health-hub/omramin.nix` | 3 |
| td-bridge | intervals.icu → Garmin (TrainerDay rides) | `modules/health-hub/td_bridge.py` | own script |
| Health Brief | the 07:00 Telegram message | n8n workflow ([jupiter-n8n.md](jupiter-n8n.md)) | — |

All of it is `services.health-hub` (`modules/health-hub/default.nix`), enabled in
`hosts/jupiter/default.nix`. The proxy host `health` and the home page tile
("Health" group) are set there and in `hosts/jupiter/homepage.nix`.

Notes on the pieces:

- **Why intervals.icu.** Garmin accepts finished activities only from selected
  partners, and TrainerDay is not one of them. TrainerDay does upload every
  ride to intervals.icu (free, with a public API), and td-bridge copies the
  original FIT file from there to Garmin. Only `OAUTH_CLIENT` sources are copied
  (`services.health-hub.intervals.sources`): copying `GARMIN_CONNECT` activities
  back would loop, and an assertion refuses it. Garmin answers 409 for a
  duplicate, which the bridge counts as done.
- **omramin has no release tags.** It is pinned to a commit in `flake.nix`, so
  `scripts/check-pins.py` does not propose updates. Move it by hand after
  reading upstream's `CHANGELOG.md`.
- **The garmin-grafana dashboard** is fetched from the project's `v0.6.0` tag
  with its own hash, so an image update PR never breaks the build. Bump it
  together with the image when the dashboard changes. It needs the hourly
  heatmap panel plugin, which the module installs.
- **Everything that logs in to Garmin or OMRON** runs as the `health-hub` user
  (uid 13100, also used by the container) with tokens in `/var/lib/health-hub`:
  `garmin-fetch/`, `td-bridge/garmin/`, `omramin/`. garmin-fetch and the bridge
  each have their own login, so neither refreshes the other's tokens. No
  password is stored anywhere: an expired login needs a new MFA code anyway.
- **The brief reaches InfluxDB** at `http://host.containers.internal:8086` from
  the n8n container. InfluxDB listens on all addresses, and the firewall opens
  8086 only on `podman+` interfaces, never on the LAN.

## 1. One-time setup

1. **intervals.icu**: create a free account at <https://intervals.icu>. In
   TrainerDay (website → Connections) connect intervals.icu. In intervals.icu,
   Settings → Developer settings → API key.
2. **Secrets** (from a machine that can edit `secrets/jupiter.yaml`):
   ```bash
   scripts/set-secret.sh jupiter intervals-icu-api-key
   scripts/set-secret.sh jupiter grafana-admin-password   # your Grafana login
   scripts/set-secret.sh jupiter grafana-secret-key       # any random string, e.g. `head -c 32 /dev/urandom | base64`
   ```
   Commit, push, `nsync`.
3. **Garmin login** on jupiter: two logins (one for garmin-fetch, one for the
   bridge), each with its own MFA code:
   ```bash
   sudo health-hub-login
   ```
4. **OMRON** on jupiter: omramin's wizard (its own Garmin login with MFA, the
   OMRON EU account, then pick the blood pressure monitor):
   ```bash
   sudo omramin-init                       # = omramin init
   sudo omramin-init omron list            # any other omramin command
   ```
5. **n8n credentials**: open the "Health Brief" workflow and create:
   - `intervals.icu`: Basic Auth, user `API_KEY`, password = the API key
     (nodes *Rides Yesterday* and *Fitness Today*)
   - nothing for the model: node *Coach Model* is an OpenAI Chat Model with the
     credential `OpenAI account`, which is Venice (the one the Daily Briefing's
     *Briefing Model* uses), model `deepseek-v4-1-flash`.

   Run the workflow once by hand, then publish it.
6. **Backfill** (optional):
   ```bash
   sudo health-hub-bridge --since 2026-01-01   # old TrainerDay rides → Garmin
   sudo health-hub-omramin --days 90           # old OMRON readings → Garmin
   ```
   For older Garmin history in InfluxDB, see garmin-grafana's bulk import
   (`MANUAL_START_DATE`) in its README.

## 2. The brief

n8n workflow **Health Brief**: Schedule 07:00 (Europe/Rome) → *Query InfluxDB*
(six InfluxQL statements in one request) → *Rides Yesterday* and *Fitness Today*
(intervals.icu) → *Compute Health Summary* → *Write Coach Note* (*Coach Model*, Venice)
→ *Format For Telegram* → Telegram, same chat as the Daily Briefing. On failure
the *Error Alert* workflow sends a message.

Flags (in *Compute Health Summary*):

| Flag | Rule |
| --- | --- |
| Home blood pressure | 7-day average ≥ 135/85 with at least 3 readings (ESH threshold for home readings); otherwise a single fresh reading ≥ 135 |
| Low HRV | last night < 85 % of the 28-day mean; trend down if the 7-day mean < 95 % of the 28-day mean |
| Resting HR | more than 5 above the 28-day mean |
| Short sleep | under 6 h |
| Load | Garmin acute:chronic ratio > 1.3 or < 0.8; intervals.icu form < −30 |
| Easy day | two or more of: BP, HRV, resting HR, sleep |
| Broken sync | no Garmin sleep data for 36 h, no BP reading for 7 days, a source that did not answer |

If the model fails or is rate-limited, the numbers and flags still go out. The
brief is informational, not medical advice, and says so.

## 3. Troubleshooting

| Symptom | Look at |
| --- | --- |
| "No new Garmin sleep data" | `journalctl -u podman-garmin-fetch`. Tokens rejected → `sudo health-hub-login` |
| A ride is not in Garmin | `journalctl -u health-hub-td-bridge`; `sudo health-hub-bridge --dry-run` lists what it would copy, with each activity's source |
| "No blood pressure reading" | `journalctl -u health-hub-omramin`; `sudo health-hub-omramin --days 7` |
| "Could not read InfluxDB" in the brief | `systemctl status influxdb health-hub-influx-init`; the n8n container needs `host.containers.internal` |
| Grafana panels empty | Garmin has no data of that kind yet (e.g. BP before the first OMRON sync) |

The timers: `systemctl list-timers 'health-hub-*'`.
