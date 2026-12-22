#!/usr/bin/env bash
set -euo pipefail

ulimit -c 0

STEAMCMD="/home/steam/steamcmd/steamcmd.sh"
STEAM_APP_ID="412680"
STEAM_DATA_DIR="/home/steam/data"
SERVER_DIR="/home/steam/server"
FIRST_RUN_MARKER="${SERVER_DIR}/.installed"

PLUGIN_DIR="${SERVER_DIR}/TheIsle/Binaries/Linux"
SHIPPING_BIN="${PLUGIN_DIR}/TheIsleServer-Linux-Shipping"

STEAM_BRANCH="${STEAM_BRANCH:-evrima}"
UPDATE_ON_START="${UPDATE_ON_START:-false}"
SERVER_PORT="${SERVER_PORT:-7777}"
SERVER_EXTRA_ARGS="${SERVER_EXTRA_ARGS:-}"

ISLEPILOT_SO="${PLUGIN_DIR}/libisleplugin.so"
ISLEPILOT_CFG="${PLUGIN_DIR}/islepilot-config.json"
ISLEPILOT_URL="https://islepilot.eu/cdn/plugin/libisleplugin.so"

ISLEPROX_SO="${PLUGIN_DIR}/TheIsleProxPlugin.so"
ISLEPROX_CFG="${PLUGIN_DIR}/settings.json"
ISLEPROX_URL="https://cdn.isle-voip.com/server/linux/TheIsleProxPlugin.so"

SERVER_PID=""
SHUTTING_DOWN=0

download_plugin() {
  local url="$1"
  local target="$2"
  local tmp="${target}.tmp.$$"
  echo "[entrypoint] Updating $(basename "$target")..."
  if curl -fsSL --retry 3 --retry-delay 2 -o "$tmp" "$url" && [ -s "$tmp" ]; then
    chmod 0755 "$tmp"
    mv -f "$tmp" "$target"
    echo "[entrypoint] Updated $(basename "$target")."
  else
    rm -f "$tmp"
    if [ -f "$target" ]; then
      echo "[entrypoint] WARN: Download failed for $(basename "$target"), keeping existing binary." >&2
    else
      echo "[entrypoint] ERROR: Download failed for $(basename "$target") and no fallback exists." >&2
      exit 1
    fi
  fi
}

merge_json_config() {
  local target="$1"
  local patch_json="$2"
  local tmp="${target}.tmp.$$"
  if [ "$patch_json" = "{}" ]; then
    return 0
  fi
  if [ -f "$target" ]; then
    jq -s '.[0] * .[1]' "$target" <(printf '%s\n' "$patch_json") > "$tmp"
  else
    printf '%s\n' "$patch_json" | jq '.' > "$tmp"
  fi
  mv -f "$tmp" "$target"
}

term_handler() {
  if [ "$SHUTTING_DOWN" -eq 1 ]; then
    return 0
  fi
  SHUTTING_DOWN=1
  trap '' SIGTERM SIGINT
  set +e
  echo "[entrypoint] Stopping server..."
  if [ -n "$SERVER_PID" ] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill -TERM "$SERVER_PID" 2>/dev/null || true
    local elapsed=0
    while kill -0 "$SERVER_PID" 2>/dev/null; do
      sleep 1
      elapsed=$((elapsed + 1))
      if [ "$elapsed" -ge 25 ]; then
        echo "[entrypoint] WARN: Server did not exit after 25s, sending SIGKILL..." >&2
        kill -KILL "$SERVER_PID" 2>/dev/null || true
        break
      fi
    done
    wait "$SERVER_PID" >/dev/null 2>&1 || true
  fi
  pkill -KILL -f "CrashReportClient" 2>/dev/null || true
  exit 0
}

trap term_handler SIGTERM SIGINT

# 1. Install or update the server via SteamCMD
mkdir -p "$STEAM_DATA_DIR" "$SERVER_DIR"
if [ ! -e "$FIRST_RUN_MARKER" ] || [ "$UPDATE_ON_START" = "true" ]; then
  echo "[entrypoint] Installing/updating The Isle Dedicated Server (branch: ${STEAM_BRANCH})..."
  HOME="$STEAM_DATA_DIR" "$STEAMCMD" \
    +force_install_dir "$SERVER_DIR" \
    +login anonymous \
    +app_update "$STEAM_APP_ID" -beta "$STEAM_BRANCH" \
    +quit
  if [ "$UPDATE_ON_START" != "true" ]; then
    touch "$FIRST_RUN_MARKER"
  fi
fi

# 2. Update both plugins on every start
mkdir -p "$PLUGIN_DIR"
download_plugin "$ISLEPILOT_URL" "$ISLEPILOT_SO"
download_plugin "$ISLEPROX_URL" "$ISLEPROX_SO"

# 3. Merge plugin configuration files only for non-empty environment variables
ISLEPILOT_PATCH=$(jq -c -n \
  --arg apiKey "${ISLEPILOT_API_KEY:-}" \
  --arg backendUrl "${ISLEPILOT_BACKEND_URL:-}" \
  --arg heartbeatIntervalSeconds "${ISLEPILOT_HEARTBEAT_INTERVAL_SECONDS:-}" \
  --arg unrealLogPath "${ISLEPILOT_UNREAL_LOG_PATH:-}" \
  '{}
   + (if $apiKey != "" then {apiKey: $apiKey} else {} end)
   + (if $backendUrl != "" then {backendUrl: $backendUrl} else {} end)
   + (if $heartbeatIntervalSeconds != "" then {heartbeatIntervalSeconds: ($heartbeatIntervalSeconds | tonumber)} else {} end)
   + (if $unrealLogPath != "" then {unrealLogPath: $unrealLogPath} else {} end)')

merge_json_config "$ISLEPILOT_CFG" "$ISLEPILOT_PATCH"

ISLEPROX_PATCH=$(jq -c -n \
  --arg channel_name "${ISLEPROX_CHANNEL_NAME:-}" \
  --arg channel_password "${ISLEPROX_CHANNEL_PASSWORD:-}" \
  --arg server_hash "${ISLEPROX_SERVER_HASH:-}" \
  --arg range_normal "${ISLEPROX_RANGE_NORMAL:-}" \
  --arg range_whisper "${ISLEPROX_RANGE_WHISPER:-}" \
  --arg range_shouting "${ISLEPROX_RANGE_SHOUTING:-}" \
  '{}
   + (if $channel_name != "" then {channel_name: $channel_name} else {} end)
   + (if $channel_password != "" then {channel_password: $channel_password} else {} end)
   + (if $server_hash != "" then {server_hash: $server_hash} else {} end)
   + (if $range_normal != "" then {range_normal: ($range_normal | tonumber)} else {} end)
   + (if $range_whisper != "" then {range_whisper: ($range_whisper | tonumber)} else {} end)
   + (if $range_shouting != "" then {range_shouting: ($range_shouting | tonumber)} else {} end)')

merge_json_config "$ISLEPROX_CFG" "$ISLEPROX_PATCH"

# 4. Launch the shipping binary directly with LD_PRELOAD and logging always enabled
if [ ! -x "$SHIPPING_BIN" ]; then
  if [ -f "$SHIPPING_BIN" ]; then
    chmod +x "$SHIPPING_BIN"
  else
    echo "[entrypoint] ERROR: $SHIPPING_BIN not found." >&2
    exit 1
  fi
fi

PRELOAD_LIST="${ISLEPILOT_SO}:${ISLEPROX_SO}"
if [ -n "${LD_PRELOAD:-}" ]; then
  export LD_PRELOAD="${LD_PRELOAD}:${PRELOAD_LIST}"
else
  export LD_PRELOAD="$PRELOAD_LIST"
fi

EXTRA_ARGS=()
if [ -n "$SERVER_EXTRA_ARGS" ]; then
  # shellcheck disable=SC2206
  EXTRA_ARGS=($SERVER_EXTRA_ARGS)
fi

cd "$SERVER_DIR"
echo "[entrypoint] Starting TheIsleServer-Linux-Shipping on port ${SERVER_PORT}..."
"$SHIPPING_BIN" TheIsle \
  "-Port=${SERVER_PORT}" \
  -log \
  -LOCALLOGTIMES \
  -nocrashreportclient \
  "-ini:Engine:[EpicOnlineServices]:DedicatedServerClientId=${EOS_CLIENT_ID}" \
  "-ini:Engine:[EpicOnlineServices]:DedicatedServerClientSecret=${EOS_CLIENT_SECRET}" \
  "${EXTRA_ARGS[@]}" &
SERVER_PID=$!

set +e
while kill -0 "$SERVER_PID" 2>/dev/null; do
  wait "$SERVER_PID" 2>/dev/null
  EXIT_CODE=$?
  if [ "$SHUTTING_DOWN" -eq 1 ]; then
    break
  fi
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    break
  fi
done
set -e
exit "${EXIT_CODE:-0}"
