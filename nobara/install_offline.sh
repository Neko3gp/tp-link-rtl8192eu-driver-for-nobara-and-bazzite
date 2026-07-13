#!/usr/bin/env bash
#
# Instalador offline del driver RTL8192EU para TP-Link (ID USB 2357:0126)
# Pensado para Nobara Linux 43 (kernel 7.0.0-200.nobara.fc43.x86_64)
#
# Uso:
#   1. Copia toda esta carpeta (rtl8192eu-linux) al USB
#   2. En la Nobara, copia la carpeta del USB a, por ejemplo, ~/rtl8192eu-linux
#   3. cd ~/rtl8192eu-linux
#   4. sudo ./install_offline.sh
#
set -euo pipefail

PKG_NAME="rtl8192eu"
PKG_VERSION="1.0"
MODULE_NAME="8192eu"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST_DIR="/usr/src/${PKG_NAME}-${PKG_VERSION}"

if [[ $EUID -ne 0 ]]; then
  echo "Este script necesita ejecutarse con sudo. Ejemplo: sudo ./install_offline.sh"
  exit 1
fi

echo "==> Verificando herramientas necesarias (dkms, gcc, make)..."
for tool in dkms gcc make; do
  if ! command -v "$tool" &>/dev/null; then
    echo "ERROR: falta '$tool'. Este script no descarga nada de internet;"
    echo "necesitas instalar '$tool' primero (ya deberías tenerlos según lo revisado)."
    exit 1
  fi
done
echo "    OK: dkms, gcc y make están presentes."

KVER="$(uname -r)"
echo "==> Kernel actual: ${KVER}"
if [[ ! -d "/usr/src/kernels/${KVER}" ]]; then
  echo "ERROR: no se encontró /usr/src/kernels/${KVER}"
  echo "Verifica que kernel-devel y kernel-devel-matched estén instalados para este kernel exacto."
  exit 1
fi
echo "    OK: headers del kernel encontrados."

echo "==> Limpiando instalaciones previas del módulo (si existieran)..."
modprobe -r "${MODULE_NAME}" 2>/dev/null || true
modprobe -r rtl8xxxu 2>/dev/null || true
if dkms status "${PKG_NAME}/${PKG_VERSION}" &>/dev/null; then
  dkms remove "${PKG_NAME}/${PKG_VERSION}" --all || true
fi
rm -rf "${DEST_DIR}"

echo "==> Copiando fuente del driver a ${DEST_DIR}..."
mkdir -p "${DEST_DIR}"
# Copiamos todo menos .git (no hace falta y pesa)
rsync -a --exclude='.git' "${SRC_DIR}/" "${DEST_DIR}/" 2>/dev/null || \
  (cp -a "${SRC_DIR}/." "${DEST_DIR}/" && rm -rf "${DEST_DIR}/.git")

echo "==> Registrando el módulo en DKMS..."
dkms add -m "${PKG_NAME}" -v "${PKG_VERSION}"

echo "==> Compilando el módulo (esto puede tardar 1-3 minutos)..."
dkms build -m "${PKG_NAME}" -v "${PKG_VERSION}"

echo "==> Instalando el módulo..."
dkms install -m "${PKG_NAME}" -v "${PKG_VERSION}"

echo "==> Evitando que el driver nativo 'rtl8xxxu' choque con el nuevo driver..."
cat > /etc/modprobe.d/blacklist-rtl8xxxu.conf << 'EOF'
blacklist rtl8xxxu
EOF

echo "==> Configurando el módulo para que cargue en el arranque..."
cat > /etc/modules-load.d/8192eu.conf << 'EOF'
8192eu
EOF

echo "==> Ajustando opciones recomendadas del driver (evita desconexiones/idle raro)..."
cat > /etc/modprobe.d/8192eu.conf << 'EOF'
options 8192eu rtw_power_mgnt=0 rtw_enusbss=0
EOF

echo "==> Regenerando initramfs con dracut (para que el blacklist aplique desde el arranque)..."
dracut -f

echo ""
echo "======================================================================"
echo " Instalación completa."
echo ""
echo " Verificación de Secure Boot:"
if command -v mokutil &>/dev/null && mokutil --sb-state 2>/dev/null | grep -qi "enabled"; then
  echo "   ATENCION: Secure Boot está ACTIVADO en este equipo."
  echo "   DKMS debería haberte pedido (o te pedirá al reiniciar) inscribir una"
  echo "   clave MOK para poder cargar el módulo firmado. Si aparece una pantalla"
  echo "   azul de MOK Manager al reiniciar, elige 'Enroll MOK', ingresa la"
  echo "   contraseña que hayas definido durante 'dkms install', y confirma."
  echo "   Si no te pidió contraseña, corre:  sudo mokutil --import /var/lib/dkms/mok.pub"
else
  echo "   Secure Boot no está activado (o no se pudo determinar) - no necesitas"
  echo "   pasos adicionales de firma."
fi
echo ""
echo " Reinicia el equipo ahora:  sudo reboot"
echo " Después de reiniciar, conecta la antena y verifica con:"
echo "   lsmod | grep 8192eu"
echo "   ip link"
echo "   nmcli device wifi list"
echo "======================================================================"
