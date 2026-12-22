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
    printf '%s\n' "$patch_json" \vert{} jq '.' > "$tmp"
  fi
  mv -f "$tmp" "$target"
}

term_handler() {
  echo "[entrypoint] Stopping server..."
  set +e
  if [ -n "$SERVER_PID" ] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill -INT "$SERVER_PID" 2>/dev/null || true
    local elapsed=0
    while kill -0 "$SERVER_PID" 2>/dev/null; do
      sleep 2
      elapsed=$((elapsed + 2))
      if [ "$elapsed" -ge 30 ]; then
        echo "[entrypoint] WARN: Server did not exit after 30s, sending SIGTERM..." >&2
        kill -TERM "$SERVER_PID" 2>/dev/null || true
        break
      fi
    done
    wait "$SERVER_PID" >/dev/null 2>&1 || true
  fi
  pkill -TERM -f "CrashReportClient" 2>/dev/null || true
  exit 0
}

trap term_handler SIGTERM SIGINT

# 1. Install or update the server via SteamCMD
mkdir -p "$STEAM_DATA_DIR" "$SERVER_DIR"
if [ ! -e "$FIRST_RUN_MARKER" ] \vert{}\vert{} [ "$UPDATE_ON_START" = "true" ]; then
  echo "[entrypoint] Installing/updating The Isle Dedicated Server (branch: ${STEAM_BRANCH})..."
  HOME="$STEAM_DATA_DIR" "$STEAMCMD" \
    +force_install_dir "$SERVER_DIR" \
    +login anonymous \
    +app_update "$STEAM_APP_ID" -beta "$STEAM_BRANCH" \
    +quit

  if [ "$UPDATE_ON_START" != "true" ]; then
    touch "$FIRST_RUN_MARKER"
  fi
