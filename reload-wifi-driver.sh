#!/usr/bin/env bash
#
# Recarga rápida (o recompilación si hace falta) del driver RTL8192EU.
# Pensado para lanzarse con un clic desde un acceso directo de escritorio.
#
set -uo pipefail

MODULE_NAME="8192eu"
KVER="$(uname -r)"
INSTALL_DIR="/etc/modules-extra"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

REAL_USER="${SUDO_USER:-}"
if [[ -z "$REAL_USER" && -n "${PKEXEC_UID:-}" ]]; then
  REAL_USER="$(id -un "${PKEXEC_UID}" 2>/dev/null || true)"
fi
notify_ok() {
  [[ -n "$REAL_USER" ]] && command -v notify-send &>/dev/null && \
    sudo -u "$REAL_USER" DISPLAY="${DISPLAY:-:0}" notify-send "WiFi TP-Link" "$1" 2>/dev/null
  return 0
}
echo "Kernel actual: ${KVER}"
echo ""

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: este script necesita permisos de administrador."
  echo "Lánzalo con pkexec o sudo, no directo."
  read -n1 -r -p "Presiona una tecla para cerrar..."
  exit 1
fi

NEED_REBUILD=0

if [[ -f "${INSTALL_DIR}/${MODULE_NAME}-${KVER}.ko" ]]; then
  echo "==> Ya existe un módulo compilado para este kernel exacto."
  NEED_REBUILD=0
else
  echo "==> No hay módulo compilado para este kernel (probablemente hubo una actualización)."
  NEED_REBUILD=1
fi

if [[ "$NEED_REBUILD" -eq 0 ]]; then
  echo "==> Haciendo recarga rápida (sin recompilar)..."
  modprobe cfg80211 || true
  rmmod "${MODULE_NAME}" 2>/dev/null || true
  rmmod rtl8xxxu 2>/dev/null || true
  if insmod "${INSTALL_DIR}/${MODULE_NAME}.ko" rtw_power_mgnt=0 rtw_enusbss=0 2>/tmp/insmod_err.log; then
    echo ""
    echo "OK: módulo recargado correctamente."
    echo "Verificando..."
    sleep 1
    lsmod | grep "${MODULE_NAME}" && echo "Wifi listo." || echo "Aviso: no aparece en lsmod, revisa el hardware/USB."
    notify_ok "Driver recargado correctamente"
    read -n1 -r -p "Presiona una tecla para cerrar..."
    exit 0
  else
    echo "La recarga rápida falló, intentando recompilar completo..."
    cat /tmp/insmod_err.log
    NEED_REBUILD=1
  fi
fi

if [[ "$NEED_REBUILD" -eq 1 ]]; then
  if [[ ! -f "${SRC_DIR}/Makefile" ]]; then
    echo "ERROR: no encuentro el código fuente del driver en ${SRC_DIR}."
    echo "Este script debe vivir dentro de la carpeta rtl8192eu-linux."
    read -n1 -r -p "Presiona una tecla para cerrar..."
    exit 1
  fi

  echo "==> Recompilando el módulo contra el kernel ${KVER} (puede tardar 1-3 min)..."
  if [[ ! -d "/lib/modules/${KVER}/build" ]]; then
    echo "ERROR: faltan los headers del kernel para ${KVER}."
    echo "Corre primero: sudo rpm-ostree install kernel-devel kernel-devel-matched kernel-headers"
    echo "y reinicia."
    read -n1 -r -p "Presiona una tecla para cerrar..."
    exit 1
  fi

  cd "${SRC_DIR}"
  make clean >/dev/null 2>&1 || true
  if ! make -j"$(nproc)"; then
    echo ""
    echo "ERROR: la compilación falló. Revisa el log arriba."
    read -n1 -r -p "Presiona una tecla para cerrar..."
    exit 1
  fi

  mkdir -p "${INSTALL_DIR}"
  cp -f "${SRC_DIR}/${MODULE_NAME}.ko" "${INSTALL_DIR}/${MODULE_NAME}-${KVER}.ko"
  ln -sf "${INSTALL_DIR}/${MODULE_NAME}-${KVER}.ko" "${INSTALL_DIR}/${MODULE_NAME}.ko"

  mkdir -p /etc/modprobe.d
  echo "blacklist rtl8xxxu" > /etc/modprobe.d/blacklist-rtl8xxxu.conf

  modprobe cfg80211 || true
  rmmod rtl8xxxu 2>/dev/null || true
  rmmod "${MODULE_NAME}" 2>/dev/null || true

  if insmod "${INSTALL_DIR}/${MODULE_NAME}.ko" rtw_power_mgnt=0 rtw_enusbss=0 2>/tmp/insmod_err.log; then
    echo ""
    echo "OK: recompilado y cargado correctamente."
    notify_ok "Driver recompilado y recargado"
  else
    echo ""
    echo "ERROR al cargar el módulo recién compilado:"
    cat /tmp/insmod_err.log
  fi
fi

read -n1 -r -p "Presiona una tecla para cerrar..."
