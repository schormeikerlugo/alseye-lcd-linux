#!/usr/bin/env python3
"""
alseye-lcd-daemon: muestra la temperatura del CPU en la pantalla LCD
de coolers ALSEYE con display de temperatura (HID USB 5131:2007).

Protocolo (ingenieria inversa del software oficial ALSEYE BEM GEN1):
    Reporte HID de salida (65 bytes):
        byte[0] = 0x00   report id
        byte[1] = 0x40   comando
        byte[2] = temperatura del CPU en grados Celsius (entero)
        byte[3..64] = 0x00

Compatible con Arch, Ubuntu, Fedora y derivados. Sin dependencias externas
(usa solo la libreria estandar y hidraw via os.write).

Configuracion opcional en /etc/alseye-lcd.conf (formato clave=valor):
    interval=2.0        # segundos entre actualizaciones
    sensor=auto         # auto | ruta a un tempN_input de hwmon
"""
import glob
import os
import sys
import time

VID_PID = "5131:2007"
CMD = 0x40
REPORT_LEN = 64
CONF_PATH = "/etc/alseye-lcd.conf"

DEFAULTS = {
    "interval": 1.0,
    "sensor": "auto",
}


def log(msg):
    print(f"[alseye-lcd] {msg}", flush=True)


def load_config():
    cfg = dict(DEFAULTS)
    try:
        with open(CONF_PATH) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                cfg[k.strip()] = v.strip()
    except FileNotFoundError:
        pass
    try:
        cfg["interval"] = float(cfg["interval"])
    except (ValueError, TypeError):
        cfg["interval"] = DEFAULTS["interval"]
    return cfg


def find_lcd():
    """Devuelve la ruta /dev/hidrawN del LCD ALSEYE, o None."""
    for path in sorted(glob.glob("/sys/class/hidraw/hidraw*")):
        node = "/dev/" + os.path.basename(path)
        try:
            uevent = open(os.path.join(path, "device", "uevent")).read()
        except OSError:
            continue
        if VID_PID in uevent:
            return node
    return None


def find_cpu_temp_input():
    """
    Localiza el sensor de temperatura del CPU en hwmon.
    Prioridad: AMD (k10temp/Tctl, zenpower), Intel (coretemp/Package),
    luego cualquier sensor de CPU disponible. Devuelve ruta a tempN_input.
    """
    candidates = []
    for hw in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        try:
            name = open(os.path.join(hw, "name")).read().strip()
        except OSError:
            continue

        labels = glob.glob(os.path.join(hw, "temp*_label"))
        for label_file in labels:
            try:
                label = open(label_file).read().strip()
            except OSError:
                continue
            inp = label_file.replace("_label", "_input")
            if not os.path.exists(inp):
                continue
            score = 0
            if name == "k10temp" and label == "Tctl":
                score = 100
            elif name == "k10temp" and label.startswith("Tccd"):
                score = 90
            elif name in ("zenpower",) and "Tdie" in label:
                score = 95
            elif name == "coretemp" and "Package" in label:
                score = 95
            elif name == "coretemp":
                score = 80
            elif name in ("k10temp", "zenpower"):
                score = 70
            if score:
                candidates.append((score, inp, name, label))

        # hwmon de CPU sin labels (algunos coretemp/k10temp)
        inp1 = os.path.join(hw, "temp1_input")
        if not labels and os.path.exists(inp1) and name in (
            "k10temp", "coretemp", "zenpower"
        ):
            candidates.append((60, inp1, name, "temp1"))

    if not candidates:
        return None
    candidates.sort(reverse=True)
    best = candidates[0]
    log(f"Sensor CPU: {best[1]} ({best[2]}/{best[3]})")
    return best[1]


def read_temp_c(temp_input):
    milli = int(open(temp_input).read().strip())
    return int(round(milli / 1000.0))


def send_temp(fd, temp_c):
    temp_c = max(0, min(255, int(temp_c)))
    data = bytearray(REPORT_LEN)
    data[0] = CMD
    data[1] = temp_c
    os.write(fd, bytes([0x00]) + bytes(data))


def wait_for_lcd(retries=24, delay=5):
    node = find_lcd()
    if node:
        return node
    log("LCD no encontrado; esperando a que aparezca...")
    for _ in range(retries):
        time.sleep(delay)
        node = find_lcd()
        if node:
            return node
    return None


def main():
    cfg = load_config()

    node = wait_for_lcd()
    if not node:
        log("ERROR: LCD 5131:2007 no disponible. Saliendo.")
        sys.exit(1)
    log(f"LCD encontrado en {node}")

    if cfg["sensor"] != "auto" and os.path.exists(cfg["sensor"]):
        temp_input = cfg["sensor"]
        log(f"Sensor CPU (config): {temp_input}")
    else:
        temp_input = find_cpu_temp_input()
    if not temp_input:
        log("ERROR: no encuentro sensor de temperatura de CPU en hwmon. Saliendo.")
        sys.exit(1)

    try:
        fd = os.open(node, os.O_RDWR)
    except OSError as e:
        log(f"ERROR abriendo {node}: {e}")
        sys.exit(1)

    interval = cfg["interval"]
    last = -1
    try:
        while True:
            try:
                t = read_temp_c(temp_input)
            except OSError:
                t = last if last >= 0 else 0
            try:
                send_temp(fd, t)
            except OSError as e:
                log(f"write fallo ({e}); reabriendo device...")
                try:
                    os.close(fd)
                except OSError:
                    pass
                node = wait_for_lcd()
                if not node:
                    log("ERROR: LCD desconectado permanentemente. Saliendo.")
                    sys.exit(1)
                fd = os.open(node, os.O_RDWR)
                continue
            if t != last:
                log(f"CPU = {t}C")
                last = t
            time.sleep(interval)
    except KeyboardInterrupt:
        pass
    finally:
        try:
            os.close(fd)
        except OSError:
            pass


if __name__ == "__main__":
    main()
