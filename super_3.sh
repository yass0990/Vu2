#!/bin/sh

D1="raw.github"
D2="usercontent.com"
RAW="https://${D1}${D2}"
GH="https://github.com"
FAILURES=0

log() {
  printf "\n[%s] %s\n" "$(date '+%H:%M:%S' 2>/dev/null || echo 'INFO')" "$1"
}

detect_system() {
  log "0/12 - Detecting Image, Architecture & Python"
  IMAGE_NAME=$(head -n 1 /etc/issue 2>/dev/null | sed 's/\\n//g; s/\\l//g' | xargs)
  [ -z "$IMAGE_NAME" ] && IMAGE_NAME="Unknown Enigma2"
  ARCH=$(uname -m)

  if command -v python3 >/dev/null 2>&1; then
    PY_VER="PY3"
    PY_FULL=$(python3 -V 2>&1)
  elif command -v python >/dev/null 2>&1; then
    PY_VER="PY2"
    PY_FULL=$(python -V 2>&1)
  else
    PY_VER="UNKNOWN"
    PY_FULL="Not found"
  fi

  echo "-> Image        : $IMAGE_NAME"
  echo "-> Architecture : $ARCH"
  echo "-> Python       : $PY_FULL ($PY_VER)"
}

check_env() {
  log "1/12 - Checking disk space & DNS on /"
  grep -q "8.8.8.8" /etc/resolv.conf 2>/dev/null || echo "nameserver 8.8.8.8" >> /etc/resolv.conf
  df -h /

  FREE_KB=$(df / | awk 'NR==2 {print $4}')
  if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 81920 ]; then
    echo "ERROR: Espace insuffisant sur / (moins de 80 Mo). Liberez de l'espace."
    exit 1
  fi

  log "Checking internet connection"
  if ! ping -c 1 -W 3 8.8.8.8 >/dev/null 2>&1 && ! wget -q --spider --no-check-certificate "$GH" 2>/dev/null; then
    echo "ERROR: No internet access. Connect network first and retry."
    exit 1
  fi
}

install_base_packages() {
  log "2/12 - Updating opkg feeds"
  if ! opkg update; then
    echo "WARNING: opkg update had errors, continuing anyway..."
    FAILURES=$((FAILURES + 1))
  fi

  if [ "$PY_VER" = "PY3" ]; then
    PY_REQ="python3-requests"
  else
    PY_REQ="python-requests"
  fi

  log "Installing core tools and media/EPG packages ($PY_VER)"
  for pkg in \
    wget \
    ca-certificates \
    "$PY_REQ" \
    openvpn \
    enigma2-plugin-extensions-epgimport \
    enigma2-plugin-systemplugins-serviceapp \
    exteplayer3 \
    gstplayer
  do
    echo "-> Installing: $pkg"
    if ! opkg install "$pkg"; then
      echo "WARNING: Failed to install $pkg"
      FAILURES=$((FAILURES + 1))
    fi
  done
}

run_remote_script() {
  step="$1"
  name="$2"
  url="$3"
  runner="$4"
  arg="$5"
  tmp_sh="/tmp/remote_install.sh"

  log "$step - Installing $name (sans restart)"
  rm -f "$tmp_sh"

  if wget --no-check-certificate -qO "$tmp_sh" "$url"; then
    sed -i 's/\r$//' "$tmp_sh"
    sed -i -E 's/(init [346]|killall.*enigma2|systemctl restart enigma2|reboot)/: # disabled restart/g' "$tmp_sh"

    if [ -n "$arg" ]; then
      if ! $runner "$tmp_sh" "$arg"; then
        echo "WARNING: $name encountered an error"
        FAILURES=$((FAILURES + 1))
      fi
    else
      if ! $runner "$tmp_sh"; then
        echo "WARNING: $name encountered an error"
        FAILURES=$((FAILURES + 1))
      fi
    fi
  else
    echo "WARNING: Could not download $name"
    FAILURES=$((FAILURES + 1))
  fi

  rm -f "$tmp_sh"
  sleep 2
}

install_ipk() {
  step="$1"
  name="$2"
  ipk_url="$3"
  tmp_ipk="/tmp/temp_pkg.ipk"

  log "$step - Downloading & installing $name (sans restart)"
  rm -f "$tmp_ipk"

  if wget --no-check-certificate -qO "$tmp_ipk" "$ipk_url"; then
    if ! opkg install --force-overwrite "$tmp_ipk"; then
      echo "WARNING: Failed to install $name"
      FAILURES=$((FAILURES + 1))
    fi
  else
    echo "WARNING: Could not download $name ipk"
    FAILURES=$((FAILURES + 1))
  fi

  rm -f "$tmp_ipk"
  sleep 2
}

finish_setup() {
  log "12/12 - Cleaning opkg cache"
  opkg clean >/dev/null 2>&1 || true

  log "Disk space after setup"
  df -h /

  echo ""
  echo "=========================================="
  echo "Image: $IMAGE_NAME ($PY_VER)"
  echo "Setup finished. Warnings/issues: $FAILURES"
  echo "Restarting Enigma2 in 3 seconds..."
  echo "=========================================="
  sleep 3
  init 4
  sleep 3
  init 3
}

detect_system
check_env
install_base_packages

run_remote_script "3/12" "AJPanel" "$RAW/AMAJamry/AJPanel/main/installer.sh" "/bin/sh"
run_remote_script "4/12" "Bouquet Maker Xtream" "$RAW/kiddac/Bouquet_Maker_Xtream/main/installer.sh" "/bin/sh"

if command -v bash >/dev/null 2>&1; then
  run_remote_script "5/12" "Chocholousek Picons" "$GH/s3n0/e2plugins/raw/master/ChocholousekPicons/online-setup" "bash" "install"
else
  run_remote_script "5/12" "Chocholousek Picons" "$GH/s3n0/e2plugins/raw/master/ChocholousekPicons/online-setup" "/bin/sh" "install"
fi

run_remote_script "6/12" "CrashlogViewer" "$RAW/OwnerPlugins/CrashlogViewer/main/installer.sh" "/bin/sh"
run_remote_script "7/12" "RaedQuickSignal" "$RAW/fairbird/RaedQuickSignal/main/installer.sh" "/bin/sh"

if [ "$PY_VER" = "PY3" ]; then
  install_ipk "8/12" "VPN Manager (PY3)" "$GH/davesayers2014/OpenVPN/raw/PY3/enigma2-plugin-extensions-vpnmanager_1.1.7-py3_all.ipk"
else
  log "8/12 - Skipping VPN Manager (PY3 only)"
fi

install_ipk "9/12" "OSCam EMU (11838-802)" "$RAW/biko-73/OsCam_EMU/main/enigma2-plugin-softcams-OSCam_11838-802_all.ipk"

run_remote_script "10/12" "FuryBiss" "$RAW/islam-2412/FuryBiss/main/fury/installer.sh" "/bin/sh"
run_remote_script "11/12" "Ciefp Settings T2MI/Abertis" "$RAW/ciefp/CiefpSettingsT2miAbertis/main/installer.sh" "/bin/sh"

finish_setup
