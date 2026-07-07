# alseye-lcd — Pantalla de temperatura para ALSEYE MAX M120D-PLUS II en Linux

Hace funcionar la **pantalla LCD del cooler ALSEYE MAX M120D-PLUS II** en Linux,
mostrando la temperatura del CPU en tiempo real, **sin el software oficial de Windows**
(que no es compatible con Linux).

El módulo de la pantalla es un dispositivo HID USB `5131:2007`. El protocolo fue
obtenido por ingeniería inversa del software oficial ALSEYE BEM GEN1, ya que este
cooler no está soportado por `liquidctl` ni por otras herramientas existentes.

> Debería funcionar también con otros coolers ALSEYE que usen el mismo módulo de
> display de temperatura (`5131:2007`), como los de la serie soportada por BEM GEN1
> (Q120SPLUS, Q360PLUS, i360, M360PLUS, M240PLUS, etc.).

## Qué hace

Un pequeño daemon lee la temperatura del CPU desde `hwmon` (soporta AMD y Intel) y
la envía cada 2 segundos a la pantalla del cooler mediante su interfaz HID. Se instala
como servicio `systemd` que arranca automáticamente con el sistema.

- Sin dependencias externas (solo Python 3 de la librería estándar).
- Reconexión automática si el dispositivo se desconecta.
- Detección automática del sensor de CPU.

## Compatibilidad

- **Distros:** Arch, Ubuntu/Debian, Fedora y derivados (requiere `systemd`).
- **CPU:** AMD (`k10temp`/`zenpower`) e Intel (`coretemp`).
- **Hardware:** coolers ALSEYE con pantalla de temperatura HID `5131:2007`.

> Nota: la pantalla del M120D-PLUS II solo muestra la temperatura (2 dígitos + °C).
> No admite GPU/RPM porque el display físico no tiene esos campos.

## Instalación

```bash
sudo ./install.sh
```

El instalador:
1. Copia el daemon a `/opt/alseye-lcd/`.
2. Instala una regla udev para dar acceso al dispositivo.
3. Instala y activa el servicio `alseye-lcd.service`.
4. Añade tu usuario a un grupo con acceso al dispositivo.

Tras instalar, la pantalla debería mostrar la temperatura de inmediato.

## Uso

```bash
sudo systemctl status alseye-lcd     # ver estado
sudo systemctl restart alseye-lcd    # reiniciar
sudo journalctl -u alseye-lcd -f     # ver temperatura en vivo
```

## Configuración

Edita `/etc/alseye-lcd.conf` y reinicia el servicio:

```ini
interval=2.0     # segundos entre actualizaciones
sensor=auto      # auto, o una ruta a /sys/class/hwmon/hwmonN/tempN_input
```

```bash
sudo systemctl restart alseye-lcd
```

## Desinstalación

```bash
sudo ./uninstall.sh            # conserva la config
sudo ./uninstall.sh --purge    # elimina también la config
```

## Solución de problemas

- **La pantalla no cambia:** confirma que el cooler está conectado por USB interno y
  que aparece como `5131:2007`:
  ```bash
  lsusb | grep 5131:2007
  ```
- **El servicio no arranca:** revisa los logs:
  ```bash
  sudo journalctl -u alseye-lcd -n 30
  ```
- **Sin acceso al dispositivo:** cierra sesión y vuelve a entrar (para aplicar el
  grupo nuevo), o reinicia.

## Cómo funciona (protocolo)

Obtenido por ingeniería inversa del software oficial ALSEYE BEM GEN1. El módulo es un
HID vendor-defined (`usage page 0xFF00`) con reportes de 64 bytes. Para mostrar la
temperatura se envía un reporte de salida:

```
byte[0] = 0x00   report id
byte[1] = 0x40   comando
byte[2] = temperatura del CPU en °C (entero)
byte[3..64] = 0x00
```

### Detalles del dispositivo

- **VID:PID:** `5131:2007`
- **Interfaz:** HID, usage page `0xFF00` (vendor-defined)
- **Endpoints:** IN/OUT interrupt, 64 bytes
- **Nodo en Linux:** `/dev/hidrawN`

### Cómo se obtuvo el protocolo

1. Se descargó y descomprimió el instalador oficial (Inno Setup) con `innoextract`.
2. Se analizó el binario `ALSEYE BEM.exe` (MFC/C++), identificando el uso de
   `hidapi` (`hid_open`, `hid_write`) y las constantes `VID=0x5131`, `PID=0x2007`
   en el desensamblado.
3. Se ejecutó el software oficial bajo **Wine** con acceso al `hidraw` (vía regla
   udev) y se capturaron las escrituras al dispositivo con `strace`, revelando el
   paquete `00 40 <temp> 00...`.
4. Se validó el offset de la temperatura enviando valores de prueba y observando la
   pantalla física.

> La pantalla del M120D-PLUS II solo muestra la temperatura (2 dígitos + °C). No
> admite GPU/RPM porque el display físico no tiene esos campos, aunque el protocolo
> del software oficial (genérico para toda la línea) sí contempla más sensores.

## Licencia

MIT. Sin garantía. El nombre ALSEYE pertenece a sus respectivos dueños; este
proyecto no está afiliado ni respaldado por ALSEYE.
