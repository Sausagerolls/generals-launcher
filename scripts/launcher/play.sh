#!/bin/bash
# Main program of an installed game app: sets up the bundled libraries and starts the engine.
# Everything the game needs, the player's files included, is inside the app.
set -eu
CONTENTS="$(cd "$(dirname "$0")/.." && pwd)"
RESOURCES="${CONTENTS}/Resources"
DATA="${RESOURCES}/GameData"

if [[ -x "${CONTENTS}/MacOS/GeneralsXZH" ]]; then
    BINARY="${CONTENTS}/MacOS/GeneralsXZH"; NAME="Zero Hour"
    export CNC_GENERALS_ZH_PATH="${DATA}" CNC_GENERALS_PATH="${DATA}/ZH_Generals"
else
    BINARY="${CONTENTS}/MacOS/GeneralsX"; NAME="Generals"
    export CNC_GENERALS_PATH="${DATA}"
fi
if [[ ! -d "${DATA}" ]]; then
    /usr/bin/osascript -e 'display alert "Game files needed" message "Install this game with Generals Launcher. It adds your own game files to the app." buttons {"OK"}' >/dev/null
    exit 1
fi

# Nothing may be written inside the app: it would break its signature.
CACHE="${HOME}/Library/Caches/Generals Launcher/${NAME}"
LOGS="${HOME}/Library/Logs/Generals Launcher"
mkdir -p "${CACHE}" "${LOGS}"
export DXVK_STATE_CACHE_PATH="${CACHE}" DXVK_LOG_PATH="${LOGS}"

export DYLD_LIBRARY_PATH="${RESOURCES}/lib"
if [[ -f "${RESOURCES}/lib/libsage_patch.dylib" && "${SAGE_PATCH_DISABLED:-0}" != "1" ]]; then
    export DYLD_INSERT_LIBRARIES="${RESOURCES}/lib/libsage_patch.dylib"
fi
export DXVK_WSI_DRIVER="SDL3"
export DXVK_HUD="${DXVK_HUD:-0}"
export DXVK_CONFIG_FILE="${RESOURCES}/dxvk.conf"
export VK_ICD_FILENAMES="${RESOURCES}/MoltenVK_icd.json"
export VK_DRIVER_FILES="${VK_ICD_FILENAMES}"
export XDG_CACHE_HOME="${CACHE}"
export FONTCONFIG_FILE="${RESOURCES}/fontconfig/fonts.conf"
export FONTCONFIG_PATH="${RESOURCES}/fontconfig"

cd "${DATA}"
exec "${BINARY}" "$@" > "${LOGS}/${NAME}.log" 2>&1
