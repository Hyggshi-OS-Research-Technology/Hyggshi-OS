#!/bin/bash
# Build a Debian, Ubuntu, or Linux Mint ISO locally or inside the supplied
# Docker image. Native-container builders remain available through Actions.
set -Eeuo pipefail

: "${BASE_DISTRO:=debian}"
: "${DEBIAN_VERSION:=trixie}"
: "${UBUNTU_VERSION:=noble}"
: "${MINT_VERSION:=22}"
: "${DISTRO_NAME:=Hyggshi OS}"
: "${HYGGSHI_VERSION_ID:=1.0}"
: "${EDITION:=normal}"
: "${DE:=xfce}"
: "${PANEL_STYLE:=windows10}"
: "${ICON_THEME:=papirus}"
: "${OS_USERNAME:=hyggshi}"
: "${OS_PASSWORD:=hyggshi}"
: "${OS_HOSTNAME:=hyggshi-os}"
: "${OS_TIMEZONE:=Asia/Ho_Chi_Minh}"
: "${INCLUDE_BROWSER:=true}"
: "${INCLUDE_OFFICE:=false}"
: "${EXTRA_PACKAGES:=}"
: "${DEBUG_MODE:=false}"
: "${ISO_FILENAME:=hyggshi-os-local.iso}"
: "${WELCOME_WIZARD:=true}"
: "${HYGGSHI_CODENAME:=}"
: "${WALLPAPER_URL:=https://github.com/Hyggshi-OS-Research-Technology/Hyggshi-OS/blob/main/iso-config/branding/Wallpaper.png?raw=true}"
: "${LOGO_URL:=https://github.com/Hyggshi-OS-Research-Technology/Hyggshi-OS/blob/main/iso-config/branding/Logo.png?raw=true}"
: "${PLYMOUTH_LOGO_URL:=}"

if ! printf '%s' "$HYGGSHI_VERSION_ID" | grep -Eq '^[0-9]+([.][0-9]+)*$'; then
  echo "HYGGSHI_VERSION_ID phải là dạng số, ví dụ 1.0, 1.1 hoặc 2.0." >&2
  exit 2
fi

case "$BASE_DISTRO" in
  debian|ubuntu|linuxmint) ;;
  *)
    echo "Local builds support debian, ubuntu, and linuxmint. Use GitHub Actions for $BASE_DISTRO." >&2
    exit 2
    ;;
esac

if [ "$BASE_DISTRO" = "linuxmint" ]; then
  DE_MATRIX_JSON="$(python3 tools/hcl_parser.py iso-config/config/config.ini \
    --root "$PWD" \
    --distro-override "$BASE_DISTRO" \
    --de-override "$DE" \
    --print-matrix-json)"
  DE="$(python3 -c 'import json,sys; print(json.load(sys.stdin)[0])' <<< "$DE_MATRIX_JSON")"
fi

if [ "$(id -u)" -ne 0 ] && ! command -v sudo >/dev/null; then
  echo "This build needs root privileges; install sudo or run it as root." >&2
  exit 1
fi

export BASE_DISTRO DEBIAN_VERSION UBUNTU_VERSION MINT_VERSION DISTRO_NAME HYGGSHI_VERSION_ID EDITION
export DE PANEL_STYLE ICON_THEME OS_USERNAME OS_PASSWORD OS_HOSTNAME OS_TIMEZONE
export INCLUDE_BROWSER INCLUDE_OFFICE EXTRA_PACKAGES DEBUG_MODE ISO_FILENAME
export WALLPAPER_URL LOGO_URL PLYMOUTH_LOGO_URL WELCOME_WIZARD HYGGSHI_CODENAME
export GITHUB_ENV="$PWD/live-build/build.env"

bash scripts/build.sh
# build.sh writes the resolved base codename/label using the same environment
# file contract that GitHub Actions uses between workflow steps.
# shellcheck disable=SC1090
source "$GITHUB_ENV"

sudo cp scripts/desktop.sh live-build/chroot/tmp/desktop.sh
# Stage Hyggshi themes (gồm icon theme Hyggshi-Icons) cho desktop.sh — giống bước stage trong workflow.
sudo rm -rf live-build/chroot/tmp/theme
sudo cp -r iso-config/theme live-build/chroot/tmp/theme
[ -f scripts/desktop-fluxbox.sh ] && sudo cp scripts/desktop-fluxbox.sh live-build/chroot/tmp/desktop-fluxbox.sh
sudo cp scripts/kernel-tuning.sh live-build/chroot/tmp/kernel-tuning.sh
# Stage the repository's complete Calamares configuration.
sudo rm -rf live-build/chroot/tmp/calamares
sudo cp -a iso-config/calamares live-build/chroot/tmp/calamares
# Stage installer branding so desktop.sh can rebrand the Calamares launcher.
sudo cp iso-config/branding/Hyggshi-OS-Installer.png live-build/chroot/tmp/Hyggshi-OS-Installer.png
sudo chmod 0644 live-build/chroot/tmp/Hyggshi-OS-Installer.png
# Stage Hyggshi sound shortcut source & installer script cho desktop.sh
sudo rm -rf live-build/chroot/tmp/hyggshi-extensions-sound-shortcut
sudo cp -r app-for-hyggshi/hyggshi-extensions-sound-shortcut live-build/chroot/tmp/hyggshi-extensions-sound-shortcut
sudo cp app-for-hyggshi/sound-shortcut.sh live-build/chroot/tmp/sound-shortcut.sh
sudo chmod +x live-build/chroot/tmp/sound-shortcut.sh

# Stage build-nexwm.sh cho HDE
sudo cp scripts/build-nexwm.sh live-build/chroot/tmp/build-nexwm.sh
sudo chmod +x live-build/chroot/tmp/build-nexwm.sh

# Stage HCL config và file_copies cho desktop.sh
if [ -f "tools/hcl_parser.py" ] && [ -f "iso-config/config/config.ini" ]; then
  python3 tools/hcl_parser.py iso-config/config/config.ini \
    --root "$PWD" \
    --de-override "$DE" \
    --emit-json /tmp/hcl-resolved.json \
    --emit-env "$GITHUB_ENV" \
    --strict || true
  sudo cp -f /tmp/hcl-resolved.json live-build/chroot/tmp/hcl-resolved.json 2>/dev/null || true
  sudo rm -rf live-build/chroot/tmp/hcl-filecopy-src
  sudo mkdir -p live-build/chroot/tmp/hcl-filecopy-src
  if [ -f /tmp/hcl-resolved.json ]; then
    python3 -c "
import json
try:
    d = json.load(open('/tmp/hcl-resolved.json'))
    for fc in d.get('file_copies', []):
        src = fc.get('source')
        if src:
            print(src)
except Exception:
    pass
" | while IFS= read -r src; do
      rel="${src#./}"
      dest="live-build/chroot/tmp/hcl-filecopy-src/${rel}"
      if [ -d "$src" ]; then
        sudo mkdir -p "$dest"
        sudo cp -a "$src/." "$dest/"
      else
        sudo mkdir -p "$(dirname "$dest")"
        sudo cp "$src" "$dest"
      fi
    done
  fi
fi

# OEM mode: Không build OEM trên local, chỉ build trên GitHub Actions
if [ "${HCL_OEM_MODE:-false}" = "true" ] || [ "${OEM_MODE:-false}" = "true" ]; then
  echo "ℹ️  Lưu ý: Chế độ OEM (OEM-mode-yes) chỉ thực hiện trên GitHub Actions — local build chạy chế độ tiêu chuẩn (OEM_MODE=false)."
fi
OEM_MODE="false"
export OEM_MODE

sudo chmod +x live-build/chroot/tmp/desktop.sh
sudo chroot live-build/chroot env \
  BASE_DISTRO="$BASE_DISTRO" DE="$DE" EDITION="$EDITION" DEBUG_MODE="$DEBUG_MODE" \
  OEM_MODE="$OEM_MODE" \
  ICON_THEME="$ICON_THEME" OS_USERNAME="$OS_USERNAME" OS_PASSWORD="$OS_PASSWORD" \
  OS_HOSTNAME="$OS_HOSTNAME" OS_TIMEZONE="$OS_TIMEZONE" \
  INCLUDE_BROWSER="$INCLUDE_BROWSER" INCLUDE_OFFICE="$INCLUDE_OFFICE" \
  HCL_SWAP_MODE="${HCL_SWAP_MODE:-}" HCL_SWAP_MB="${HCL_SWAP_MB:-0}" \
  SWAP_MODE="${SWAP_MODE:-}" SWAP_MB="${SWAP_MB:-0}" \
  FLATHUB_APPS="${HCL_FLATHUB_APPS:-}" \
  EXTRA_PACKAGES="$EXTRA_PACKAGES ${HCL_PACKAGES:-}" /tmp/desktop.sh

# ===== HDE / NEXWM: build & cài HDE từ source NexWM nếu DE=hde hoặc BUILD_NEXWM=true =====
if [ "$DE" = "hde" ] || [ "${BUILD_NEXWM:-false}" = "true" ] || [ "${HCL_BUILD_NEXWM:-false}" = "true" ]; then
  echo "===== [build-nexwm.sh] Build & cài HDE từ source NexWM (trong chroot) ====="
  sudo chroot live-build/chroot env \
    DEBUG_MODE="$DEBUG_MODE" \
    NEXWM_REPO_URL="https://github.com/Hyggshi-OS-Research-Technology/NexWM.git" \
    HDE_DEFAULT_SESSION="true" \
    /tmp/build-nexwm.sh || echo "⚠️  build-nexwm.sh gặp lỗi trong local-build."
fi

# ===== ECOSYSTEM: cài nexfetch, nexcode, nexwm... =====
echo "===== Cài hệ sinh thái Hyggshi (trong chroot) ====="
sudo mkdir -p live-build/chroot/tmp/app-for-hyggshi
sudo cp -r app-for-hyggshi/. live-build/chroot/tmp/app-for-hyggshi/
sudo cp scripts/install-ecosystem-for-hyggshi.sh live-build/chroot/tmp/install-ecosystem-for-hyggshi.sh
sudo chmod +x live-build/chroot/tmp/install-ecosystem-for-hyggshi.sh
sudo chroot live-build/chroot env \
  DEBUG_MODE="$DEBUG_MODE" \
  APP_DIR="/tmp/app-for-hyggshi" \
  HCL_APP_INSTALLS="${HCL_APP_INSTALLS:-}" \
  /tmp/install-ecosystem-for-hyggshi.sh

# ===== WELCOME: build + cài Hyggshi Welcome (wizard chào mừng lần đầu đăng
# nhập) từ source đã commit tại app-for-hyggshi/hyggshi-welcome/ =====
# TRƯỚC ĐÂY: bước này chỉ tồn tại trong workflow GitHub Actions
# (.github/workflows/Build-Hyggshi-OS-ISO.yml, job "[welcome.sh]"), nên ISO
# build qua local-build.sh/Docker KHÔNG BAO GIỜ có Hyggshi Welcome — app tự
# thoát nếu chưa cài, nên user build local sẽ không bao giờ thấy màn hình
# chào mừng dù binary hyggshi-welcome đã autostart-guard đúng logic
# first-boot (marker $XDG_CONFIG_HOME/hyggshi/welcome-shown, xem
# app-for-hyggshi/hyggshi-welcome/src/main.cpp). Copy + chạy welcome.sh
# giống hệt bước tương ứng trong workflow để 2 đường build cho ra cùng 1
# kết quả.
if [ "$WELCOME_WIZARD" = "true" ]; then
  echo "===== Build & cài Hyggshi Welcome (chạy trong chroot) ====="
  sudo mkdir -p live-build/chroot/tmp/hyggshi-welcome-src
  sudo cp -r app-for-hyggshi/hyggshi-welcome/. live-build/chroot/tmp/hyggshi-welcome-src/
  sudo cp app-for-hyggshi/welcome.sh live-build/chroot/tmp/welcome.sh
  sudo chmod +x live-build/chroot/tmp/welcome.sh
  sudo chroot live-build/chroot env \
    DEBUG_MODE="$DEBUG_MODE" \
    SRC_DIR="/tmp/hyggshi-welcome-src" \
    /tmp/welcome.sh
else
  echo "WELCOME_WIZARD=false — bỏ qua cài Hyggshi Welcome."
fi

bash scripts/branding.sh
bash scripts/plymouth.sh
bash scripts/iso.sh
