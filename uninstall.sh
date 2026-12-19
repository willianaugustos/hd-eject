#!/usr/bin/env bash
set -euo pipefail

APP_NAME="HDEject"
INSTALL_PATH="/Applications/${APP_NAME}.app"
PLIST_PATH="${HOME}/Library/LaunchAgents/local.willian.HDEject.plist"
USER_UID="$(id -u)"

echo "==> Removendo LaunchAgent..."
launchctl bootout "gui/${USER_UID}" "${PLIST_PATH}" 2>/dev/null || true
rm -f "${PLIST_PATH}"

echo "==> Encerrando ${APP_NAME}..."
pkill -x "${APP_NAME}" 2>/dev/null || true

echo "==> Removendo ${INSTALL_PATH}..."
if [[ -e "${INSTALL_PATH}" ]]; then
    if [[ -w "/Applications" ]]; then
        rm -rf "${INSTALL_PATH}"
    else
        sudo rm -rf "${INSTALL_PATH}"
    fi
fi

echo "Desinstalação concluída."
