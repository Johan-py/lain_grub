#!/usr/bin/env bash
set -euo pipefail

bgreen="\033[1;32m"
byellow="\033[1;33m"
bred="\033[1;31m"
reset="\033[0m"

if [[ $EUID -ne 0 ]]; then
  SUDO="sudo"
else
  SUDO=""
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo -e "${bred}python3 is required by patch_entries.sh${reset}" >&2
  exit 1
fi

patch_file_with_perms() {
  local file="$1"
  local desc="$2"
  local pyfile="$3"
  if [[ ! -f "$file" ]]; then
    echo -e "${byellow}Skipping: $desc ($file not found)${reset}"
    return 0
  fi
  local mode owner group tmp
  mode=$($SUDO stat -c '%a' "$file")
  owner=$($SUDO stat -c '%u' "$file")
  group=$($SUDO stat -c '%g' "$file")
  tmp=$(mktemp)
  $SUDO cp "$file" "$tmp"
  $SUDO chown "$(id -u):$(id -g)" "$tmp"
  if python3 "$pyfile" "$tmp"; then
    if $SUDO cmp -s "$file" "$tmp"; then
      echo -e "${byellow}No change: $desc${reset}"
    else
      $SUDO cp "$tmp" "$file"
      $SUDO chmod "$mode" "$file"
      $SUDO chown "$owner:$group" "$file"
      echo -e "${bgreen}Patched: $desc${reset}"
    fi
    rm -f "$tmp"
  else
    rm -f "$tmp"
    echo -e "${bred}Failed: $desc${reset}" >&2
    return 1
  fi
}

TMPDIR_PATCH=$(mktemp -d)
cleanup() { rm -rf "$TMPDIR_PATCH"; }
trap cleanup EXIT

cat > "$TMPDIR_PATCH/osprober.py" <<'PY'
import sys, re, pathlib
p = pathlib.Path(sys.argv[1])
s = p.read_text()
s = s.replace('onstr="$(gettext_printf "(on %s)" "${DEVICE}")"', 'onstr=""')
s = re.sub(
    r'LONGNAME="`echo \$\{OS\} \| cut -d \':\' -f 2 \| tr \'\^\' \' \'`"',
    'LONGNAME="`echo ${OS} | cut -d \':\' -f 3 | tr \'^\' \' \'`"',
    s,
)
p.write_text(s)
PY

cat > "$TMPDIR_PATCH/linux.py" <<'PY'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
s = p.read_text()
old = 'gettext_printf "Advanced options for %s" "${OS}" | grub_quote)\' '
new = 'gettext_printf "Options for %s" "${OS}" | cut -d \' \' -f1,2,3 | grub_quote)\' --class advanced_options '
s = s.replace(old, new)
p.write_text(s)
PY

cat > "$TMPDIR_PATCH/uefi.py" <<'PY'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
s = p.read_text()
old = "menuentry '$LABEL' \\$menuentry_id_option 'uefi-firmware' ${allowed_user_list}{"
new = "menuentry '$LABEL' --class uefi_firmware_settings \\$menuentry_id_option 'uefi-firmware' ${allowed_user_list}{"
s = s.replace(old, new)
p.write_text(s)
PY

OS_PROBER="/etc/grub.d/30_os-prober"
if [[ ! -f "$OS_PROBER" && -f "/etc/grub.d/05_os-prober" ]]; then
  OS_PROBER="/etc/grub.d/05_os-prober"
fi

patch_file_with_perms "$OS_PROBER" "os-prober entry names" "$TMPDIR_PATCH/osprober.py"

if [[ -f "/etc/grub.d/30_os-prober" && ! -f "/etc/grub.d/05_os-prober" ]]; then
  $SUDO mv /etc/grub.d/30_os-prober /etc/grub.d/05_os-prober
  echo -e "${bgreen}Moved: 30_os-prober -> 05_os-prober${reset}"
else
  echo -e "${byellow}No change: os-prober ordering${reset}"
fi

patch_file_with_perms "/etc/grub.d/10_linux" "Advanced options label/icon" "$TMPDIR_PATCH/linux.py"
patch_file_with_perms "/etc/grub.d/30_uefi-firmware" "UEFI Firmware Settings icon" "$TMPDIR_PATCH/uefi.py"

MKCONFIG=""
for cmd in grub-mkconfig grub2-mkconfig; do
  if command -v "$cmd" >/dev/null 2>&1; then
    MKCONFIG="$cmd"
    break
  fi
done

if [[ -z "$MKCONFIG" ]]; then
  echo -e "${byellow}GRUB config not regenerated: grub-mkconfig/grub2-mkconfig not found.${reset}"
else
  if [[ -d /boot/grub2 ]]; then
    OUT="/boot/grub2/grub.cfg"
  else
    OUT="/boot/grub/grub.cfg"
  fi
  echo -e "${byellow}Regenerating GRUB config with $MKCONFIG -> $OUT${reset}"
  $SUDO "$MKCONFIG" -o "$OUT"
fi

echo -e "${bgreen}GRUB entries patched!${reset}"
