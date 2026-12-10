#!/usr/bin/env bash
set -euo pipefail

bgreen="\033[1;32m"
bred="\033[1;31m"
byellow="\033[1;33m"
ucyan="\033[4;36m"
reset="\033[0m"

SHPATH=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
THEME_NAME="lain"
THEME_DIR="/boot/grub/themes/$THEME_NAME"
GRUB_DEFAULT="/etc/default/grub"

if [[ $EUID -ne 0 ]]; then
  SUDO="sudo"
else
  SUDO=""
fi

if [[ ! -d "$SHPATH/$THEME_NAME" ]]; then
  echo -e "${bred}Theme directory not found: $SHPATH/$THEME_NAME${reset}" >&2
  exit 1
fi

if [[ ! -f "$GRUB_DEFAULT" ]]; then
  echo -e "${bred}$GRUB_DEFAULT not found. Is GRUB installed?${reset}" >&2
  exit 1
fi

$SUDO mkdir -p /boot/grub/themes
$SUDO rm -rf "$THEME_DIR"
$SUDO cp -r "$SHPATH/$THEME_NAME" "$THEME_DIR"

set_grub_var() {
  local key="$1"
  local value="$2"
  if $SUDO grep -Eq "^[#[:space:]]*${key}=" "$GRUB_DEFAULT"; then
    $SUDO sed -i -E "s|^[#[:space:]]*${key}=.*|${key}=${value}|g" "$GRUB_DEFAULT"
  else
    echo "${key}=${value}" | $SUDO tee -a "$GRUB_DEFAULT" >/dev/null
  fi
}

set_grub_var GRUB_THEME "\"/boot/grub/themes/$THEME_NAME/theme.txt\""
set_grub_var GRUB_GFXMODE "1920x1080"
# Arrancar por defecto la primera entrada (Arch) y no recordar la ultima.
set_grub_var GRUB_DEFAULT "0"
$SUDO sed -i -E 's|^[#[:space:]]*GRUB_SAVEDEFAULT=.*|#GRUB_SAVEDEFAULT=true|' "$GRUB_DEFAULT" || true

echo -e "${bgreen}GRUB theme installed at $THEME_DIR${reset}"
echo -e "${byellow}Remember to regenerate your GRUB config, for example:${reset}"
echo -e "  sudo grub-mkconfig -o /boot/grub/grub.cfg"
echo -e "Consider running${bred} ./patch_entries.sh${reset}. Read ${ucyan}https://github.com/uiriansan/LainGrubTheme/wiki/Patch-entries${reset} to see what it does."
