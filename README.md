# The Isle Evrima Server

Unofficial Docker container to host a **The Isle (Evrima)** dedicated server (Steam App `412680`). It bundles and automatically updates both **IslePilot** (`libisleplugin.so`) and **TheIsleProxPlugin** (`TheIsleProxPlugin.so`) on every start, stores both plugins and their JSON configs under `TheIsle/Binaries/Linux`, loads them via `LD_PRELOAD` directly on `TheIsleServer-Linux-Shipping` with logging (`-log -LOCALLOGTIMES`) always enabled, and merges environment variables into the plugin JSON configs without wiping existing manual edits.

> \[!NOTE\]
> The container runs as the non-root `steam` user (UID/GID `1000:1000`).

## How to use

1. Create host directories for the server files and SteamCMD data (e.g. `/home/example/theisle/server` and `/home/example/theisle/data`).

2. Set ownership to UID/GID `1000:1000`:

   ```bash
   chown -R 1000:1000 /home/example/theisle/server /home/example/theisle/data
   ```

3. Create a `docker-compose.yml` file:

   ```yaml
   services:
     server:
       image: spirit1998hd/the-isle-evrima-server:latest
       container_name: the-isle-evrima-server
       restart: unless-stopped
       stop_grace_period: 45s
       ports:
         - "7777:7777/tcp"
         - "7777:7777/udp"
         - "7778:7778/udp"
         - "10000:10000/tcp"
       environment:
         TZ: "UTC"
         SERVER_PORT: "7777"
         ISLEPILOT_API_KEY: "your-islepilot-api-key"
         ISLEPROX_SERVER_HASH: "your-voice-server-hash"
       volumes:
         - type: bind
           source: /home/example/theisle/server
           target: /home/steam/server
         - type: bind
           source: /home/example/theisle/data
           target: /home/steam/data
   ```

4. Replace the placeholder values and mount paths, then start the stack (`docker compose up -d`). On the first run, SteamCMD keeps its cache/metadata in `/home/steam/data`, installs the dedicated server into `/home/steam/server`, and creates `.installed`.

> \[!IMPORTANT\]
> Adjust the exposed ports if needed to match the values configured in your `Game.ini`.

> \[!IMPORTANT\]
> `ISLEPROX_SERVER_HASH` defaults to `CHANGE_ME`; while set to `CHANGE_ME`, the proximity voice plugin stays disconnected on purpose.

> \[!TIP\]
> Existing `TheIsle/Binaries/Linux/islepilot-config.json` and `TheIsle/Binaries/Linux/settings.json` files are merged via `jq` (`merge_json_config`): only non-empty environment variables overwrite their corresponding keys, preserving manual edits and unknown fields.

## Environment variables

### Server & SteamCMD

| Variable | Description | Default |
| :--- | :--- | :--- |
| `TZ` | Container timezone | `UTC` |
| `STEAM_BRANCH` | SteamCMD beta branch for App `412680` | `evrima` |
| `UPDATE_ON_START` | Run SteamCMD `app_update` on every container start (`true`/`false`) | `true` |
| `SERVER_PORT` | Unreal `-Port=` argument passed to `TheIsleServer-Linux-Shipping` | `7777` |
| `SERVER_STOP_GRACE_SECONDS` | Grace timeout in seconds in `entrypoint.sh` before sending `SIGKILL` | `30` |
| `SERVER_EXTRA_ARGS` | Additional CLI flags appended to the server launch command | `""` |
| `EOS_CLIENT_ID` | Epic Online Services `DedicatedServerClientId` INI override (fallback in `entrypoint.sh`) | `xyza7891gk5PRo3J7G9puCJGFJjmEguW` |
| `EOS_CLIENT_SECRET` | Epic Online Services `DedicatedServerClientSecret` INI override (fallback in `entrypoint.sh`) | `pKWl6t5i9NJK8gTpVlAxzENZ65P8hYzodV8Dqe5Rlc8` |

### IslePilot Plugin (`TheIsle/Binaries/Linux/islepilot-config.json`)

| Variable | Description | Default |
| :--- | :--- | :--- |
| `ISLEPILOT_API_KEY` | IslePilot API key (`apiKey`) | `""` |
| `ISLEPILOT_BACKEND_URL` | IslePilot backend URL (`backendUrl`) | `https://islepilot.eu` |
| `ISLEPILOT_HEARTBEAT_INTERVAL_SECONDS` | Heartbeat interval in seconds (`heartbeatIntervalSeconds`) | `10` |
| `ISLEPILOT_UNREAL_LOG_PATH` | Optional Unreal log path (`unrealLogPath`) | `""` |

### TheIsleProxPlugin (`TheIsle/Binaries/Linux/settings.json`)

| Variable | Description | Default |
| :--- | :--- | :--- |
| `ISLEPROX_CHANNEL_NAME` | Voice channel name (`channel_name`) | `Proximity Chat` |
| `ISLEPROX_CHANNEL_PASSWORD` | Optional channel password (`channel_password`) | `""` |
| `ISLEPROX_SERVER_HASH` | Voice server license hash (`server_hash`) | `CHANGE_ME` |
| `ISLEPROX_RANGE_NORMAL` | Normal speaking range in meters (`range_normal`) | `40` |
| `ISLEPROX_RANGE_WHISPER` | Whisper range in meters (`range_whisper`) | `20` |
| `ISLEPROX_RANGE_SHOUTING` | Shouting range in meters (`range_shouting`) | `60` |

## Ports

The `Dockerfile` does not hardcode `EXPOSE` so port mappings stay flexible via `-p` / `ports`. Adjust these mappings to match the ports configured in your `Game.ini`.

| Port | Protocol | Description |
| :--- | :--- | :--- |
| `7777` | UDP/TCP | Default game server port (adjust with `SERVER_PORT` and `Game.ini`) |
| `7778` | UDP | Secondary game/query port (adjust to match `Game.ini`) |
| `10000` | TCP | RCON port (adjust to match `Game.ini`) |
