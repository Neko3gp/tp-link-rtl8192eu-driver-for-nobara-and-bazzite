#!/usr/bin/env bash
#
# Compila e instala el driver RTL8192EU (antena TP-Link ID 2357:0126) en
# Bazzite / Kinoite (sistema inmutable basado en OSTree).
#
# IMPORTANTE - diferencia clave con Nobara/Fedora normal:
#   /usr es de solo lectura en este sistema, así que NO usamos DKMS "clásico".
#   En vez de eso: compilamos el módulo directo y lo guardamos en /etc (que sí
#   es escribible y persiste entre actualizaciones), y lo cargamos con un
#   servicio de systemd en cada arranque.
#
# LIMITACIÓN A AGUANTAR: si actualizas el sistema (ujust update) y cambia la
# versión del kernel, el módulo ya compilado no va a cargar (los módulos son
# específicos de cada versión exacta de kernel). Cuando eso pase, solo vuelve
# a correr este mismo script una vez (no hace falta repetir todo lo demás) y
# reinicia.
#
# USO:
#   1. Antes de correr esto por primera vez, instala las herramientas de
#      compilación (una sola vez, persiste entre actualizaciones):
#         sudo rpm-ostree install gcc make kernel-devel kernel-devel-matched kernel-headers
#         sudo systemctl reboot
#   2. Copia esta carpeta a tu home y entra en ella:
#         cd ~/rtl8192eu-linux
#   3. Corre:
#         sudo ./build_and_install_bazzite.sh
#
set -euo pipefail

MODULE_NAME="8192eu"
KVER="$(uname -r)"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="/etc/modules-extra"
SERVICE_FILE="/etc/systemd/system/rtl8192eu-load.service"

if [[ $EUID -ne 0 ]]; then
  echo "Ejecuta con sudo: sudo ./build_and_install_bazzite.sh"
  exit 1
fi

echo "==> Kernel actual: ${KVER}"

echo "==> Verificando herramientas de compilación..."
MISSING=""
for tool in gcc make; do
  command -v "$tool" &>/dev/null || MISSING="${MISSING} ${tool}"
done
if [[ -n "$MISSING" ]]; then
  echo "ERROR: falta:${MISSING}"
  echo "Instálalo con:"
  echo "  sudo rpm-ostree install gcc make kernel-devel kernel-devel-matched kernel-headers"
  echo "  sudo systemctl reboot"
  exit 1
fi

if [[ ! -d "/lib/modules/${KVER}/build" ]]; then
  echo "ERROR: no se encontraron los headers del kernel para ${KVER}."
  echo "Instálalos con:"
  echo "  sudo rpm-ostree install kernel-devel kernel-devel-matched kernel-headers"
  echo "  sudo systemctl reboot"
  echo "(Deben quedar EXACTAMENTE en la misma versión que 'uname -r': ${KVER})"
  exit 1
fi
echo "    OK: headers del kernel encontrados."

echo "==> Compilando el módulo (esto puede tardar 1-3 minutos)..."
cd "${SRC_DIR}"
make clean >/dev/null 2>&1 || true
make -j"$(nproc)"

if [[ ! -f "${SRC_DIR}/${MODULE_NAME}.ko" ]]; then
  echo "ERROR: no se generó ${MODULE_NAME}.ko. Revisa el log de compilación arriba."
  exit 1
fi
echo "    OK: ${MODULE_NAME}.ko compilado."

echo "==> Instalando el módulo en ${INSTALL_DIR} (persistente, sobrevive updates)..."
mkdir -p "${INSTALL_DIR}"
cp -f "${SRC_DIR}/${MODULE_NAME}.ko" "${INSTALL_DIR}/${MODULE_NAME}-${KVER}.ko"
ln -sf "${INSTALL_DIR}/${MODULE_NAME}-${KVER}.ko" "${INSTALL_DIR}/${MODULE_NAME}.ko"

echo "==> Ajustando el contexto de SELinux para que el módulo pueda cargarse..."
if command -v semanage &>/dev/null; then
  semanage fcontext -a -t modules_object_t '/etc/modules-extra(/.*)?' 2>/dev/null || true
fi
if command -v restorecon &>/dev/null; then
  restorecon -Rv "${INSTALL_DIR}" || true
elif command -v chcon &>/dev/null; then
  chcon -t modules_object_t "${INSTALL_DIR}/${MODULE_NAME}.ko" || true
  chcon -t modules_object_t "${INSTALL_DIR}/${MODULE_NAME}-${KVER}.ko" || true
fi

echo "==> Bloqueando el driver nativo conflictivo rtl8xxxu..."
mkdir -p /etc/modprobe.d
cat > /etc/modprobe.d/blacklist-rtl8xxxu.conf << 'EOF'
blacklist rtl8xxxu
EOF

echo "==> Creando servicio systemd para cargar el módulo en cada arranque..."
cat > "${SERVICE_FILE}" << EOF
[Unit]
Description=Cargar driver TP-Link RTL8192EU (${MODULE_NAME})
After=local-fs.target
DefaultDependencies=no
Before=network-pre.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStartPre=-/usr/sbin/modprobe cfg80211
ExecStartPre=-/usr/sbin/rmmod rtl8xxxu
ExecStart=/usr/sbin/insmod ${INSTALL_DIR}/${MODULE_NAME}.ko rtw_power_mgnt=0 rtw_enusbss=0
ExecStop=/usr/sbin/rmmod ${MODULE_NAME}

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable rtl8192eu-load.service

echo "==> Cargando el módulo ahora mismo (sin esperar el reinicio)..."
modprobe cfg80211 || true
rmmod rtl8xxxu 2>/dev/null || true
if insmod "${INSTALL_DIR}/${MODULE_NAME}.ko" rtw_power_mgnt=0 rtw_enusbss=0 2>/tmp/insmod_err.log; then
  echo ""
  echo "======================================================================"
  echo " ¡Listo! Módulo cargado correctamente."
  echo " Verifica con:"
  echo "   lsmod | grep ${MODULE_NAME}"
  echo "   nmcli device wifi list"
  echo "======================================================================"
else
  echo ""
  echo "El módulo se instaló pero no cargó ahora mismo. Detalle del error:"
  cat /tmp/insmod_err.log
  echo ""
  echo "Prueba reiniciar el equipo; el servicio systemd lo cargará automáticamente:"
  echo "  sudo systemctl reboot"
fi
