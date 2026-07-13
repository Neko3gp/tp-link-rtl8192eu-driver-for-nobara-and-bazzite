# TP-Link RTL8192EU (USB ID 2357:0126) en Nobara y Bazzite/Kinoite

Guía y scripts para hacer funcionar el adaptador WiFi USB **TP-Link 802.11n**
(chip **Realtek RTL8192EU**, USB ID `2357:0126`) en distros basadas en Fedora,
específicamente probado en:

- **Nobara Linux 43** (Fedora tradicional, con `dnf`/`rpm`)
- **Bazzite / Kinoite 44** (Fedora Atomic/OSTree, sistema **inmutable**)

## El problema

El kernel moderno de Linux trae un driver nativo para este chip (`rtl8xxxu`),
pero con el RTL8192EU específicamente **funciona mal**: desconexiones
intermitentes, o el LED del adaptador ni siquiera enciende de forma estable.
La solución confiable es usar el driver dedicado del proyecto
[clnhub/rtl8192eu-linux](https://github.com/clnhub/rtl8192eu-linux) en vez
del genérico del kernel.

## Identifica tu adaptador

```bash
lsusb
```

Busca una línea con `ID 2357:0126` (fabricante TP-Link). Si tu ID es
distinto, este driver probablemente no aplica — busca el chip real de tu
adaptador antes de continuar.

## El problema con el Makefile original (ambos sistemas)

El Makefile del driver original arma las rutas de `#include` usando la
variable de kbuild `$(src)`, que en kernels recientes no siempre se resuelve
correctamente al compilar como módulo externo (fuera del árbol del kernel),
resultando en errores como:

```
core/rtw_security.c:17:10: error fatal: drv_types.h: No existe el fichero o el directorio
```

El parche en [`makefile-includepath-fix.patch`](./makefile-includepath-fix.patch)
agrega rutas absolutas de respaldo para que el compilador siempre encuentre
los headers, sin importar cómo se resuelva `$(src)`.

## Instalación

### Opción A — Nobara / Fedora / cualquier distro tradicional con DKMS

Ver [`nobara/LEEME_PRIMERO.txt`](./nobara/LEEME_PRIMERO.txt).

```bash
git clone https://github.com/clnhub/rtl8192eu-linux.git
cd rtl8192eu-linux
patch -p1 < ../makefile-includepath-fix.patch
cp ../nobara/install_offline.sh .
sudo ./install_offline.sh
```

Este método usa **DKMS**, así que el módulo se recompila solo si actualizas
el kernel.

### Opción B — Bazzite / Kinoite / cualquier distro atómica (OSTree/rpm-ostree)

Ver [`bazzite/LEEME_BAZZITE.txt`](./bazzite/LEEME_BAZZITE.txt).

En sistemas inmutables `/usr` es de solo lectura, así que DKMS clásico no
funciona de forma persistente. Este método:

- Compila el módulo directo contra el kernel exacto en uso.
- Lo guarda en `/etc/modules-extra/` (escribible y persistente en OSTree).
- Lo carga con un servicio de `systemd` en cada arranque.
- Bloquea `rtl8xxxu` para que no compita con el driver nuevo.

```bash
sudo rpm-ostree install gcc make kernel-devel kernel-devel-matched kernel-headers
sudo systemctl reboot
# --- después de reiniciar ---
git clone https://github.com/clnhub/rtl8192eu-linux.git
cd rtl8192eu-linux
patch -p1 < ../makefile-includepath-fix.patch
cp ../bazzite/build_and_install_bazzite.sh .
sudo ./build_and_install_bazzite.sh
```

**Limitación conocida:** al actualizar el sistema y cambiar de versión de
kernel, hay que volver a correr `build_and_install_bazzite.sh` una vez (el
módulo es específico de cada versión exacta de kernel, y en un sistema
atómico no hay forma limpia de automatizar esto sin empaquetar un akmod
completo dentro de una imagen personalizada).

## Créditos

- Driver base: [clnhub/rtl8192eu-linux](https://github.com/clnhub/rtl8192eu-linux)
  (a su vez basado en el driver vendor de Realtek/TP-Link).
- Parche de includes y scripts de instalación (Nobara/DKMS y
  Bazzite/systemd): esta guía.

## Licencia

Los scripts de este repositorio se publican bajo licencia MIT (ver
[`LICENSE`](./LICENSE)). El driver `rtl8192eu-linux` mantiene su propia
licencia (GPLv2), disponible en su repositorio original.
