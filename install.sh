#!/usr/bin/env bash
#
# Instalador de alseye-lcd: muestra la temperatura del CPU en la pantalla LCD
# de coolers ALSEYE (HID 5131:2007).
#
# Compatible con Arch, Ubuntu/Debian, Fedora y derivados.
# Uso:  sudo ./install.sh
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

INSTALL_DIR="/opt/alseye-lcd"
UDEV_RULE="/etc/udev/rules.d/99-alseye-lcd.rules"
SERVICE_FILE="/etc/systemd/system/alseye-lcd.service"
CONF_FILE="/etc/alseye-lcd.conf"

msg()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; }

# --- Requiere root ---
if [[ $EUID -ne 0 ]]; then
    err "Este instalador debe ejecutarse como root. Usa: sudo ./install.sh"
    exit 1
fi

# --- Detectar systemd ---
if ! command -v systemctl >/dev/null 2>&1; then
    err "systemd no encontrado. Este instalador requiere una distro con systemd."
    exit 1
fi

# --- Detectar Python 3 ---
if ! command -v python3 >/dev/null 2>&1; then
    err "python3 no encontrado. Instalalo primero:"
    err "  Arch:   sudo pacman -S python"
    err "  Ubuntu: sudo apt install python3"
    err "  Fedora: sudo dnf install python3"
    exit 1
fi

# --- Detectar distro (solo informativo) ---
DISTRO="desconocida"
if [[ -f /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    DISTRO="${ID:-desconocida}"
fi
msg "Distribucion detectada: ${DISTRO}"

# --- Elegir un grupo existente para el acceso al device ---
# Preferimos un grupo comun al que suele pertenecer el usuario de escritorio.
choose_group() {
    for g in plugdev wheel sudo users; do
        if getent group "$g" >/dev/null 2>&1; then
            echo "$g"
            return 0
        fi
    done
    # fallback: crear grupo dedicado
    if ! getent group alseye >/dev/null 2>&1; then
        groupadd alseye
    fi
    echo "alseye"
}
GROUP="$(choose_group)"
msg "Grupo de acceso al dispositivo: ${GROUP}"

# --- Anadir el usuario que invoco sudo al grupo (si aplica) ---
REAL_USER="${SUDO_USER:-}"
if [[ -n "$REAL_USER" && "$REAL_USER" != "root" ]]; then
    if ! id -nG "$REAL_USER" | tr ' ' '\n' | grep -qx "$GROUP"; then
        usermod -aG "$GROUP" "$REAL_USER"
        msg "Usuario '$REAL_USER' anadido al grupo '$GROUP' (aplica tras reiniciar sesion)."
    fi
fi

# --- Instalar el daemon ---
msg "Instalando daemon en ${INSTALL_DIR}"
install -d "$INSTALL_DIR"
install -m 0755 "$SCRIPT_DIR/src/alseye-lcd-daemon.py" "$INSTALL_DIR/alseye-lcd-daemon.py"

# --- Instalar configuracion (sin sobrescribir si ya existe) ---
if [[ -f "$CONF_FILE" ]]; then
    warn "Config existente conservada: $CONF_FILE"
else
    install -m 0644 "$SCRIPT_DIR/alseye-lcd.conf" "$CONF_FILE"
    msg "Config instalada en $CONF_FILE"
fi

# --- Instalar regla udev (sustituyendo el placeholder del grupo) ---
msg "Instalando regla udev en ${UDEV_RULE}"
sed "s/ALSEYE_GROUP/${GROUP}/g" "$SCRIPT_DIR/udev/99-alseye-lcd.rules" > "$UDEV_RULE"
chmod 0644 "$UDEV_RULE"

# --- Instalar servicio systemd ---
msg "Instalando servicio systemd en ${SERVICE_FILE}"
install -m 0644 "$SCRIPT_DIR/systemd/alseye-lcd.service" "$SERVICE_FILE"

# --- Aplicar reglas udev al dispositivo ya conectado ---
msg "Recargando reglas udev"
udevadm control --reload-rules
udevadm trigger --subsystem-match=hidraw || true
udevadm trigger --subsystem-match=usb || true

# --- Habilitar e iniciar el servicio ---
msg "Habilitando e iniciando el servicio"
systemctl daemon-reload
systemctl enable --now alseye-lcd.service

sleep 2
if systemctl is-active --quiet alseye-lcd.service; then
    msg "Servicio ACTIVO. La pantalla deberia mostrar la temperatura del CPU."
else
    warn "El servicio no esta activo. Revisa: sudo journalctl -u alseye-lcd -n 30"
    warn "Si el LCD no fue detectado, confirma que el cooler esta conectado por USB."
fi

echo
msg "Instalacion completa."
echo "  Estado:     sudo systemctl status alseye-lcd"
echo "  Logs:       sudo journalctl -u alseye-lcd -f"
echo "  Config:     sudo nano $CONF_FILE  (luego: sudo systemctl restart alseye-lcd)"
echo "  Desinstalar: sudo ./uninstall.sh"
