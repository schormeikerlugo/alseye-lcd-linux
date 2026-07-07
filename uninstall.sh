#!/usr/bin/env bash
#
# Desinstalador de alseye-lcd.
# Uso:  sudo ./uninstall.sh  [--purge]
#   --purge  elimina tambien el archivo de configuracion /etc/alseye-lcd.conf
#
set -euo pipefail

INSTALL_DIR="/opt/alseye-lcd"
UDEV_RULE="/etc/udev/rules.d/99-alseye-lcd.rules"
SERVICE_FILE="/etc/systemd/system/alseye-lcd.service"
CONF_FILE="/etc/alseye-lcd.conf"

msg() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }

if [[ $EUID -ne 0 ]]; then
    echo "Ejecuta como root: sudo ./uninstall.sh" >&2
    exit 1
fi

PURGE=0
[[ "${1:-}" == "--purge" ]] && PURGE=1

msg "Deteniendo y deshabilitando el servicio"
systemctl disable --now alseye-lcd.service 2>/dev/null || true

msg "Eliminando archivos"
rm -f "$SERVICE_FILE"
rm -f "$UDEV_RULE"
rm -rf "$INSTALL_DIR"

if [[ $PURGE -eq 1 ]]; then
    rm -f "$CONF_FILE"
    msg "Config eliminada ($CONF_FILE)"
else
    [[ -f "$CONF_FILE" ]] && msg "Config conservada ($CONF_FILE). Usa --purge para borrarla."
fi

msg "Recargando systemd y udev"
systemctl daemon-reload
udevadm control --reload-rules || true

msg "Desinstalacion completa."
