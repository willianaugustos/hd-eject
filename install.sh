#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

APP_NAME="HDEject"
INSTALL_PATH="/Applications/${APP_NAME}.app"
LAUNCH_AGENTS_DIR="${HOME}/Library/LaunchAgents"
PLIST_LABEL="local.willian.HDEject"
PLIST_PATH="${LAUNCH_AGENTS_DIR}/${PLIST_LABEL}.plist"
USER_UID="$(id -u)"

echo "==> 1. Compilando ${APP_NAME}..."
./build.sh

echo "==> 2. Encerrando instância anterior (se houver)..."
launchctl bootout "gui/${USER_UID}" "${PLIST_PATH}" 2>/dev/null || true
pkill -x "${APP_NAME}" 2>/dev/null || true

echo "==> 3. Instalando em ${INSTALL_PATH}..."
if [[ -w "/Applications" ]]; then
    rm -rf "${INSTALL_PATH}"
    cp -R "dist/${APP_NAME}.app" "${INSTALL_PATH}"
else
    echo "    Permissão de administrador necessária para gravar em /Applications."
    sudo rm -rf "${INSTALL_PATH}"
    sudo cp -R "dist/${APP_NAME}.app" "${INSTALL_PATH}"
fi

echo "==> 4. Aplicando assinatura local (ad-hoc) e removendo quarentena..."
xattr -dr com.apple.quarantine "${INSTALL_PATH}" 2>/dev/null || true
codesign --force --deep --sign - "${INSTALL_PATH}" >/dev/null 2>&1 || true

echo "==> 5. Configurando inicialização automática com o sistema (LaunchAgent)..."
mkdir -p "${LAUNCH_AGENTS_DIR}"
cat > "${PLIST_PATH}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${PLIST_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/usr/bin/open</string>
        <string>-a</string>
        <string>${INSTALL_PATH}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
</dict>
</plist>
EOF

echo "==> 6. Iniciando ${APP_NAME} via LaunchAgent..."
launchctl bootstrap "gui/${USER_UID}" "${PLIST_PATH}"

echo "==> 7. Verificando permissões e utilitários do sistema..."
for tool in /usr/sbin/lsof /usr/sbin/diskutil /bin/launchctl; do
    if [[ ! -x "${tool}" ]]; then
        echo "    [AVISO] Utilitário não encontrado ou sem permissão: ${tool}"
    fi
done

# Testa acesso básico a /Volumes para disparar prompt de permissão se necessário
ls /Volumes >/dev/null 2>&1 || true

echo ""
echo "Instalação concluída!"
echo " - App: ${INSTALL_PATH}"
echo " - Auto-início: ${PLIST_PATH}"
echo ""
echo "Sobre permissões no macOS:"
echo " - Na primeira ejeção, o macOS pode pedir acesso a 'Volumes Removíveis' -> clique em Permitir."
echo " - O app NÃO precisa de sudo nem de Acesso Total ao Disco para uso normal."

if [[ -t 0 ]]; then
    echo ""
    read -r -p "Deseja abrir Ajustes de Privacidade e Segurança agora? [s/N] " open_prefs
    if [[ "${open_prefs}" =~ ^[SsYy]$ ]]; then
        open "x-apple.systempreferences:com.apple.preference.security?Privacy_RemovableVolumes" || \
        open "x-apple.systempreferences:com.apple.preference.security"
    fi
fi
