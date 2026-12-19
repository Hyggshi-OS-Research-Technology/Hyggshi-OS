#!/bin/bash
# desktop.sh — cài package cơ bản, DE (xfce/kde/lxqt/gnome/mate/cinnamon),
# user, hostname/timezone, Edition (kernel tuning, chỉ Debian).
# Chạy BÊN TRONG chroot (được gọi qua `chroot ... env ... /tmp/desktop.sh`).
set -e
[ "$DEBUG_MODE" = "true" ] && set -x
export DEBIAN_FRONTEND=noninteractive

# kernel-tuning.sh (profile Edition) được yml copy vào /tmp cùng lúc với
# desktop.sh, vì script này chạy BÊN TRONG chroot — chỉ /tmp là tồn tại,
# không có đường dẫn gốc scripts/ của repo trên host.
# shellcheck source=/dev/null
source /tmp/kernel-tuning.sh
: "${EDITION:=normal}"
# arch.sh (kernel/GRUB package theo kiến trúc) — copy vào /tmp cùng cách
# với kernel-tuning.sh (xem step copy trong Build-Hyggshi-OS-ISO.yml).
# shellcheck source=/dev/null
source /tmp/arch.sh
: "${ARCH:=amd64}"
# AUTOLOGIN: giá trị từ parser (PATCH 16 hcl_parser.py đọc [Auto-login]) hoặc
# từ workflow env. Fallback true để giữ live ISO autologin mặc định nếu parser
# chưa export (version cũ không có [Auto-login] trong config.ini).
: "${AUTOLOGIN:=true}"
: "${AUTOSCALE_DISPLAY:=true}"

# Linux Mint: icon theme mặc định là Tela, thay cho bộ icon Mint-Y/Mint-X/
# Mint-L (sẽ bị gỡ ở cuối script này). Chỉ đổi khi người build để nguyên giá
# trị mặc định "papirus"; nếu đã chọn numix/breeze/adwaita/tela/hyggshi thì
# giữ đúng lựa chọn đó.
: "${ICON_THEME:=papirus}"
if [ "$BASE_DISTRO" = "linuxmint" ] && [ "$ICON_THEME" = "papirus" ]; then
  ICON_THEME="tela"
fi

# Cài icon theme Hyggshi-Icons từ /tmp/theme (được workflow stage từ
# iso-config/theme/Hyggshi-Icons). Trả về 0 nếu cài thành công.
install_hyggshi_icons() {
  local src="/tmp/theme/Hyggshi-Icons" dst="/usr/share/icons/Hyggshi-Icons"
  if [ ! -f "$src/index.theme" ]; then
    echo "⚠️  $src/index.theme không tồn tại — bỏ qua Hyggshi-Icons (kiểm tra iso-config/theme/Hyggshi-Icons)."
    return 1
  fi
  rm -rf "$dst"
  cp -a "$src" "$dst"
  command -v gtk-update-icon-cache > /dev/null 2>&1 \
    && gtk-update-icon-cache -f -q "$dst" 2>/dev/null || true
  echo "OK: đã cài icon theme Hyggshi-Icons vào $dst"
  return 0
}

if [ "$BASE_DISTRO" = "alpine" ]; then
  echo "LỖI: desktop.sh này chỉ hỗ trợ apt/dpkg (Debian/Ubuntu/Mint)."
  echo "Alpine dùng apk + OpenRC nên cần một alpine-desktop.sh riêng (apk add xfce4 lightdm ...)."
  echo "Nhánh build.sh cho alpine hiện mới chỉ dựng base rootfs, dừng ở đây là đúng."
  exit 1
fi

apt-get update

echo "===== Giảm kích thước ISO: chặn cài doc/man/info ngay từ gói ĐẦU TIÊN ====="
# Kỹ thuật chuẩn của các base image Debian/Ubuntu tối giản (Docker
# debian:slim dùng chính cách này): dpkg hỗ trợ path-exclude NGAY TỪ LÚC
# GIẢI NÉN gói — không phải xoá SAU khi đã cài (chậm hơn, và một số file có
# thể đã bị hardlink/dùng bởi postinst script). Đặt file này TRƯỚC MỌI
# apt-get install trong script để mọi gói cài từ đây trở đi (kernel, DE,
# LibreOffice, Firefox...) đều không unpack doc/man — đây là phần chiếm
# dung lượng lớn nhất trong 1 desktop ISO đầy đủ.
#
# Giữ lại /usr/share/doc/*/copyright: Debian Policy §12.5 yêu cầu MỌI gói
# phải có file copyright — xoá hết sẽ vi phạm yêu cầu ghi nhận bản quyền
# của các package đi kèm.
#
# Đánh đổi: hệ thống cài xong sẽ KHÔNG có `man <lệnh>` / doc offline. Muốn
# tắt tối ưu này (giữ đầy đủ doc/man) thì xoá file
# /etc/dpkg/dpkg.cfg.d/01-hyggshi-nodoc trước khi build.
mkdir -p /etc/dpkg/dpkg.cfg.d
cat > /etc/dpkg/dpkg.cfg.d/01-hyggshi-nodoc <<'DPKGCFGEOF'
path-exclude=/usr/share/doc/*
path-include=/usr/share/doc/*/copyright
path-exclude=/usr/share/man/*
path-exclude=/usr/share/groff/*
path-exclude=/usr/share/info/*
path-exclude=/usr/share/lintian/*
path-exclude=/usr/share/linda/*
path-exclude=/usr/share/locale/*
path-include=/usr/share/locale/en*
path-include=/usr/share/locale/vi*
path-include=/usr/share/locale/locale.alias
DPKGCFGEOF

echo "===== Cài kernel + base system (arch=$ARCH, fallback generic -> $(hyggshi_kernel_package "$ARCH")) ====="
# "linux-image-generic" là tên gói kiểu Ubuntu (không tồn tại trên Debian
# thuần) — thử trước cho distro nào có, fail thì fallback đúng meta-package
# kernel Debian theo ARCH (linux-image-amd64/linux-image-arm64 — KHÔNG
# hardcode amd64, arm64 không có "linux-image-amd64").
apt-get install -y linux-image-generic live-boot systemd-sysv \
  initramfs-tools plymouth plymouth-themes network-manager sudo locales tzdata \
  lsb-release || \
apt-get install -y "$(hyggshi_kernel_package "$ARCH")" live-boot systemd-sysv \
  initramfs-tools plymouth plymouth-themes network-manager sudo locales tzdata \
  lsb-release

# Đảm bảo kernel và initrd có quyền đọc (trên Ubuntu mặc định vmlinuz tạo ra với mode 0600)
chmod -R a+r /boot 2>/dev/null || true

if [ "$BASE_DISTRO" = "ubuntu" ] || [ "$BASE_DISTRO" = "linuxmint" ]; then
  echo "===== Gỡ Plymouth theme mặc định của Ubuntu (chờ branding.sh cài theme Hyggshi riêng) ====="
  # plymouth-themes (vừa cài ở trên) là gói TỔNG HỢP kéo theo nhiều theme,
  # trong đó "spinner" (logo tròn xoay 5 chấm) chính là theme ĐANG active
  # mặc định trên Ubuntu ngay sau khi cài (update-alternatives ưu tiên nó
  # cao nhất). "ubuntu-text" là theme text-mode fallback riêng của Ubuntu
  # (không có trên Debian upstream). Nếu không gỡ, 2 theme này vẫn nằm
  # trong danh sách update-alternatives --list plymouth-theme và sẽ hiện
  # lại (logo Ubuntu) trong các trường hợp branding.sh không tạo được
  # theme "hyggshi-boot" (thiếu logo, convert lỗi...) — lúc đó code ở
  # branding.sh chỉ cảnh báo rồi "giữ Plymouth theme mặc định của distro
  # gốc", và distro gốc ở đây chính là spinner/ubuntu-text. Gỡ hẳn 2 gói
  # này TRƯỚC khi branding.sh chạy để không có đường lùi về logo Ubuntu,
  # kể cả khi tạo theme Hyggshi thất bại (best-effort, không fatal nếu 1
  # trong 2 gói không tồn tại — tuỳ version Ubuntu).
  apt-get purge -y plymouth-theme-spinner plymouth-theme-ubuntu-text 2>/dev/null || true
  # Một số phiên bản đóng gói theme dưới tên khác (ubuntu-mate, kubuntu...)
  # — quét dpkg theo pattern để dọn sạch bất kỳ theme nào có chữ "ubuntu"
  # trong tên gói, không phụ thuộc đúng 2 tên cứng ở trên.
  UBUNTU_PLYMOUTH_PKGS=$(dpkg-query -W -f='${Package}\n' 'plymouth-theme-*ubuntu*' 2>/dev/null || true)
  if [ -n "$UBUNTU_PLYMOUTH_PKGS" ]; then
    echo "Gỡ thêm: $UBUNTU_PLYMOUTH_PKGS"
    echo "$UBUNTU_PLYMOUTH_PKGS" | xargs apt-get purge -y 2>/dev/null || true
  fi
fi

echo "===== Cài GRUB + công cụ cho Calamares (partition/bootloader module) ====="
# Calamares (calamares-settings-debian) mặc định yêu cầu gói "grub-pc" có
# sẵn trong target để bootloader module chạy update-grub sau khi cài đặt
# thật (xem lỗi "Package 'grub-pc' has no installation candidate" +
# "update-grub: No such file or directory" khi thiếu). Vì vậy phải cài
# thẳng grub-pc vào chroot này (không chỉ grub-pc-bin).
#
# grub-pc là gói META có bước debconf hỏi "cài GRUB vào (những) ổ đĩa nào"
# (grub-pc/install_devices). Trong chroot lúc build không có ổ đĩa thật
# (/dev/sdX) để chọn, nên PHẢI preseed debconf trước khi apt-get install,
# nếu không: dù đã export DEBIAN_FRONTEND=noninteractive, câu hỏi
# install_devices vẫn có thể làm postinst lỗi/fail (không phải hang chờ
# input, mà debconf trả rỗng rồi grub-probe/grub-install trong postinst
# báo lỗi vì không có device nào được chọn).
echo "grub-pc grub-pc/install_devices_empty boolean true" | debconf-set-selections
echo "grub-pc grub-pc/install_devices multiselect" | debconf-set-selections
echo "grub-pc grub-pc/install_devices_disks_changed multiselect" | debconf-set-selections
echo "grub-efi-amd64 grub2/force_efi_extra_removable boolean true" | debconf-set-selections
echo "grub-efi-arm64 grub2/force_efi_extra_removable boolean true" | debconf-set-selections

# apt-get install nhận NHIỀU gói trong 1 lệnh là MỘT giao dịch: nếu chỉ một
# gói lỗi, CẢ LỆNH thất bại và KHÔNG gói nào được cài — kể cả các gói còn
# lại vốn dĩ cài bình thường được. Cài TỪNG gói một để 1 gói lỗi không kéo
# các gói còn lại theo, và để biết chính xác gói nào fail.
#
# efibootmgr cần cho nhánh UEFI ghi boot entry vào NVRAM; parted/dosfstools
# cần cho module partition (tạo/format phân vùng ESP/root).
GRUB_INSTALL_FAILED=0
# arm64 không có BIOS/legacy boot -> không có gói grub-pc/grub-pc-bin cho
# arch này (apt-get install sẽ báo "no installation candidate" -> fail cứng
# bên dưới nếu cứ liệt kê cố định như trước). Danh sách gói lấy từ arch.sh
# thay vì hardcode amd64.
mapfile -t GRUB_PACKAGES < <(hyggshi_grub_packages "$ARCH")
for pkg in "${GRUB_PACKAGES[@]}"; do
  if ! apt-get install -y "$pkg"; then
    echo "LỖI: cài gói '$pkg' thất bại (xem log apt ở trên để biết lý do — hết mạng, gói bị transition tạm thời, debconf chưa preseed đúng, v.v.)." >&2
    GRUB_INSTALL_FAILED=1
  fi
done
if [ "$GRUB_INSTALL_FAILED" = "1" ]; then
  echo "LỖI NGHIÊM TRỌNG: thiếu ít nhất 1 gói GRUB/partition ở trên." >&2
  echo "Calamares bootloader/partition module CHẮC CHẮN sẽ lỗi khi cài đặt" >&2
  echo "thật nếu tiếp tục đóng ISO với chroot thiếu gói này. Dừng build ở" >&2
  echo "đây (thay vì chỉ cảnh báo rồi đóng ISO hỏng) để phát hiện sớm." >&2
  exit 1
fi

echo "===== Cài shim-signed (Microsoft ký sẵn) + GRUB signed cho UEFI Secure Boot ====="
# Dùng shim-signed từ Debian (đã được Microsoft ký sẵn) làm bootloader trung gian,
# kết hợp với grub-efi-*-signed từ Debian để đảm bảo chuỗi tin cậy Secure Boot hoàn chỉnh.
if declare -f hyggshi_secureboot_packages >/dev/null 2>&1; then
  mapfile -t SB_PACKAGES < <(hyggshi_secureboot_packages "$ARCH" "$BASE_DISTRO")
  for pkg in "${SB_PACKAGES[@]}"; do
    if apt-get install -y --no-install-recommends "$pkg"; then
      echo "OK: Đã cài gói Secure Boot: $pkg"
    else
      echo "CẢNH BÁO: Không cài được gói Secure Boot '$pkg' qua meta-name, thử fallback..." >&2
    fi
  done
fi
# Đảm bảo shim-signed và công cụ chữ ký sbsigntool luôn có mặt trong hệ thống
apt-get install -y --no-install-recommends shim-signed sbsigntool efibootmgr 2>/dev/null || true

echo "===== Cài Calamares (installer) và QML slideshow dependencies ====="
# calamares-settings-debian cung cấp cấu hình module cài đặt (partition, unpackfs,
# bootloader...). calamares-data + các gói qml6/qml cung cấp QML runtime cho show.qml.
apt-get install -y calamares calamares-settings-debian calamares-data || \
apt-get install -y calamares calamares-settings-debian || \
apt-get install -y calamares || \
echo "CẢNH BÁO: không cài được calamares/calamares-settings-debian — ISO sẽ không có graphical installer hoặc installer chưa được cấu hình."

# Cài thêm các QML module cho slideshow Calamares (cả Qt6 cho Debian 13/Ubuntu và Qt5 cho Debian 12)
# calamares.slideshow 1.0 được cung cấp bởi calamares-data (Qt5) hoặc calamares (Qt6 builtin);
# qml6-module-qtquick* cần thiết để QML engine load được import QtQuick 2.5 trong show.qml.
for qml_pkg in calamares-data \
               qml6-module-qtquick qml6-module-qtquick-window \
               qml6-module-qtquick-controls qml6-module-qtquick-controls2 \
               qml6-module-qtquick-layouts qml6-module-qtcore \
               qml6-module-qtqml-workerscript \
               qml-module-qtquick2 qml-module-qtquick-window2 \
               qml-module-qtquick-controls qml-module-qtquick-controls2 \
               libqt6qmlworkerscript6 libqt6quick6; do
  apt-get install -y --no-install-recommends "$qml_pkg" 2>/dev/null || true
done

if command -v calamares >/dev/null 2>&1; then
    echo "OK: đã cài calamares tại $(command -v calamares)"
else
    echo "CẢNH BÁO: calamares không có trong PATH — installer sẽ không khả dụng."
fi

# ===== Hyggshi Calamares config: GHI ĐÈ /etc/calamares =====
# iso-config/calamares được workflow/local-build stage vào /tmp/calamares vì
# desktop.sh chạy bên trong chroot và không nhìn thấy source tree trên host.
# Phải ghi đè SAU apt install để calamares-settings-debian không thay thế
# cấu hình Hyggshi bằng cấu hình Debian mặc định.
if [ -d /tmp/calamares ]; then
  echo "===== Ghi đè /etc/calamares bằng iso-config/calamares ====="
  # KHÔNG rm -rf /etc/calamares: calamares-settings-debian cung cấp partition.conf,
  # locale.conf, keyboard.conf, shellprocess (sources-media, dpkg-unsafe-io, ...).
  # Xóa hết sẽ làm module partition thiếu config -> "failed to create partition".
  # Chỉ ghi đè (overlay) file của Hyggshi lên trên.
  mkdir -p /etc/calamares/modules
  cp -a /tmp/calamares/. /etc/calamares/
  chmod -R a+rX /etc/calamares
  echo "OK: /etc/calamares đã được overlay bằng source Hyggshi."

  # Cấu hình OEM setup trong settings.conf nếu OEM_MODE=true
  if [ "${OEM_MODE:-false}" = "true" ] || [ "${HCL_OEM_MODE:-false}" = "true" ]; then
    echo "===== Chế độ OEM: Bật oem-setup: true trong /etc/calamares/settings.conf ====="
    sed -i -E 's/^([[:space:]]*oem-setup:[[:space:]]*).*/\1true/' /etc/calamares/settings.conf
  fi

  # Cài đặt post-install hook cho Calamares (fix Secure Boot trên Dell/Lenovo/HP và branding)
  mkdir -p /usr/local/sbin
  if [ -f /tmp/calamares/hyggshi-secureboot-postinstall.sh ]; then
    cp -f /tmp/calamares/hyggshi-secureboot-postinstall.sh /usr/local/sbin/hyggshi-secureboot-postinstall.sh
    chmod 0755 /usr/local/sbin/hyggshi-secureboot-postinstall.sh
    echo "OK: đã cài /usr/local/sbin/hyggshi-secureboot-postinstall.sh"
  fi
  if [ -f /tmp/calamares/hyggshi-final-branding.sh ]; then
    cp -f /tmp/calamares/hyggshi-final-branding.sh /usr/local/sbin/hyggshi-final-branding.sh
    chmod 0755 /usr/local/sbin/hyggshi-final-branding.sh
    echo "OK: đã cài /usr/local/sbin/hyggshi-final-branding.sh"
  fi

  # === FIX show.qml: đảm bảo branding được tìm thấy ở CẢ HAI đường tìm kiếm ===
  # Calamares 3.x tìm branding ở /etc/calamares/branding/ (ưu tiên) VÀ
  # /usr/share/calamares/branding/. Nếu calamares-settings-debian đã cài
  # cấu hình riêng ở /usr/share/calamares/branding/, Calamares build Qt6 mới
  # (Debian trixie) đôi khi vẫn resolve path từ /usr/share/ trước khi đọc
  # /etc/calamares/ — đặc biệt đối với QML import "calamares.slideshow 1.0"
  # (path plugin được đăng ký tương đối với thư mục branding gốc). Symlink
  # đảm bảo show.qml và slide*.png luôn tìm thấy ở cả hai nơi.
  BRANDING_SRC="/etc/calamares/branding/hyggshios"
  BRANDING_SHARE="/usr/share/calamares/branding/hyggshios"
  if [ -d "$BRANDING_SRC" ]; then
    mkdir -p "$(dirname "$BRANDING_SHARE")"
    # Xóa bản cũ (có thể do calamares-settings-debian để lại) rồi link sang /etc/
    rm -rf "$BRANDING_SHARE"
    ln -sf "$BRANDING_SRC" "$BRANDING_SHARE"
    echo "OK: symlink $BRANDING_SHARE -> $BRANDING_SRC (show.qml slideshow fix)."
  fi
else
  echo "CẢNH BÁO: không có /tmp/calamares — giữ cấu hình Calamares do package cung cấp." >&2
fi

# ===== Calamares launcher: đổi "Install Debian" -> "Install Hyggshi OS" =====
# calamares-settings-debian có thể cài launcher ở nhiều vị trí/tên khác nhau
# tùy phiên bản Debian. Dò theo nội dung .desktop thay vì hardcode 1 filename,
# sau đó ghi đè tên + icon của launcher.
INSTALLER_ICON_SRC="/tmp/Hyggshi-OS-Installer.png"
INSTALLER_ICON_DIR="/usr/share/icons/hicolor/256x256/apps"
INSTALLER_ICON_NAME="hyggshi-installer"

# ===== Single-instance guard cho launcher "Install Hyggshi OS" =====
# NGUYÊN NHÂN ĐƠ DESKTOP ĐÃ GẶP: Exec=pkexec calamares chạy TRỰC TIẾP,
# không có gì ngăn user bấm đúp (hoặc bấm thêm lần 2 vì Calamares khởi
# động chậm, tưởng click hụt) mở NHIỀU tiến trình Calamares CÙNG LÚC. Mỗi
# tiến trình tự dò partition/disk qua polkit/D-Bus độc lập — trên máy ảo
# QEMU giới hạn RAM/CPU (đúng môi trường test ISO), vài tiến trình Qt nặng
# cùng dò đĩa đủ làm treo hẳn desktop, hiện nhiều cửa sổ "Hyggshi OS
# Installer" chồng lên nhau và panel/taskbar không phản hồi (đúng triệu
# chứng đã gặp: nhiều cửa sổ Installer xếp chồng + bấm taskbar không ăn).
#
# Fix: bọc lệnh khởi chạy thật trong 1 wrapper dùng flock (non-blocking)
# trên 1 lock file cố định. Click lần 2 trong lúc còn đang chạy chỉ cố
# đưa cửa sổ đang có lên trước (wmctrl, best-effort) rồi thoát — không
# bao giờ spawn thêm process Calamares thứ 2.
INSTALLER_LAUNCHER="/usr/local/bin/hyggshi-launch-installer.sh"
mkdir -p "$(dirname "$INSTALLER_LAUNCHER")"
cat > "$INSTALLER_LAUNCHER" <<'LAUNCHEREOF'
#!/bin/sh
# hyggshi-launch-installer.sh — single-instance guard, xem chú thích trong
# scripts/desktop.sh (khối "Single-instance guard cho launcher").
LOCK="/tmp/.hyggshi-calamares-launch.lock"
exec 9>"$LOCK"
if ! flock -n 9; then
  # Đã có 1 tiến trình Calamares đang chạy/khởi động — không mở thêm,
  # chỉ cố đưa cửa sổ hiện có lên trước (best-effort, không fatal nếu
  # thiếu wmctrl).
  command -v wmctrl >/dev/null 2>&1 && wmctrl -a "Hyggshi OS Installer" 2>/dev/null
  exit 0
fi
exec pkexec calamares
LAUNCHEREOF
chmod 0755 "$INSTALLER_LAUNCHER"
echo "OK: đã ghi $INSTALLER_LAUNCHER (single-instance guard cho Calamares launcher)."
# wmctrl chỉ dùng để raise cửa sổ khi bấm lần 2 (best-effort) — thiếu gói
# này không làm launcher fail, chỉ mất phần "đưa cửa sổ lên trước".
apt-get install -y wmctrl 2>/dev/null || true

if [ -f "$INSTALLER_ICON_SRC" ]; then
  echo "===== Branding Calamares launcher: Install Hyggshi OS ====="
  mkdir -p "$INSTALLER_ICON_DIR" /usr/share/pixmaps
  install -m 0644 "$INSTALLER_ICON_SRC" "$INSTALLER_ICON_DIR/${INSTALLER_ICON_NAME}.png"
  install -m 0644 "$INSTALLER_ICON_SRC" "/usr/share/pixmaps/${INSTALLER_ICON_NAME}.png"

  FOUND_INSTALLER=0
  while IFS= read -r -d '' desktop_file; do
    if grep -Eiq '^(Name|Name\[[^]]+\])=.*Install Debian|^(Name|Name\[[^]]+\])=.*Debian Installer|^Exec=.*(pkexec[[:space:]]+)?calamares' "$desktop_file"; then
      FOUND_INSTALLER=1
      # Đổi mọi tên locale có sẵn để không còn hiện "Install Debian".
      sed -i -E 's/^Name([[:space:]]*=|\[[^]]+\][[:space:]]*=).*/Name=Install Hyggshi OS/; s/^Name\[[^]]+\][[:space:]]*=.*/Name=Install Hyggshi OS/' "$desktop_file"
      # Các bản desktop có thể dùng tên tiếng Việt/locale khác; thay theo key.
      sed -i -E 's/^Name\[[^]]+\][[:space:]]*=.*/Name=Install Hyggshi OS/' "$desktop_file"
      sed -i -E 's/^Icon=.*/Icon=hyggshi-installer/' "$desktop_file"
      # Route Exec qua wrapper single-instance thay vì gọi thẳng pkexec
      # calamares — xem lý do ở khối "Single-instance guard" phía trên.
      sed -i -E "s#^Exec=.*#Exec=${INSTALLER_LAUNCHER}#" "$desktop_file"
      chmod 644 "$desktop_file"
      echo "OK: đã rebrand launcher $desktop_file (Exec -> $INSTALLER_LAUNCHER)"
    fi
  done < <(find /usr/share/applications /usr/local/share/applications /etc/xdg/applications -type f -name '*.desktop' -print0 2>/dev/null)

  # Nếu package đặt shortcut trực tiếp trên Desktop của user live/skel,
  # sửa luôn shortcut đó để icon + tên + Exec (single-instance guard)
  # trên màn hình cũng đồng nhất.
  while IFS= read -r -d '' desktop_file; do
    if grep -Eiq '^(Name|Name\[[^]]+\])=.*Install Debian|^(Name|Name\[[^]]+\])=.*Debian Installer|^Exec=.*(pkexec[[:space:]]+)?calamares' "$desktop_file"; then
      sed -i -E 's/^Name\[[^]]+\][[:space:]]*=.*/Name=Install Hyggshi OS/; s/^Name[[:space:]]*=.*/Name=Install Hyggshi OS/; s/^Icon=.*/Icon=hyggshi-installer/' "$desktop_file"
      sed -i -E "s#^Exec=.*#Exec=${INSTALLER_LAUNCHER}#" "$desktop_file"
      chmod 755 "$desktop_file" 2>/dev/null || chmod 644 "$desktop_file"
      echo "OK: đã rebrand shortcut $desktop_file (Exec -> $INSTALLER_LAUNCHER)"
    fi
  done < <(find /etc/skel/Desktop /home /root/Desktop -type f -name '*.desktop' -print0 2>/dev/null)

  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
  fi
  echo "OK: icon nguồn: $INSTALLER_ICON_SRC -> $INSTALLER_ICON_NAME"
  if [ "$FOUND_INSTALLER" = "0" ]; then
    echo "CẢNH BÁO: không tìm thấy launcher Calamares để đổi tên/icon." >&2
  fi
else
  echo "CẢNH BÁO: không có $INSTALLER_ICON_SRC — bỏ qua rebrand launcher Calamares." >&2
fi

echo "===== Polkit: cho phép user live mở Calamares KHÔNG cần nhập mật khẩu ====="
# Icon "Install Debian/Hyggshi OS" trên desktop live gọi launcher của
# calamares-settings-debian, mặc định Exec=pkexec calamares — pkexec luôn
# hỏi xác thực qua polkit trước khi cho chạy quyền root, kể cả với user
# trong nhóm sudo (khác hẳn lệnh "sudo" thường, polkit không tự suy ra
# quyền từ nhóm sudo). Kết quả: user live thấy dialog "Authentication
# Required" mỗi lần bấm "Install" dù chính họ đang ngồi trước máy — không
# cần thiết cho live session (không có gì bí mật để bảo vệ ở đây).
#
# Fix: thêm 1 polkit JS rule (polkit >= 0.106, dùng /etc/polkit-1/rules.d/,
# format .pkla cũ đã deprecated) cho phép ĐÚNG user live ($OS_USERNAME)
# chạy calamares qua pkexec mà không cần mật khẩu. Match theo 2 điều kiện
# (không hardcode 1 action id cụ thể, vì action id chính xác của calamares
# khác nhau tuỳ gói: org.debian.pkexec.calamares, org.calamares.pkexec...):
#   1. action.id chứa "calamares" -> khớp mọi action id riêng do
#      calamares-settings-debian/calamares đăng ký.
#   2. action.id là action pkexec chung "org.freedesktop.policykit.exec" VÀ
#      chương trình được exec có chứa "calamares" -> khớp trường hợp không
#      có action riêng nào được đăng ký, pkexec rơi về action mặc định.
# Chỉ áp dụng cho ĐÚNG username live, không phải "mọi user trong nhóm sudo"
# — phạm vi hẹp nhất có thể để không mở rộng bypass mật khẩu sang việc khác.
if command -v pkexec >/dev/null 2>&1; then
  mkdir -p /etc/polkit-1/rules.d
  cat <<EOF > /etc/polkit-1/rules.d/45-hyggshi-calamares-noauth.rules
// Cho phép user live "$OS_USERNAME" mở Calamares (installer) qua pkexec mà
// không cần nhập mật khẩu — sinh tự động bởi scripts/desktop.sh.
polkit.addRule(function(action, subject) {
    if (subject.user != "$OS_USERNAME") {
        return polkit.Result.NOT_HANDLED;
    }
    if (action.id.indexOf("calamares") !== -1) {
        return polkit.Result.YES;
    }
    if (action.id == "org.freedesktop.policykit.exec") {
        var program = action.lookup("program");
        if (program && program.indexOf("calamares") !== -1) {
            return polkit.Result.YES;
        }
    }
    return polkit.Result.NOT_HANDLED;
});
EOF
  chmod 644 /etc/polkit-1/rules.d/45-hyggshi-calamares-noauth.rules
  echo "OK: đã ghi /etc/polkit-1/rules.d/45-hyggshi-calamares-noauth.rules (chỉ áp dụng cho user '$OS_USERNAME')."
else
  echo "CẢNH BÁO: không tìm thấy pkexec — bỏ qua bước ghi polkit rule (không nên xảy ra nếu calamares cài thành công, vì polkitd là dependency)." >&2
fi

echo "===== Ghi đè packages.conf (Calamares) để khớp gói THỰC SỰ có trong chroot ====="
# BUG (đã sửa SAI ở lần trước — file đúng KHÔNG PHẢI removelivepackages.conf,
# file đó không tồn tại và Calamares không đọc nó): module thật sự chạy job
# gỡ gói live-* ở bước Finish tên là "packages", đọc config tại
# /etc/calamares/modules/packages.conf (nguồn gốc:
# calamares-settings-debian, xem calamares/modules/packages.conf trong repo
# đó). Nội dung mặc định:
#   backend: apt
#   operations:
#     - remove:
#         - live-boot
#         - live-boot-doc
#         - live-config
#         - live-config-doc
#         - live-config-systemd
#         - live-tools
#         - live-task-localisation
#         - live-task-recommended
#         - calamares-settings-debian
# Danh sách này giả định build bằng live-build (debian-live) đầy đủ. Build
# này KHÔNG dùng live-build, desktop.sh chỉ cài "live-boot" ở trên nên phần
# lớn gói trong danh sách mặc định KHÔNG tồn tại trong chroot.
#
# Ở bước Finish, Calamares chạy `apt-get -q -y --purge remove <TOÀN BỘ danh
# sách>` trong 1 GIAO DỊCH DUY NHẤT — chỉ cần 1 gói "Unable to locate
# package" là CẢ LỆNH trả về exit code 100. Đây chính xác là lỗi "Package
# Manager error" / "Installation Failed" ở bước Finish.
#
# Fix: dò đúng gói nào đang THỰC SỰ cài trong chroot (dpkg-query -W), chỉ
# ghi các gói đó vào operations[0].remove — giữ nguyên "backend: apt" và
# cấu trúc "operations:" để module packages vẫn nhận diện đúng job.
mkdir -p /etc/calamares/modules
CANDIDATE_LIVE_PKGS="live-boot live-boot-doc live-config live-config-doc live-config-systemd live-tools live-task-localisation live-task-recommended calamares calamares-settings-debian"
INSTALLED_LIVE_PKGS=""
for p in $CANDIDATE_LIVE_PKGS; do
  if dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "^install ok installed$"; then
    INSTALLED_LIVE_PKGS="$INSTALLED_LIVE_PKGS $p"
  fi
done

{
  echo "backend: apt"
  echo ""
  echo "operations:"
  if [ -n "$INSTALLED_LIVE_PKGS" ]; then
    echo "  - remove:"
    for p in $INSTALLED_LIVE_PKGS; do
      echo "      - '$p'"
    done
  else
    echo "  []"
  fi
} > /etc/calamares/modules/packages.conf

echo "packages.conf (Calamares) sẽ purge:${INSTALLED_LIVE_PKGS:-  (không gói nào — operations rỗng)}"
cat /etc/calamares/modules/packages.conf

# BUG CŨ: dòng apt-get install ở trên đôi khi trả về exit code 0 ("thành
# công") nhưng KHÔNG thực sự để lại /boot/vmlinuz-*  và /boot/initrd.img-*
# (ví dụ do postinst của gói kernel lỗi ngầm trong chroot, hoặc bị package
# khác purge/động tới sau đó). Vì desktop.sh set -e không bắt được trường
# hợp "exit 0 nhưng thiếu file", lỗi chỉ lộ ra rất trễ ở iso.sh (khi
# `sudo ls -t .../vmlinuz-*` trả rỗng) với thông báo cryptic
# "cp: cannot stat ''" — lúc đó DE/toàn bộ rootfs đã cài xong, tốn hết thời
# gian build mới biết. Kiểm tra ngay tại đây, fail sớm kèm thông tin debug
# đầy đủ, để biết chính xác nguyên nhân (mất mạng giữa chừng, hết dung
# lượng đĩa, tên gói kernel sai cho distro/version này...).
echo "===== Kiểm tra kernel image đã thực sự có trong /boot ====="
if ! ls /boot/vmlinuz-* >/dev/null 2>&1 || ! ls /boot/initrd.img-* >/dev/null 2>&1; then
  echo "LỖI: apt-get install kernel báo 'thành công' nhưng /boot không có" >&2
  echo "vmlinuz-*/initrd.img-* — ISO sẽ không boot được nếu tiếp tục." >&2
  echo "--- Debug info ---" >&2
  echo "Dung lượng đĩa còn lại:" >&2
  df -h / >&2
  echo "Các gói linux-image* đã cài (dpkg):" >&2
  dpkg -l 'linux-image*' 2>&1 >&2 || true
  echo "Nội dung /boot:" >&2
  ls -la /boot >&2 || true
  exit 1
fi
echo "OK: tìm thấy $(ls /boot/vmlinuz-* | head -n1) và $(ls /boot/initrd.img-* | head -n1)"

# Cấu hình kernel boot của hệ thống ĐÃ CÀI. Calamares chạy update-grub trên
# target, vì vậy chỉ sửa grub.cfg của ISO là chưa đủ. Luôn giữ splash + KMS
# và cho phép GRUB dùng framebuffer hiện tại để Plymouth có nền đồ hoạ ổn định.
mkdir -p /etc/default
if [ -f /etc/default/grub ]; then
  sed -i -E 's#^GRUB_CMDLINE_LINUX_DEFAULT=.*#GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"#' /etc/default/grub
else
  cat > /etc/default/grub <<'GRUBEOF'
GRUB_DEFAULT=0
GRUB_TIMEOUT=5
GRUB_DISTRIBUTOR="Hyggshi OS"
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
GRUB_CMDLINE_LINUX=""
GRUB_GFXPAYLOAD_LINUX=auto
GRUBEOF
fi
grep -q '^GRUB_GFXPAYLOAD_LINUX=' /etc/default/grub || echo 'GRUB_GFXPAYLOAD_LINUX=auto' >> /etc/default/grub

# Khóa gói kernel thật sự (linux-image-X.Y.Z-generic, linux-modules-*,
# thường bị apt đánh dấu "auto-installed" vì chỉ là dependency của
# metapackage linux-image-generic) để KHÔNG BAO GIỜ bị autoremove động tới.
#
# BUG CŨ: bản trước dùng `dpkg -l 'pattern1' 'pattern2' | awk` — nếu MỘT
# trong hai pattern không khớp gói nào (vd hệ chỉ có "-generic", không có
# "-amd64"), `dpkg -l` trả về exit code khác 0 cho toàn bộ lệnh, có thể làm
# mất luôn phần output của pattern còn lại tuỳ phiên bản dpkg -> apt-mark
# nhận danh sách rỗng -> KHÔNG bảo vệ được gì -> autoremove xoá mất kernel
# thật (đúng triệu chứng: /boot rỗng dù build.sh/desktop.sh không báo lỗi).
# Fix: dùng `dpkg-query -W` (ổn định hơn, không bị lỗi kiểu này) để liệt kê
# TOÀN BỘ gói liên quan tới kernel đang cài (image/modules/headers), và
# dùng `apt-mark hold` thay vì chỉ `manual` — hold là mức bảo vệ mạnh nhất,
# apt sẽ không bao giờ remove/upgrade gói đã hold bất kể lý do gì.
KERNEL_PKGS=$(dpkg-query -W -f='${Package}\n' 2>/dev/null \
  | grep -E '^linux-(image|modules|headers)-' || true)
if [ -n "$KERNEL_PKGS" ]; then
  echo "Khóa các gói kernel sau khỏi autoremove/upgrade (apt-mark hold):"
  echo "$KERNEL_PKGS"
  echo "$KERNEL_PKGS" | xargs apt-mark hold
else
  echo "CẢNH BÁO: không tìm thấy gói linux-image-*/linux-modules-*/linux-headers-* nào đã cài — kiểm tra lại bước cài kernel ở trên." >&2
fi

echo "===== Firmware / driver phần cứng (wifi, GPU, virtio...) ====="
# Cài firmware + các module đồ hoạ/network phổ biến thay vì chỉ cài
# linux-firmware/firmware-linux ở mức tối thiểu. Quan trọng: firmware phải
# thực sự được cài vào ROOTFS và initramfs phải được rebuild SAU CÙNG; nếu chỉ
# cài package mà giữ initrd cũ thì Plymouth/KMS có thể vẫn boot bằng fallback
# và máy thật có thể mất Wi-Fi/GPU firmware.
if [ "$BASE_DISTRO" = "debian" ]; then
  if [ "$DE" = "fluxbox" ] || [ "$DE" = "flex" ]; then
    # Hyggshi OS Flex Edition (Slax-style): Tối ưu dung lượng ISO ~790MB, chỉ giữ firmware PC/laptop thiết yếu
    DEBIAN_FW_PKGS="
      firmware-linux-free
      firmware-misc-nonfree
      firmware-realtek
      firmware-iwlwifi
      firmware-atheros
      firmware-brcm80211
      firmware-mediatek
      firmware-amd-graphics
      firmware-intel-sound
      firmware-sof-signed
      firmware-ralink
      firmware-ath9k-htc
      firmware-zd1211
    "
  else
    DEBIAN_FW_PKGS="
      firmware-linux-free
      firmware-misc-nonfree
      firmware-realtek
      firmware-iwlwifi
      firmware-atheros
      firmware-brcm80211
      firmware-mediatek
      firmware-libertas
      firmware-amd-graphics
      firmware-intel-sound
      firmware-sof-signed
      firmware-qcom
      firmware-qcom-soc
      firmware-nvidia-gsp
      firmware-ralink
      firmware-ath9k-htc
      firmware-zd1211
      firmware-marvell
      firmware-ti-connectivity
      firmware-bnx2
      firmware-bnx2x
    "
  fi
  # intel-microcode và amd64-microcode chỉ có trên kiến trúc x86/amd64,
  # không tồn tại trong repo arm64 — chỉ thêm khi build cho amd64.
  if [ "${ARCH:-amd64}" != "arm64" ]; then
    DEBIAN_FW_PKGS="$DEBIAN_FW_PKGS
    intel-microcode
    amd64-microcode
    "
  fi
  FW_AVAILABLE=""
  for pkg in $DEBIAN_FW_PKGS; do
    # Dùng apt-cache show + kiểm tra architecture để đảm bảo gói thực sự
    # có thể cài được trong chroot hiện tại (tránh false-positive khi host
    # runner vẫn là amd64 nhưng chroot là arm64).
    if apt-cache show "$pkg" 2>/dev/null | grep -q "^Architecture:.*\(all\|$(dpkg --print-architecture)\)"; then
      FW_AVAILABLE="$FW_AVAILABLE $pkg"
    elif apt-cache show "$pkg" >/dev/null 2>&1; then
      # Gói tồn tại trong metadata nhưng architecture không khớp — bỏ qua.
      echo "FW: bỏ qua $pkg (kiến trúc không phù hợp với $(dpkg --print-architecture))."
    else
      echo "FW: bỏ qua $pkg (không có trong repo suite hiện tại)."
    fi
  done
  apt-get install -y $FW_AVAILABLE
else
  # Ubuntu/Mint: linux-firmware là gói firmware chính; linux-modules-extra
  # chứa nhiều driver Wi-Fi/GPU/USB không nằm trong image tối thiểu.
  apt-get install -y linux-firmware
  KERNEL_FLAVOUR=$(dpkg-query -W -f='${Package}\n' 'linux-image-*-generic' 'linux-image-*-lowlatency' 2>/dev/null \
    | sed -E 's/^linux-image-[0-9.]+-[0-9]+-//' | sort -u | head -n1 || true)
  : "${KERNEL_FLAVOUR:=generic}"
  apt-get install -y "linux-modules-extra-${KERNEL_FLAVOUR}" || \
    apt-get install -y linux-modules-extra-generic || \
    echo "CẢNH BÁO: không cài được linux-modules-extra-* — một số driver ngoài kernel core có thể thiếu." >&2
fi

# Driver Xorg/Mesa cho máy thật và QEMU (virtio-gpu). Không cài NVIDIA
# proprietary mặc định; nouveau + Mesa an toàn hơn cho ISO dùng chung.
GPU_PKGS="
  mesa-vulkan-drivers
  libgl1-mesa-dri
  libegl1-mesa
  libglx-mesa0
  xserver-xorg-video-amdgpu
  xserver-xorg-video-intel
  xserver-xorg-video-nouveau
  xserver-xorg-video-fbdev
"
GPU_AVAILABLE=""
for pkg in $GPU_PKGS; do
  if apt-cache show "$pkg" >/dev/null 2>&1; then
    GPU_AVAILABLE="$GPU_AVAILABLE $pkg"
  fi
done
apt-get install -y $GPU_AVAILABLE || true

# Các module KMS/virtio cần có trong initramfs để Plymouth có framebuffer/KMS
# thay vì rơi vào màn hình đen. MODULES=most cũng bảo đảm initramfs không bị
# tối giản quá mức sau khi Calamares cài hệ thống.
mkdir -p /etc/initramfs-tools
cat > /etc/initramfs-tools/conf.d/hyggshi-kms <<'EOF'
MODULES=most
EOF
touch /etc/initramfs-tools/modules
for mod in i915 amdgpu nouveau virtio_gpu virtio_pci drm drm_kms_helper e1000e r8169; do
  grep -qxF "$mod" /etc/initramfs-tools/modules || echo "$mod" >> /etc/initramfs-tools/modules
done

# Build a small helper so a newly installed system can regenerate firmware/KMS
# initramfs after a kernel or firmware update as well.
cat > /usr/local/sbin/hyggshi-refresh-initramfs <<'EOF'
#!/bin/sh
set -eu
if command -v update-initramfs >/dev/null 2>&1; then
  update-initramfs -u -k all
fi
EOF
chmod 0755 /usr/local/sbin/hyggshi-refresh-initramfs

# Rebuild NOW, after firmware + drivers + Plymouth have been installed.
echo "===== Rebuild initramfs sau khi cài firmware/driver ====="
update-initramfs -u -k all

# Bảo đảm NetworkManager được bật khi boot hệ thống đã cài. Trong chroot
# không start daemon, chỉ tạo symlink enable; Calamares sau đó giữ nguyên
# trạng thái này trên target.
if command -v systemctl >/dev/null 2>&1; then
  systemctl enable NetworkManager 2>/dev/null || systemctl enable NetworkManager.service 2>/dev/null || true
fi

# Ubuntu/Mint (noble) ship /usr/lib/NetworkManager/conf.d/
# 10-globally-managed-devices.conf với "unmanaged-devices=*,except:type:wifi,..."
# — NetworkManager KHÔNG quản lý Ethernet (việc đó dành cho netplan/ubuntu-
# desktop). Bản build debootstrap không có cấu hình netplan nên Ethernet/VM
# NIC hiện "unmanaged" trong nmcli, link DOWN, không có IP/DNS.
# File cùng tên trong /etc/NetworkManager/conf.d (rỗng) che file của /usr/lib,
# nên NetworkManager quản lý mọi thiết bị. Vô hại trên Debian (không có file
# gốc để che).
mkdir -p /etc/NetworkManager/conf.d
: > /etc/NetworkManager/conf.d/10-globally-managed-devices.conf
# Nếu netplan có mặt, trỏ renderer về NetworkManager để netplan không tạo cấu
# hình networkd/unmanaged đè lên.
if command -v netplan >/dev/null 2>&1 || [ -d /etc/netplan ]; then
  mkdir -p /etc/netplan
  cat > /etc/netplan/01-network-manager-all.yaml <<'NETPLAN'
network:
  version: 2
  renderer: NetworkManager
NETPLAN
  chmod 600 /etc/netplan/01-network-manager-all.yaml
fi

echo "===== Bluetooth + tiện ích quản lý mạng không dây (mọi distro) ====="
# bluez (daemon/stack Bluetooth thật sự) trước giờ KHÔNG được cài ở đâu
# trong toàn bộ build — mục "Bluetooth Manager" hiện trong menu (do
# task-*-desktop kéo theo GUI applet) nhưng bấm vào không thấy adapter/
# thiết bị nào vì thiếu hẳn bluetoothd phía sau. blueman là applet GUI
# dùng chung được cho XFCE/Cinnamon/MATE/LXQt (khác panel riêng của từng
# DE). rfkill để tự bỏ soft-block wifi/bluetooth (khá nhiều máy/VM boot
# lên với card bị soft-block sẵn, wifi/bluetooth hiện trong danh sách
# nhưng không bật được tới khi rfkill unblock). wireless-tools/iw + 
# wpasupplicant khai báo tường minh dù network-manager thường tự kéo theo,
# để không phụ thuộc ngầm vào Recommends (một số build tắt Recommends).
apt-get install -y bluez bluez-obexd blueman rfkill wireless-tools iw wpasupplicant || \
  echo "CẢNH BÁO: thiếu ít nhất 1 gói bluetooth/wifi ở trên — kiểm tra log apt phía trên." >&2

# Bật bluetooth service (một số distro không auto-enable) + unblock rfkill
# ngay trong chroot cho session đầu tiên; systemctl trong chroot chỉ ghi
# symlink enable, không start được service thật (không có PID 1 thật) nên
# không cần chạy `systemctl start`, chỉ enable là đủ để boot thật tự bật.
if command -v systemctl > /dev/null 2>&1; then
  systemctl enable bluetooth 2>/dev/null || true
fi
mkdir -p /etc/systemd/system/multi-user.target.wants
cat <<'RFKILLEOF' > /usr/local/bin/hyggshi-rfkill-unblock.sh
#!/bin/sh
# Hyggshi OS — tự unblock wifi/bluetooth mỗi lần boot, phòng trường hợp
# firmware/BIOS soft-block sẵn (rfkill list hiện "Soft blocked: yes").
command -v rfkill >/dev/null 2>&1 && rfkill unblock all 2>/dev/null || true
exit 0
RFKILLEOF
chmod 0755 /usr/local/bin/hyggshi-rfkill-unblock.sh
cat <<'RFKILLSVC' > /etc/systemd/system/hyggshi-rfkill-unblock.service
[Unit]
Description=Hyggshi OS - unblock wifi/bluetooth rfkill at boot
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/hyggshi-rfkill-unblock.sh

[Install]
WantedBy=multi-user.target
RFKILLSVC
if command -v systemctl > /dev/null 2>&1; then
  systemctl enable hyggshi-rfkill-unblock.service 2>/dev/null || true
fi

# hostname
echo "$OS_HOSTNAME" > /etc/hostname
echo "127.0.1.1 $OS_HOSTNAME" >> /etc/hosts

# timezone
ln -sf "/usr/share/zoneinfo/$OS_TIMEZONE" /etc/localtime
dpkg-reconfigure -f noninteractive tzdata || true

case "$DE" in
  hde)
    echo "===== Cài đặt HDE (Hyggshi Desktop Environment) từ NexWM ====="
    apt-get install -y lightdm lightdm-gtk-greeter xorg x11-xserver-utils \
      network-manager-gnome git build-essential pkg-config \
      libgtk-3-dev libwnck-3-dev libxi-dev libxrandr-dev libx11-dev \
      libgtk-layer-shell-dev libwayland-dev wayland-protocols libxcb1-dev \
      metacity dbus dbus-x11 adwaita-icon-theme librsvg2-common libglib2.0-bin \
      pulseaudio-utils power-profiles-daemon upower libnotify-bin 2>/dev/null || true

    apt-get install -y lxpolkit 2>/dev/null || apt-get install -y mate-polkit 2>/dev/null || apt-get install -y policykit-1-gnome 2>/dev/null || true

    if [ -f /tmp/build-nexwm.sh ]; then
      echo "===== Chạy /tmp/build-nexwm.sh (cài đặt HDE từ nguồn NexWM) ====="
      chmod +x /tmp/build-nexwm.sh
      HDE_DEFAULT_SESSION=true /tmp/build-nexwm.sh || echo "⚠️  build-nexwm.sh gặp lỗi, tiếp tục hoàn tất các bước cấu hình khác."
    fi
    ;;

  fluxbox|flex)
    echo "===== Cài đặt Hyggshi OS Flex Edition (Slax-style: Fluxbox + Tint2 + PCManFM + Rofi + Picom + xterm) ====="
    # Cài đầy đủ Xorg drivers (fbdev + vesa) để tránh màn hình đen trong QEMU/VM; dùng --no-install-recommends để tối ưu dung lượng ISO
    apt-get install -y --no-install-recommends \
      fluxbox tint2 pcmanfm rofi picom xterm \
      xorg xserver-xorg xserver-xorg-core \
      xserver-xorg-input-all xserver-xorg-video-all \
      xserver-xorg-video-fbdev xserver-xorg-video-vesa \
      x11-xserver-utils x11-utils \
      lightdm lightdm-gtk-greeter lightdm-gtk-greeter-settings \
      menu lxpolkit feh dbus-x11 \
      network-manager-gnome pasystray gsimplecal \
      dunst libnotify-bin udiskie light-locker i3lock \
      scrot xclip brightnessctl playerctl numlockx htop \
      arandr lxappearance pavucontrol blueman dex xdg-user-dirs \
      fonts-noto-core fonts-noto-color-emoji papirus-icon-theme \
      at-spi2-core libglib2.0-bin 2>/dev/null || \
    apt-get install -y --no-install-recommends \
      fluxbox tint2 pcmanfm rofi picom xterm \
      xorg xserver-xorg xserver-xorg-input-all \
      xserver-xorg-video-fbdev xserver-xorg-video-vesa \
      x11-xserver-utils lightdm lightdm-gtk-greeter \
      menu lxpolkit feh dbus-x11 pasystray gsimplecal \
      dunst libnotify-bin udiskie light-locker i3lock \
      scrot xclip brightnessctl playerctl numlockx htop \
      arandr lxappearance pavucontrol blueman dex xdg-user-dirs \
      fonts-noto-core fonts-noto-color-emoji papirus-icon-theme

    if [ -f /tmp/desktop-fluxbox.sh ]; then
      echo "===== Chạy /tmp/desktop-fluxbox.sh (cấu hình môi trường Flex Edition) ====="
      chmod +x /tmp/desktop-fluxbox.sh
      /tmp/desktop-fluxbox.sh || echo "⚠️  desktop-fluxbox.sh gặp lỗi, tiếp tục hoàn tất các bước cấu hình khác."
    fi
    ;;

  kde)
    apt-get install -y kde-plasma-desktop plasma-workspace sddm \
      plasma-nm bluedevil kde-config-sddm dolphin konsole || \
    apt-get install -y kde-plasma-desktop plasma-workspace sddm

    # bluedevil là applet Bluetooth NATIVE cho KDE Plasma systray — blueman
    # (cài chung mọi DE ở khối "Bluetooth + tiện ích quản lý mạng không dây"
    # phía dưới) là app GTK, không tích hợp đúng chuẩn vào Plasma systray.
    # Nếu bluedevil không cài được (thiếu trên mirror/version nào đó), vẫn
    # còn blueman làm fallback — không cần thêm gì, vì blueman đã cài global.
    if ! dpkg -l bluedevil 2>/dev/null | grep -q '^ii'; then
      echo "CẢNH BÁO: bluedevil không cài được trên KDE — Bluetooth sẽ dùng blueman (GTK) làm fallback, có thể không tích hợp đẹp vào Plasma systray." >&2
    fi

    # plasma-nm cần plasma-workspace's kded module để tự hiện icon trong
    # systray ngay từ session đầu — đảm bảo kded5/kded6 (tuỳ Plasma version)
    # có mặt, thường đã là dependency của plasma-workspace nhưng khai rõ
    # để không phụ thuộc ngầm vào Recommends.
    apt-get install -y --no-install-recommends kded5 2>/dev/null || \
    apt-get install -y --no-install-recommends kded6 2>/dev/null || true
    ;;

  lxqt)
    # SDDM dùng chung cơ chế autologin session=lxqt bên dưới.
    # Cài đặt trọn bộ môi trường desktop LXQt và ứng dụng NATIVE của LXQt:
    # - Terminal: qterminal (thay vì xterm hay konsole của KDE)
    # - File Manager: pcmanfm-qt (thay vì dolphin của KDE)
    # - Text Editor: featherpad (thay vì kate/kwrite của KDE)
    # - Image Viewer: lximage-qt (thay vì gwenview của KDE)
    # - Archive Manager: lxqt-archiver (thay vì ark của KDE)
    # - Volume Control: pavucontrol-qt (thay vì kmix/plasma-pa của KDE)
    # - Task/Process Manager: qps (thay vì ksysguard/plasma-systemmonitor)
    # - Screenshot: screengrab (thay vì spectacle của KDE)
    # - Window Manager & Config: openbox obconf-qt
    # - Core & System: lxqt-powermanagement lxqt-notificationd lxqt-runner lxqt-policykit lxqt-sudo lxqt-admin lxqt-about lxqt-globalkeys lxqt-qtplugin
    # - Network: network-manager-gnome (cung cấp nm-applet, LXQt không có
    #   applet mạng riêng của mình, đây là lựa chọn chuẩn cho LXQt/XFCE)
    apt-get install -y lxqt lxqt-core sddm lxqt-config lxqt-panel lxqt-session \
      pcmanfm-qt qterminal featherpad lximage-qt lxqt-archiver pavucontrol-qt \
      qps screengrab openbox obconf-qt lxqt-powermanagement lxqt-notificationd \
      lxqt-runner lxqt-policykit lxqt-sudo lxqt-admin lxqt-about lxqt-globalkeys \
      lxqt-qtplugin network-manager-gnome || \
    apt-get install -y lxqt sddm lxqt-config lxqt-panel lxqt-session \
      pcmanfm-qt qterminal featherpad lximage-qt openbox obconf-qt \
      network-manager-gnome

    # ===== nm-applet + blueman-applet: tự chạy cùng session LXQt =====
    # network-manager-gnome cung cấp binary nm-applet nhưng KHÔNG tự thêm
    # entry autostart cho panel LXQt (autostart .desktop của gói này thường
    # chỉ định OnlyShowIn=GNOME;Unity; — không liệt kê LXQt). blueman tương
    # tự, autostart mặc định của nó thường target XFCE/GNOME/MATE. Không có
    # 2 file .desktop này, applet không tự hiện lên dù binary đã cài đủ.
    mkdir -p /etc/xdg/autostart
    cat <<'NMEOF' > /etc/xdg/autostart/hyggshi-nm-applet-lxqt.desktop
[Desktop Entry]
Type=Application
Name=Network Manager Applet
Comment=Manage Wi-Fi/network connections from the LXQt panel
Exec=nm-applet
Icon=nm-device-wireless
OnlyShowIn=LXQt;
X-GNOME-Autostart-enabled=true
NoDisplay=true
NMEOF
    cat <<'BLUEEOF' > /etc/xdg/autostart/hyggshi-blueman-applet-lxqt.desktop
[Desktop Entry]
Type=Application
Name=Blueman Applet
Comment=Manage Bluetooth devices from the LXQt panel
Exec=blueman-applet
Icon=blueman
OnlyShowIn=LXQt;
X-GNOME-Autostart-enabled=true
NoDisplay=true
BLUEEOF
    chmod 644 /etc/xdg/autostart/hyggshi-nm-applet-lxqt.desktop \
               /etc/xdg/autostart/hyggshi-blueman-applet-lxqt.desktop
    echo "OK: đã ghi autostart nm-applet + blueman-applet cho LXQt panel."

    # Thiết lập default application MIME associations chuẩn cho các app LXQt
    mkdir -p /etc/xdg
    cat <<'LXQTMIMEOF' > /etc/xdg/mimeapps.list
[Default Applications]
inode/directory=pcmanfm-qt.desktop
text/plain=featherpad.desktop
image/png=lximage-qt.desktop
image/jpeg=lximage-qt.desktop
image/gif=lximage-qt.desktop
image/bmp=lximage-qt.desktop
image/svg+xml=lximage-qt.desktop
application/zip=lxqt-archiver.desktop
application/x-tar=lxqt-archiver.desktop
application/x-compressed-tar=lxqt-archiver.desktop
application/x-bzip-compressed-tar=lxqt-archiver.desktop
application/x-xz-compressed-tar=lxqt-archiver.desktop
application/x-7z-compressed=lxqt-archiver.desktop
application/x-rar=lxqt-archiver.desktop
x-scheme-handler/terminal=qterminal.desktop
LXQTMIMEOF
    mkdir -p /etc/skel/.config
    cp -f /etc/xdg/mimeapps.list /etc/skel/.config/mimeapps.list

    # icon theme theo lựa chọn — LXQt vẫn dùng icon theme GTK/Qt chung như XFCE
    case "$ICON_THEME" in
      numix)   apt-get install -y numix-icon-theme ;;
      breeze)  apt-get install -y breeze-icon-theme ;;
      adwaita) apt-get install -y adwaita-icon-theme ;;
      tela)
        apt-get install -y git > /dev/null 2>&1 || true
        if git clone --depth=1 https://github.com/vinceliuice/Tela-icon-theme.git /tmp/Tela-icon-theme; then
          /tmp/Tela-icon-theme/install.sh -d /usr/share/icons \
            || echo "⚠️  Cài Tela icon theme thất bại — giữ icon mặc định (Papirus)."
          rm -rf /tmp/Tela-icon-theme
        else
          echo "⚠️  Clone Tela-icon-theme thất bại — bỏ qua, giữ icon mặc định (Papirus)."
        fi
        ;;
      hyggshi)
        # Hyggshi-Icons kế thừa Papirus cho phần icon còn lại.
        apt-get install -y papirus-icon-theme
        install_hyggshi_icons || echo "⚠️  Hyggshi-Icons lỗi — giữ Papirus."
        ;;
      *)       apt-get install -y papirus-icon-theme ;;
    esac
    ;;

  gnome)
    # gnome-session cần cho phiên GNOME thật (không chỉ gnome-shell trần);
    # gdm3 là display manager mặc định của GNOME (autologin cấu hình riêng bên dưới).
    # gnome-control-center cung cấp Cài đặt hệ thống (Settings) của GNOME.
    apt-get install -y gnome-session gnome-shell gdm3 gnome-terminal \
      nautilus gnome-tweaks gnome-control-center
    ;;

  mate)
    apt-get install -y mate-desktop-environment lightdm lightdm-gtk-greeter
    ;;

  cinnamon)
    # Luôn kéo FULL Cinnamon qua metapackage, không tự chọn từng gói con lẻ
    # (cinnamon-core, nemo, cjs, muffin... riêng lẻ) — vì nếu 1 gói lẻ nào
    # đó lỗi/thiếu, hệ thống dễ thiếu app quan trọng mà không biết ngay lúc
    # build. cinnamon-desktop-environment là metapackage "full desktop with
    # extra components" có trên cả Debian lẫn Ubuntu (universe). Fallback
    # theo thứ tự nếu tên gói không có: task-cinnamon-desktop (task package
    # của tasksel, cũng kéo đủ cinnamon-desktop-environment) -> cinnamon-core
    # (chỉ desktop lõi, không kèm app phụ trợ — phương án cuối để build không
    # fail hoàn toàn nếu 2 lựa chọn trên đều không có trong repo/mirror).
    # Cinnamon dùng slick-greeter (greeter chính thức của Linux Mint /
    # Ubuntu Cinnamon, giao diện khác hẳn lightdm-gtk-greeter của XFCE/MATE).
    # Fallback về lightdm-gtk-greeter nếu slick-greeter không có trên mirror.
    apt-get install -y cinnamon-desktop-environment lightdm slick-greeter || \
    apt-get install -y cinnamon-desktop-environment lightdm lightdm-gtk-greeter || \
    apt-get install -y task-cinnamon-desktop lightdm slick-greeter || \
    apt-get install -y task-cinnamon-desktop lightdm lightdm-gtk-greeter || \
    { echo "CẢNH BÁO: cinnamon-desktop-environment/task-cinnamon-desktop không cài được — fallback cinnamon-core (thiếu một số app phụ trợ so với bản full)." >&2; \
      apt-get install -y cinnamon-core lightdm slick-greeter 2>/dev/null || \
      apt-get install -y cinnamon-core lightdm lightdm-gtk-greeter; }

    echo "===== Theme Cinnamon: GTK/Shell Orchis, Icons Tela, Cursor Bibata ====="
    apt-get install -y git curl sassc libglib2.0-dev-bin > /dev/null 2>&1 || true

    # Orchis: cùng 1 repo cài cả GTK theme lẫn Cinnamon shell theme (--tweaks
    # compact chỉ để bớt bo góc quá to trên panel nhỏ, có thể bỏ nếu không thích).
    if git clone --depth=1 https://github.com/vinceliuice/Orchis-theme.git /tmp/Orchis-theme; then
      /tmp/Orchis-theme/install.sh --tweaks compact -d /usr/share/themes \
        || echo "⚠️  Cài Orchis theme thất bại — giữ theme mặc định."
      rm -rf /tmp/Orchis-theme
    else
      echo "⚠️  Clone Orchis-theme thất bại (mạng/rate-limit) — bỏ qua, giữ theme mặc định."
    fi

    # Tela icon theme
    if git clone --depth=1 https://github.com/vinceliuice/Tela-icon-theme.git /tmp/Tela-icon-theme; then
      /tmp/Tela-icon-theme/install.sh -d /usr/share/icons \
        || echo "⚠️  Cài Tela icon theme thất bại — giữ icon mặc định."
      rm -rf /tmp/Tela-icon-theme
    else
      echo "⚠️  Clone Tela-icon-theme thất bại — bỏ qua, giữ icon mặc định."
    fi

    # Bibata cursor theme — tải bản release .tar.xz build sẵn, không cần build
    # từ source (nhanh hơn nhiều so với clone repo + npm build).
    BIBATA_VER=$(curl -fsSL https://api.github.com/repos/ful1e5/Bibata_Cursor/releases/latest \
      | grep -m1 '"tag_name"' | cut -d'"' -f4)
    if [ -n "$BIBATA_VER" ] && curl -fsSL -o /tmp/bibata.tar.xz \
        "https://github.com/ful1e5/Bibata_Cursor/releases/download/${BIBATA_VER}/Bibata-Modern-Classic.tar.xz"; then
      mkdir -p /usr/share/icons
      tar -xf /tmp/bibata.tar.xz -C /usr/share/icons
      rm -f /tmp/bibata.tar.xz
      echo "OK: đã cài Bibata-Modern-Classic ($BIBATA_VER)"
    else
      echo "⚠️  Tải Bibata cursor thất bại (mạng/rate-limit) — giữ cursor mặc định."
    fi

    command -v gtk-update-icon-cache > /dev/null 2>&1 \
      && gtk-update-icon-cache -f /usr/share/icons/Tela 2>/dev/null || true

    # Icon theme mặc định của Cinnamon: Hyggshi-Icons khi ICON_THEME=hyggshi
    # (mặc định trên Linux Mint), ngược lại giữ Tela như cũ.
    CINNAMON_ICON_THEME="Tela"
    if [ "$ICON_THEME" = "hyggshi" ]; then
      if install_hyggshi_icons; then
        CINNAMON_ICON_THEME="Hyggshi-Icons"
      else
        echo "⚠️  Hyggshi-Icons không cài được — Cinnamon dùng Tela."
      fi
    fi
    export CINNAMON_ICON_THEME

    # ===== Hyggshi-Light / Hyggshi-Dark (theme riêng của Hyggshi OS) =====
    # Nguồn: /tmp/theme/Hyggshi-Light|Hyggshi-Dark, được yml stage từ
    # iso-config/theme/ (xem "Copy scripts vào chroot"). Đây chính là 2
    # theme mà config.ini khai qua filetheme()/copy-to-add-theme (filecopy())
    # — trước đây KHÔNG CÓ đoạn nào trong desktop.sh đọc/copy chúng, nên
    # chúng không hề xuất hiện trong Cinnamon Settings dù build pass.
    HYGGSHI_DEFAULT_GTK_THEME="Orchis"  # fallback nếu cả 2 theme Hyggshi đều tắt/lỗi
    if [ -d /tmp/theme ]; then
      mkdir -p /usr/share/themes
      for t in Hyggshi-Light Hyggshi-Dark; do
        if [ -d "/tmp/theme/$t" ]; then
          rm -rf "/usr/share/themes/$t"
          cp -r "/tmp/theme/$t" "/usr/share/themes/$t"
          echo "OK: đã cài theme $t vào /usr/share/themes/"
        else
          echo "⚠️  /tmp/theme/$t không tồn tại — bỏ qua (kiểm tra iso-config/theme/$t trong repo)."
        fi
      done

      # theme-light-enabled/theme-dark-enabled trong config.ini quyết định
      # theme nào làm MẶC ĐỊNH hệ thống (đọc trực tiếp qua python3, tránh
      # thêm phụ thuộc jq). Nếu cả 2 đều false/thiếu -> giữ Orchis như cũ,
      # không phá hành vi hiện có.
      if [ -f /tmp/hcl-resolved.json ] && command -v python3 >/dev/null 2>&1; then
        HYGGSHI_ACTIVE_THEME=$(python3 -c "
import json
try:
    d = json.load(open('/tmp/hcl-resolved.json'))
except Exception:
    print('')
    raise SystemExit
groups = d.get('package_groups', {})
flat = {}
for kv in groups.values():
    flat.update(kv)
if flat.get('theme-light-enabled') is True:
    print('Hyggshi-Light')
elif flat.get('theme-dark-enabled') is True:
    print('Hyggshi-Dark')
else:
    print('')
" 2>/dev/null || true)
        if [ -n "$HYGGSHI_ACTIVE_THEME" ] && [ -d "/usr/share/themes/$HYGGSHI_ACTIVE_THEME" ]; then
          HYGGSHI_DEFAULT_GTK_THEME="$HYGGSHI_ACTIVE_THEME"
          echo "OK: theme mặc định theo config.ini = $HYGGSHI_DEFAULT_GTK_THEME"
        fi
      fi
    else
      echo "⚠️  /tmp/theme không tồn tại — bỏ qua cài Hyggshi-Light/Hyggshi-Dark, giữ Orchis mặc định."
    fi

    # Đặt làm mặc định qua dconf system-db — áp dụng cho MỌI user tạo sau này
    # (kể cả user do Calamares tạo lúc cài thật), không chỉ user live-session.
    mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
    cat <<EOF > /etc/dconf/profile/user
user-db:user
system-db:local
EOF
    cat <<EOF > /etc/dconf/db/local.d/01-hyggshi-theme
[org/cinnamon/desktop/interface]
gtk-theme='$HYGGSHI_DEFAULT_GTK_THEME'
icon-theme='$CINNAMON_ICON_THEME'
cursor-theme='Bibata-Modern-Classic'

[org/cinnamon/desktop/wm/preferences]
theme='$HYGGSHI_DEFAULT_GTK_THEME'

[org/cinnamon/theme]
name='$HYGGSHI_DEFAULT_GTK_THEME'

# Hyggshi OS wallpaper mặc định cho Cinnamon. Đây là system default,
# áp dụng cho user mới kể cả khi user chưa chạy Hyggshi Welcome.
[org/cinnamon/desktop/background]
picture-uri='file:///usr/share/backgrounds/hyggshi/Verdant-Valley.png'
picture-uri-dark='file:///usr/share/backgrounds/hyggshi/Verdant-Valley.png'
picture-options='zoom'
EOF

    # Linux Mint: dconf system-db ở trên không đủ chắc (nền desktop từng bị
    # đen, theme Mint vẫn thắng). Đặt thêm cùng giá trị ở tầng GSettings
    # schema bằng override "99_" (thắng override "90_" của Mint) để style
    # Hyggshi (theme + icon + cursor) luôn được áp ngay phiên đầu tiên.
    if [ "$BASE_DISTRO" = "linuxmint" ]; then
      cat <<EOF > /usr/share/glib-2.0/schemas/99_hyggshi-theme.gschema.override
[org.cinnamon.desktop.interface]
gtk-theme='$HYGGSHI_DEFAULT_GTK_THEME'
icon-theme='$CINNAMON_ICON_THEME'
cursor-theme='Bibata-Modern-Classic'

[org.cinnamon.desktop.wm.preferences]
theme='$HYGGSHI_DEFAULT_GTK_THEME'

[org.cinnamon.theme]
name='$HYGGSHI_DEFAULT_GTK_THEME'
EOF
      glib-compile-schemas /usr/share/glib-2.0/schemas \
        && echo "OK: schema override style Hyggshi ($HYGGSHI_DEFAULT_GTK_THEME / $CINNAMON_ICON_THEME)" \
        || echo "⚠️  glib-compile-schemas lỗi — chỉ còn dconf system-db."
    fi

    # Seed an intentional, fixed workspace layout for new users. Values live
    # in config.ini so the workspace setup stays editable with the rest of HCL.
    python3 - <<'PY'
import json
from pathlib import Path

config_path = Path('/tmp/hcl-resolved.json')
try:
    resolved = json.loads(config_path.read_text())
    config = resolved.get('base_profile', {}).get('config', {})
except (OSError, json.JSONDecodeError, AttributeError):
    config = {}

try:
    count = max(1, min(8, int(config.get('cinnamon-workspace-count', 4))))
except (TypeError, ValueError):
    count = 4

names = [str(config.get(f'cinnamon-workspace-name-{i}', f'{i:02d}'))
         for i in range(1, count + 1)]
def gvariant_string(value):
    escaped = (value.replace('\\', '\\\\')
                    .replace("'", "\\'")
                    .replace('\n', '\\n')
                    .replace('\r', '\\r'))
    return "'" + escaped + "'"

workspace_names = '[' + ', '.join(gvariant_string(name) for name in names) + ']'
Path('/etc/dconf/db/local.d/02-hyggshi-workspaces').write_text(
    '[org/cinnamon/desktop/wm/preferences]\n'
    f'num-workspaces={count}\n'
    f'workspace-names={workspace_names}\n\n'
    '[org/cinnamon/muffin]\n'
    'dynamic-workspaces=false\n'
)
PY
    dconf update || echo "⚠️  dconf update thất bại — có thể do chạy trong chroot thiếu D-Bus, kiểm tra lại lúc boot thật."

    # Calamares can create the installed user's dconf database from the live
    # session. A user database has higher priority than /etc/dconf/db/local,
    # so install a one-time first-login guard that explicitly applies Tela to
    # the newly installed Cinnamon user. It runs only once and then leaves the
    # user's later theme choices untouched.
    if [ -f /tmp/fix-cinnamon-tela-persistence.sh ]; then
      CINNAMON_ICON_THEME="$CINNAMON_ICON_THEME" bash /tmp/fix-cinnamon-tela-persistence.sh
    fi
    ;;

  *)
    # mặc định: xfce
    apt-get install -y task-xfce-desktop lightdm lightdm-gtk-greeter \
      xfce4-whiskermenu-plugin git libgtk-3-bin x11-xserver-utils \
      network-manager-gnome

    # icon theme theo lựa chọn
    case "$ICON_THEME" in
      numix)   apt-get install -y numix-icon-theme ;;
      breeze)  apt-get install -y breeze-icon-theme ;;
      adwaita) apt-get install -y adwaita-icon-theme ;;
      tela)
        # Tela không có gói .deb chính thức trên mirror Debian/Ubuntu — cài
        # từ source giống hệt cách nhánh "cinnamon" bên dưới đã làm, có
        # fallback rõ ràng nếu clone lỗi (mạng/rate-limit) thay vì để build
        # fail giữa chừng.
        apt-get install -y git > /dev/null 2>&1 || true
        if git clone --depth=1 https://github.com/vinceliuice/Tela-icon-theme.git /tmp/Tela-icon-theme; then
          /tmp/Tela-icon-theme/install.sh -d /usr/share/icons \
            || echo "⚠️  Cài Tela icon theme thất bại — giữ icon mặc định (Papirus)."
          rm -rf /tmp/Tela-icon-theme
        else
          echo "⚠️  Clone Tela-icon-theme thất bại — bỏ qua, giữ icon mặc định (Papirus)."
        fi
        ;;
      hyggshi)
        # Hyggshi-Icons kế thừa Papirus cho phần icon còn lại.
        apt-get install -y papirus-icon-theme
        install_hyggshi_icons || echo "⚠️  Hyggshi-Icons lỗi — giữ Papirus."
        ;;
      *)       apt-get install -y papirus-icon-theme ;;
    esac

    # GTK + XFWM4 theme Colloid (vinceliuice/Colloid-gtk-theme) — hiện đại,
    # góc bo tròn, tương phản rõ, thân thiện UX cho XFCE. Cài cả 2 biến thể
    # Colloid-Light và Colloid-Dark (gồm GTK2/3/4 + XFWM4) vào /usr/share/themes
    # để người dùng chuyển đổi Light/Dark trực tiếp trong Appearance & Window Manager.
    # Có fallback rõ ràng nếu clone/install lỗi để `set -e` không abort build.
    apt-get install -y --no-install-recommends git sassc gtk2-engines-murrine > /dev/null 2>&1 \
      || echo "⚠️  Không cài được deps build Colloid (sassc/gtk2-engines-murrine)."
    if git clone --depth=1 https://github.com/vinceliuice/Colloid-gtk-theme.git /tmp/Colloid-gtk-theme; then
      /tmp/Colloid-gtk-theme/install.sh -d /usr/share/themes --color light dark \
        || echo "⚠️  Cài Colloid GTK theme thất bại — giữ GTK theme mặc định."
      rm -rf /tmp/Colloid-gtk-theme
    else
      echo "⚠️  Clone Colloid-gtk-theme thất bại (mạng/rate-limit) — bỏ qua, giữ GTK theme mặc định."
    fi

    echo "===== Hyggshi Sound Shortcut (phím tắt âm thanh + OSD cho XFCE) ====="
    # Daemon C++ bắt XF86AudioRaiseVolume/LowerVolume/Mute qua XGrabKey,
    # điều khiển PipeWire/PulseAudio/ALSA và hiện OSD popup dark-theme.
    #
    # Binary được pre-build bởi CI từ
    # app-for-hyggshi/hyggshi-extensions-sound-shortcut/ và stage vào
    # /tmp/hyggshi-sound-shortcut trước khi desktop.sh chạy trong chroot
    # (xem bước stage trong .github/workflows/Build-Hyggshi-OS-ISO.yml).
    # Nếu không có binary pre-built, cài các deps và build từ source ngay
    # trong chroot (fallback — chậm hơn nhưng không làm fail build).
    #
    # Deps runtime: libxtst (XGrabKey), Qt5/6 Widgets — thường đã có vì
    # task-xfce-desktop kéo theo libqt5-default/libqt6-qpa-plugins.
    SOUND_SHORTCUT_BIN="/tmp/hyggshi-sound-shortcut"
    SOUND_SHORTCUT_INSTALL="/usr/local/bin/hyggshi-sound-shortcut"

    if [ -x "$SOUND_SHORTCUT_BIN" ]; then
      install -m 0755 "$SOUND_SHORTCUT_BIN" "$SOUND_SHORTCUT_INSTALL"
      echo "OK: đã cài binary hyggshi-sound-shortcut từ pre-built ($SOUND_SHORTCUT_BIN)."
    elif [ -x /tmp/sound-shortcut.sh ]; then
      echo "Chạy script cài đặt /tmp/sound-shortcut.sh..."
      SRC_DIR="/tmp/hyggshi-extensions-sound-shortcut" /tmp/sound-shortcut.sh || true
    elif [ -d /tmp/hyggshi-extensions-sound-shortcut ]; then
      # Fallback: build từ source trong chroot (cần Qt dev + X11 dev headers)
      echo "Binary pre-built không có — thử build từ source trong chroot (fallback)..."
      for pkg in cmake gcc g++ libx11-dev; do
        apt-get install -y --no-install-recommends "$pkg" 2>/dev/null || \
          echo "⚠️  Không cài được '$pkg' — build có thể thất bại." >&2
      done
      # Ưu tiên Qt6, fallback Qt5
      if apt-cache show qt6-base-dev >/dev/null 2>&1; then
        apt-get install -y --no-install-recommends qt6-base-dev 2>/dev/null || true
      else
        apt-get install -y --no-install-recommends qtbase5-dev 2>/dev/null || true
      fi
      BUILD_DIR=$(mktemp -d)
      if cmake -S /tmp/hyggshi-extensions-sound-shortcut -B "$BUILD_DIR" \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_INSTALL_PREFIX=/usr/local >/dev/null 2>&1 \
          && cmake --build "$BUILD_DIR" -j"$(nproc)" >/dev/null 2>&1; then
        cmake --install "$BUILD_DIR" >/dev/null 2>&1 || true
        echo "OK: hyggshi-sound-shortcut build + install từ source thành công."
      else
        echo "⚠️  Build hyggshi-sound-shortcut từ source thất bại — phím tắt âm thanh sẽ không hoạt động." >&2
      fi
      rm -rf "$BUILD_DIR"
    else
      echo "⚠️  Không có binary pre-built và không có source tại /tmp/hyggshi-extensions-sound-shortcut — bỏ qua cài hyggshi-sound-shortcut." >&2
    fi

    # Ghi autostart .desktop vào /etc/xdg/autostart/ để daemon tự chạy cùng
    # mọi session XFCE (kể cả user do Calamares tạo sau khi cài thật).
    if command -v hyggshi-sound-shortcut >/dev/null 2>&1 \
        || [ -x "$SOUND_SHORTCUT_INSTALL" ]; then
      mkdir -p /etc/xdg/autostart
      cat <<'SOUNDAUTOSTART' > /etc/xdg/autostart/hyggshi-sound-shortcut.desktop
[Desktop Entry]
Type=Application
Version=1.0
Name=Hyggshi Sound Shortcut
Name[vi]=Hyggshi Phím Tắt Âm Thanh
Comment=Hyggshi OS volume OSD daemon — handles Fn+Volume keys and shows popup
Comment[vi]=Daemon phím tắt âm thanh Hyggshi OS — bắt Fn+Volume và hiện OSD popup
Exec=hyggshi-sound-shortcut
Icon=hyggshi-sound-shortcut
Terminal=false
OnlyShowIn=XFCE;MATE;Cinnamon;LXQt;
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Phase=Application
NoDisplay=true
SOUNDAUTOSTART
      chmod 644 /etc/xdg/autostart/hyggshi-sound-shortcut.desktop
      echo "OK: đã ghi /etc/xdg/autostart/hyggshi-sound-shortcut.desktop"
    else
      echo "⚠️  hyggshi-sound-shortcut không được cài — bỏ qua ghi autostart." >&2
    fi
    ;;
esac

# ===== Fix "đơ" khi Restart/Shut Down/Suspend từ menu power (greeter hoặc
# trong session) =====
# NGUYÊN NHÂN PHỔ BIẾN NHẤT: task-*-desktop không đảm bảo cài kèm
# policykit-1 + 1 polkit authentication agent (mỗi DE có agent riêng: XFCE
# dùng xfce-polkit, MATE dùng mate-polkit, Cinnamon có agent tích hợp sẵn).
# Khi bấm Restart, lightdm-gtk-greeter/xfce4-session gọi thẳng
# org.freedesktop.login1.Reboot qua D-Bus -> polkit chặn lại hỏi xác thực ->
# KHÔNG có agent nào chạy để hiện hộp thoại nhập mật khẩu -> yêu cầu treo
# vô thời hạn, nhìn giống hệt "màn hình đơ" dù máy không hề crash.
# Fix gồm 2 phần: (1) cài agent đúng theo DE, (2) thêm polkit rule cho phép
# LUÔN thực hiện các hành động login1 (reboot/poweroff/suspend/hibernate,
# kể cả khi còn phiên khác đang mở) mà KHÔNG cần hỏi mật khẩu — hợp lý cho
# máy cá nhân/live session, không phải máy chia sẻ nhiều người dùng.
echo "===== Cài polkit agent + rule cho phép Restart/Shut Down không bị treo ====="
# Ubuntu 26.04/Resolute không còn package meta `policykit-1`; nó đã được
# thay bằng `polkitd` + `pkexec`. Không để lệnh cũ thất bại rồi vẫn đóng ISO
# thiếu polkit daemon. Với Debian cũ, fallback về policykit-1 vẫn được giữ.
if ! apt-get install -y polkitd pkexec; then
  apt-get install -y policykit-1 || true
fi
case "$DE" in
  xfce)
    # Trên Debian/Ubuntu, xfce-polkit không có trong apt repo và policykit-1-gnome đã bị gỡ từ Trixie.
    # mate-polkit hoặc lxpolkit là polkit agent chuẩn cho XFCE.
    apt-get install -y mate-polkit || apt-get install -y lxpolkit || apt-get install -y policykit-1-gnome || true
    # mate-polkit mặc định có OnlyShowIn=MATE; — cho phép chạy cả trên XFCE
    if [ -f /etc/xdg/autostart/polkit-mate-authentication-agent-1.desktop ]; then
      sed -i 's/OnlyShowIn=MATE;/OnlyShowIn=MATE;XFCE;/' /etc/xdg/autostart/polkit-mate-authentication-agent-1.desktop || true
    fi
    ;;
  mate)     apt-get install -y mate-polkit || true ;;
  lxqt)     apt-get install -y lxqt-policykit || true ;;
  gnome)    : ;; # gnome-shell tự có agent tích hợp
  cinnamon) : ;; # cinnamon-settings-daemon tự có agent tích hợp
  kde)      : ;; # plasma-workspace tự có agent tích hợp (polkit-kde-agent)
  hde)      apt-get install -y lxpolkit || apt-get install -y mate-polkit || apt-get install -y policykit-1-gnome || true ;;
  fluxbox|flex) apt-get install -y lxpolkit || apt-get install -y mate-polkit || true ;;
esac

mkdir -p /etc/polkit-1/rules.d
cat <<'EOF' > /etc/polkit-1/rules.d/46-hyggshi-power-noauth.rules
// Hyggshi OS — cho phép reboot/poweroff/suspend/hibernate không cần mật
// khẩu (áp dụng cho user thuộc nhóm sudo, tức user cài đặt qua Calamares
// hoặc user mặc định live session). Nếu KHÔNG có rule này, thiếu polkit
// agent (xem desktop.sh) sẽ khiến nút Restart/Shut Down treo vô thời hạn
// thay vì báo lỗi rõ ràng.
polkit.addRule(function(action, subject) {
    if (subject.isInGroup("sudo") &&
        (action.id == "org.freedesktop.login1.reboot" ||
         action.id == "org.freedesktop.login1.reboot-multiple-sessions" ||
         action.id == "org.freedesktop.login1.power-off" ||
         action.id == "org.freedesktop.login1.power-off-multiple-sessions" ||
         action.id == "org.freedesktop.login1.suspend" ||
         action.id == "org.freedesktop.login1.suspend-multiple-sessions" ||
         action.id == "org.freedesktop.login1.hibernate" ||
         action.id == "org.freedesktop.login1.hibernate-multiple-sessions")) {
        return polkit.Result.YES;
    }
});
EOF
chmod 644 /etc/polkit-1/rules.d/46-hyggshi-power-noauth.rules
echo "OK: đã ghi /etc/polkit-1/rules.d/46-hyggshi-power-noauth.rules"

# systemd-logind là service socket-activated, không cần enable thủ công,
# nhưng chắc chắn có D-Bus policy cho phép gọi (mặc định Debian/Ubuntu đã
# đúng — chỉ log lại để dễ debug nếu vẫn còn bị treo sau khi build).
if command -v systemctl > /dev/null 2>&1; then
  systemctl status systemd-logind > /dev/null 2>&1 \
    && echo "systemd-logind: OK" \
    || echo "⚠️  Không thấy systemd-logind — kiểm tra lại nếu Restart vẫn treo sau khi build."
fi

# trình duyệt / office (tùy chọn)
if [ "$INCLUDE_BROWSER" = "true" ]; then
  if [ "$BASE_DISTRO" = "debian" ]; then
    # Debian cung cấp firefox-esr trực tiếp dưới dạng .deb.
    apt-get install -y firefox-esr || apt-get install -y firefox
  elif [ "$BASE_DISTRO" = "ubuntu" ] || [ "$BASE_DISTRO" = "linuxmint" ]; then
    # Ubuntu 26.04/Resolute (và Ubuntu-based Mint) cung cấp `firefox` como
    # snap-transition package. apt cài gói đó sẽ chạy preinst của snapd,
    # nhưng trong chroot build không có snapd/systemd/dev/tty đầy đủ:
    #   cannot create /dev/tty: No such device or address
    # Vì vậy KHÔNG cài gói snap-transition trong chroot. Dùng tarball chính
    # thức của Mozilla, chạy độc lập với snapd và phù hợp cho ISO offline.
    echo "===== Cài Firefox Mozilla tarball (không dùng snap trong chroot) ====="
    apt-get install -y curl ca-certificates xz-utils
    FIREFOX_TMP="$(mktemp -d)"
    trap 'rm -rf "$FIREFOX_TMP"' EXIT
    # Mozilla hiện phát hành Linux x86_64 tarball dạng .tar.xz. Endpoint
    # download.mozilla.org vẫn dùng được nhưng không còn đảm bảo trả về
    # .tar.bz2 như script cũ, nên tar -xjf sẽ lỗi "not a bzip2 file".
    FIREFOX_ARCHIVE="$FIREFOX_TMP/firefox.tar.xz"
    curl -fL --retry 3 --retry-delay 2 --retry-all-errors \
      "https://download.mozilla.org/?product=firefox-latest&os=linux64&lang=en-US" \
      -o "$FIREFOX_ARCHIVE"
    # Kiểm tra archive trước khi giải nén để báo lỗi rõ ràng nếu CDN
    # trả về HTML/error page thay vì tarball. `xz -t` không cần gói `file`.
    test -s "$FIREFOX_ARCHIVE"
    if ! xz -t "$FIREFOX_ARCHIVE" >/dev/null 2>&1; then
      echo "ERROR: Mozilla không trả về Firefox .tar.xz hợp lệ." >&2
      echo "HTTP/đầu file nhận được:" >&2
      head -c 200 "$FIREFOX_ARCHIVE" >&2 || true
      exit 1
    fi
    rm -rf /opt/firefox
    mkdir -p /opt
    tar -xJf "$FIREFOX_ARCHIVE" -C /opt
    test -x /opt/firefox/firefox
    ln -sf /opt/firefox/firefox /usr/local/bin/firefox
    cat > /usr/share/applications/firefox.desktop <<'FIREFOX_DESKTOP'
[Desktop Entry]
Name=Firefox
Comment=Web Browser
Exec=/opt/firefox/firefox %u
Icon=/opt/firefox/browser/chrome/icons/default/default128.png
Terminal=false
Type=Application
Categories=Network;WebBrowser;
MimeType=text/html;application/xhtml+xml;application/xml;image/webp;x-scheme-handler/http;x-scheme-handler/https;
StartupNotify=true
FIREFOX_DESKTOP
    chmod 0755 /opt/firefox/firefox
    rm -rf "$FIREFOX_TMP"
    trap - EXIT
  else
    apt-get install -y firefox || true
  fi
fi

if [ "$INCLUDE_OFFICE" = "true" ]; then
  apt-get install -y libreoffice
else
  # một số gói (task-xfce-desktop, ...) có thể kéo
  # theo libreoffice qua "Recommends" dù ta không apt-get install nó trực
  # tiếp. Purge tường minh ở đây để đảm bảo đúng lựa chọn của người dùng.
  echo "INCLUDE_OFFICE=false — kiểm tra và gỡ LibreOffice nếu bị cài kèm theo Recommends"
  echo "Checkpoint kernel TRƯỚC autoremove: $(ls /boot/vmlinuz-* 2>/dev/null || echo 'KHÔNG CÓ FILE')"
  apt-get purge -y 'libreoffice*' 2>/dev/null || true
  apt-get autoremove -y 2>/dev/null || true
  echo "Checkpoint kernel SAU autoremove: $(ls /boot/vmlinuz-* 2>/dev/null || echo 'KHÔNG CÓ FILE — autoremove chính là thủ phạm')"
fi

echo "===== Memtest86+ (cho mục 'Kiểm tra RAM' trong menu GRUB, xem scripts/iso.sh) ====="
# Best-effort, không fatal: thiếu gói này chỉ làm mất 1 mục GRUB tuỳ chọn
# (iso.sh tự bỏ qua mục đó nếu không tìm thấy binary trong chroot), không
# ảnh hưởng tới việc ISO boot được hay không.
apt-get install -y memtest86+ || \
  echo "CẢNH BÁO: không cài được memtest86+ — mục 'Kiểm tra RAM' trong GRUB sẽ bị bỏ qua." >&2

echo "===== Công cụ dev cơ bản (cmake, gcc) ====="
# Cần để build các component C++ tự sinh trong repo ngay TRÊN máy đã cài
# đặt (hyggshi-welcome, hyggshi-theme-daemon — xem scripts/make-welcome.sh,
# make-theme-daemon.sh), không chỉ lúc build ISO trên CI. Best-effort (không
# fatal): thiếu 1 trong 2 gói này không nên làm hỏng cả build ISO.
if [ "$DE" != "fluxbox" ] && [ "$DE" != "flex" ]; then
  for pkg in cmake gcc; do
    if ! apt-get install -y "$pkg"; then
      echo "CẢNH BÁO: cài gói '$pkg' thất bại — không fatal, nhưng build C++ trên máy đích sẽ thiếu công cụ này." >&2
    fi
  done
fi

echo "===== Flatpak + Software Center (Flathub-only) ====="
# Chỉ dùng Flathub trong Software. Debian trixie gnome-software vẫn có
# PackageKit plugin tích hợp sẵn; nếu để plugin này chạy, Software sẽ hiện
# thêm nguồn PACKAGE/"Hyggshi OS - Unknown source". Không cần gỡ thư viện
# PackageKit (gnome-software cần libpackagekit), chỉ block plugin lúc runtime.
# Đồng thời cài fuse3 + nạp module fuse để Flatpak revokefs-fuse có thể mount
# runtime (lỗi "Could not mount ... Child process exited with code 1").
FLATPAK_PKGS="flatpak fuse3 xdg-desktop-portal xdg-desktop-portal-gtk"
if [ "$DE" != "fluxbox" ] && [ "$DE" != "flex" ]; then
  FLATPAK_PKGS="$FLATPAK_PKGS gnome-software gnome-software-plugin-flatpak xdg-desktop-portal-xapp"
fi
for pkg in $FLATPAK_PKGS; do
  if ! apt-get install -y --no-install-recommends "$pkg"; then
    echo "CẢNH BÁO: cài gói '$pkg' thất bại — bỏ qua gói này." >&2
  fi
done

# Không cài plugin .deb của GNOME Software. Đây là phần hỗ trợ hiển thị/cài
# package truyền thống; Hyggshi Software Center chỉ dùng Flatpak/Flathub.
apt-get purge -y gnome-software-plugin-deb 2>/dev/null || true

# Đảm bảo module FUSE được nạp ở mỗi lần boot. fuse3 tạo /dev/fuse khi module
# được nạp; Flatpak cần nó cho revokefs-fuse khi tải runtime/app.
mkdir -p /etc/modules-load.d
printf '%s\n' fuse > /etc/modules-load.d/fuse.conf

# Block PackageKit plugin của GNOME Software. GNOME Software hỗ trợ biến môi
# trường GNOME_SOFTWARE_PLUGINS_BLOCKLIST trong các bản hiện tại. Ghi vào
# /etc/environment để desktop launcher và các phiên đăng nhập mới cùng nhận.
if [ -f /etc/environment ]; then
  sed -i '/^GNOME_SOFTWARE_PLUGINS_BLOCKLIST=/d' /etc/environment
fi
printf '%s\n' 'GNOME_SOFTWARE_PLUGINS_BLOCKLIST=packagekit' >> /etc/environment

# Đăng ký duy nhất Flathub ở cấp hệ thống để mọi user mới đều thấy ứng dụng
# Flatpak trong Software. Không cài ứng dụng Flatpak trong lúc build ISO.
if command -v flatpak >/dev/null 2>&1; then
  if ! flatpak remote-add --if-not-exists --system flathub https://dl.flathub.org/repo/flathub.flatpakrepo; then
    echo "CẢNH BÁO: không thêm được Flathub — kiểm tra mạng/SSL rồi thử lại sau." >&2
  else
    echo "OK: Flathub đã được đăng ký ở cấp hệ thống."
  fi
  flatpak remotes --system || true
  # Dọn cache cũ có thể được tạo bởi các lần build lại cùng chroot.
  flatpak repair --system || true

  # Cài đặt các ứng dụng Flathub theo config.ini (vd [Call-gnome-apps] khi dùng GNOME)
  FLATHUB_APP_LIST=()
  if [ -n "$FLATHUB_APPS" ]; then
    read -r -a FLATHUB_APP_LIST <<< "$FLATHUB_APPS"
  elif [ -f /tmp/hcl-resolved.json ] && command -v python3 >/dev/null 2>&1; then
    while IFS= read -r app_id; do
      [ -n "$app_id" ] && FLATHUB_APP_LIST+=("$app_id")
    done < <(python3 -c "
import json
try:
    d = json.load(open('/tmp/hcl-resolved.json'))
    for app in d.get('flathub_apps', []):
        print(app)
except Exception:
    pass
" 2>/dev/null)
  fi

  if [ ${#FLATHUB_APP_LIST[@]} -gt 0 ]; then
    echo "===== Cài đặt ứng dụng Flatpak/Flathub (${#FLATHUB_APP_LIST[@]} apps) ====="
    for app in "${FLATHUB_APP_LIST[@]}"; do
      echo "Đang cài đặt Flatpak app: $app..."
      if ! flatpak install -y --system --noninteractive flathub "$app"; then
        echo "CẢNH BÁO: Không thể cài Flatpak app '$app' — bỏ qua." >&2
      else
        echo "OK: Đã cài Flatpak app '$app'."
      fi
    done
  fi
fi

# GNOME Software cache/database có thể được tạo trước khi Flathub được thêm.
rm -rf /root/.cache/gnome-software /root/.cache/gnome-software/* 2>/dev/null || true

echo "===== Bộ gõ tiếng Việt (Fcitx5 + Fcitx5 Lotus) ====="
# Fcitx5 Lotus được cung cấp qua repo chính thức của dự án. Thêm repo theo
# VERSION_CODENAME, sau đó cài fcitx5-lotus. Nếu repo/package không hỗ trợ
# distro hiện tại thì build vẫn tiếp tục với fcitx5-unikey làm fallback.
for pkg in ca-certificates curl gnupg; do
  if ! apt-get install -y "$pkg"; then
    echo "CẢNH BÁO: cài gói '$pkg' thất bại — không thể chuẩn bị repo Lotus đầy đủ." >&2
  fi
done

LOTUS_REPO_ADDED=0
if command -v curl >/dev/null 2>&1 && command -v gpg >/dev/null 2>&1; then
  CODENAME=$(grep '^VERSION_CODENAME=' /etc/os-release 2>/dev/null | cut -d'=' -f2- | tr -d '"' || true)
  if [ -n "$CODENAME" ]; then
    mkdir -p /etc/apt/keyrings
    if curl -fsSL https://fcitx5-lotus.pages.dev/pubkey.gpg -o /tmp/fcitx5-lotus-pubkey.gpg && \
       gpg --dearmor --yes -o /etc/apt/keyrings/fcitx5-lotus.gpg /tmp/fcitx5-lotus-pubkey.gpg && \
       echo "deb [signed-by=/etc/apt/keyrings/fcitx5-lotus.gpg] https://fcitx5-lotus.pages.dev/apt/$CODENAME $CODENAME main" > /etc/apt/sources.list.d/fcitx5-lotus.list; then
      echo "OK: đã thêm repo Fcitx5 Lotus cho codename '$CODENAME'."
      if apt-get update; then
        LOTUS_REPO_ADDED=1
      else
        echo "CẢNH BÁO: apt update với repo Lotus thất bại — gỡ repo để không làm hỏng các bước apt sau." >&2
        rm -f /etc/apt/sources.list.d/fcitx5-lotus.list /etc/apt/keyrings/fcitx5-lotus.gpg
        apt-get update || true
      fi
    else
      echo "CẢNH BÁO: không tải/thiết lập được khóa hoặc repo Fcitx5 Lotus — bỏ qua Lotus." >&2
    fi
  else
    echo "CẢNH BÁO: không tìm thấy VERSION_CODENAME — bỏ qua repo Fcitx5 Lotus." >&2
  fi
fi

for pkg in fcitx5 fcitx5-config-qt fcitx5-frontend-gtk3 fcitx5-frontend-qt5 fcitx5-unikey; do
  if ! apt-get install -y "$pkg"; then
    echo "CẢNH BÁO: cài gói '$pkg' (Fcitx5) thất bại — bỏ qua gói này." >&2
  fi
done

# ---------------------------------------------------------------------------
# Cài fcitx5-lotus AN TOÀN.
#
# BUG ĐÃ GẶP: gói .deb từ repo riêng (fcitx5-lotus.pages.dev) có postinst
# lỗi cú pháp dash ("Syntax error: 'else' unexpected", dòng ~23) trên bản
# hiện tại. Bản CŨ của khối này chỉ làm:
#     if apt-get install -y fcitx5-lotus; then ok; else cảnh báo; fi
# — nếu apt-get install thất bại vì postinst lỗi, gói bị BỎ LẠI ở trạng
# thái "half-configured" (unpacked nhưng chưa configure) trong CSDL dpkg
# của CHROOT_DIR. dpkg/apt sẽ tự CỐ configure lại gói này ở LẦN apt-get
# install KẾ TIẾP BẤT KỲ — kể cả ở một bước/job hoàn toàn khác sau này dùng
# chung CHROOT_DIR (ví dụ workflow step "[cinnamon-fix] Fix Dark/Light mode
# + Cinnamon Spices downloader" chỉ cài lại gói Cinnamon, không hề đụng tới
# fcitx5-lotus) — và làm bước đó fail với đúng lỗi postinst syntax error ở
# trên, dù bước đó không liên quan.
#
# Xử lý dứt điểm NGAY TẠI ĐÂY, không để lại nợ cho các bước sau:
#   1. Cài fcitx5-lotus.
#   2. Nếu configure thất bại (gói ở trạng thái iF/iH/iU/iW...), in 30 dòng
#      đầu của postinst ra log để debug, backup lại, rồi thử vá lỗi
#      thường gặp nhất: cú pháp chỉ bash hiểu ([[ ]]) trong 1 script khai
#      #!/bin/sh — dash (sh mặc định Debian/Ubuntu) không parse được điều
#      này ngay từ bước PARSE, bất kể môi trường runtime (có D-Bus/systemd
#      hay không).
#   3. Nếu vá xong vẫn lỗi, GỠ SẠCH (dpkg --remove --force-remove-reinstreq)
#      để KHÔNG để lại trạng thái half-configured cho bất kỳ bước build nào
#      sau này — giữ fcitx5-unikey làm fallback gõ tiếng Việt.
# ---------------------------------------------------------------------------
install_fcitx5_lotus_safe() {
  [ "$LOTUS_REPO_ADDED" = "1" ] || return 0

  apt-get install -y --no-install-recommends fcitx5-lotus || true

  local state
  state=$(dpkg -l fcitx5-lotus 2>/dev/null | awk '$2=="fcitx5-lotus"{print $1}')

  if [ "$state" = "ii" ]; then
    echo "OK: đã cài Fcitx5 Lotus."
    return 0
  fi

  if [ -z "$state" ]; then
    echo "CẢNH BÁO: không cài được fcitx5-lotus (gói không có trong dpkg sau khi cài) — giữ fcitx5-unikey làm fallback." >&2
    return 0
  fi

  echo "CẢNH BÁO: fcitx5-lotus ở trạng thái '$state' (chưa configure xong) — postinst upstream có thể bị lỗi cú pháp dash." >&2
  local postinst="/var/lib/dpkg/info/fcitx5-lotus.postinst"
  if [ -f "$postinst" ]; then
    echo "--- fcitx5-lotus.postinst (30 dòng đầu, để debug) ---" >&2
    sed -n '1,30p' "$postinst" >&2

    cp -a "$postinst" "${postinst}.hyggshi-backup"
    sed -i -E 's/\[\[ (.*) \]\]/[ \1 ]/g' "$postinst"

    if dpkg --configure fcitx5-lotus 2>/tmp/fcitx5-lotus-configure.log; then
      echo "OK: fcitx5-lotus đã configure thành công sau khi vá postinst."
      return 0
    fi
    echo "CẢNH BÁO: fcitx5-lotus vẫn lỗi sau khi vá postinst (xem /tmp/fcitx5-lotus-configure.log và ${postinst}.hyggshi-backup)." >&2
  fi

  echo "CẢNH BÁO: gỡ sạch fcitx5-lotus để không để lại trạng thái half-configured cho các bước build sau — giữ fcitx5-unikey làm fallback." >&2
  dpkg --remove --force-remove-reinstreq fcitx5-lotus 2>/dev/null || \
    dpkg --purge --force-remove-reinstreq fcitx5-lotus 2>/dev/null || true
}

install_fcitx5_lotus_safe

if command -v fcitx5 > /dev/null 2>&1; then
  echo "OK: đã cài fcitx5."
  # Biến môi trường input-method chuẩn (GTK/Qt/X11 XIM/SDL) — áp dụng
  # cho MỌI phiên đăng nhập. GLFW_IM_MODULE=ibus được giữ đúng theo hướng
  # dẫn Lotus; các ứng dụng GLFW riêng có thể dùng IBus compatibility layer.
  # Thay giá trị cũ nếu tồn tại để không bị trùng biến.
  sed -i '/^GTK_IM_MODULE=/d; /^QT_IM_MODULE=/d; /^XMODIFIERS=/d; /^SDL_IM_MODULE=/d; /^GLFW_IM_MODULE=/d' /etc/environment 2>/dev/null || true
  cat >> /etc/environment <<'ENVEOF'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
SDL_IM_MODULE=fcitx
GLFW_IM_MODULE=ibus
ENVEOF
  echo "OK: đã ghi biến môi trường input-method vào /etc/environment."

  # Fcitx5 thường đã cài autostart. Tạo thêm session helper để bật server
  # Lotus theo từng user sau khi desktop đã có systemd --user.
  cat > /usr/local/bin/hyggshi-fcitx5-lotus-session <<'LOTOSEOF'
#!/bin/sh
if command -v systemctl >/dev/null 2>&1; then
  systemctl --user enable --now "fcitx5-lotus-server@$(id -un).service" 2>/dev/null || true
fi
exit 0
LOTOSEOF
  chmod 0755 /usr/local/bin/hyggshi-fcitx5-lotus-session
  mkdir -p /etc/xdg/autostart
  cat > /etc/xdg/autostart/hyggshi-fcitx5-lotus-server.desktop <<'DESKTOPEOF'
[Desktop Entry]
Type=Application
Name=Fcitx5 Lotus Server
Comment=Start the Fcitx5 Lotus server for the current user
Exec=/usr/local/bin/hyggshi-fcitx5-lotus-session
OnlyShowIn=Cinnamon;GNOME;XFCE;MATE;KDE;LXQt;
X-GNOME-Autostart-Phase=Application
X-GNOME-Autostart-enabled=true
NoDisplay=true
DESKTOPEOF

  # Tắt IBus autostart để tránh chạy song song với Fcitx5. Không purge ibus
  # vì một số desktop/meta-package có thể phụ thuộc vào nó.
  cat > /etc/xdg/autostart/ibus.desktop <<'IBUSOFF'
[Desktop Entry]
Type=Application
Name=IBus (disabled by Hyggshi OS)
Hidden=true
NoDisplay=true
X-GNOME-Autostart-enabled=false
IBUSOFF
  rm -f /etc/xdg/autostart/ibus-daemon.desktop /etc/xdg/autostart/ibus-autostart.desktop 2>/dev/null || true
else
  echo "CẢNH BÁO: fcitx5 KHÔNG được cài — bộ gõ tiếng Việt sẽ không khả dụng, build vẫn tiếp tục." >&2
fi

# gói thêm do người dùng chỉ định
if [ -n "$EXTRA_PACKAGES" ]; then
  read -r -a RAW_EXTRA_PACKAGE_LIST <<< "$EXTRA_PACKAGES"
  EXTRA_PACKAGE_LIST=()
  for pkg in "${RAW_EXTRA_PACKAGE_LIST[@]}"; do
    case "$pkg" in
      install-flatpak|install-flathub|theme-*|*-enabled)
        # Bỏ qua các flag cấu hình không phải tên package apt
        continue
        ;;
      *)
        [ -n "$pkg" ] && EXTRA_PACKAGE_LIST+=("$pkg")
        ;;
    esac
  done
  if [ ${#EXTRA_PACKAGE_LIST[@]} -gt 0 ]; then
    if ! apt-get install -y "${EXTRA_PACKAGE_LIST[@]}"; then
      echo "Cài đặt hàng loạt package bổ sung thất bại, thử cài từng package riêng lẻ..."
      for pkg in "${EXTRA_PACKAGE_LIST[@]}"; do
        apt-get install -y "$pkg" 2>/dev/null || echo "Bỏ qua package không khả dụng: $pkg"
      done
    fi
  fi
fi

echo "===== Cài package bổ sung theo config.ini (installer) ====="
# installer(run=...) khai trong config.ini (vd gnome-system-monitor-install =
# installer(run = "apt-get install -y gnome-system-monitor")) được hcl_parser.py
# resolve sẵn vào /tmp/hcl-resolved.json ("installers": [{"key","type","run"}])
# — xem resolve_installers()/PATCH 10 trong tools/hcl_parser.py.
#
# Chạy ĐẦY ĐỦ: SAU khi mọi DE/icon/keyboard/extra package đã cài xong (để
# các dependency đã có sẵn), TRƯỚC khi removals dọn dẹp — đảm bảo thứ tự
# cài → dọn, giống triết lý toàn bộ bước build trong script này.
#
# Mỗi lệnh chạy độc lập (|| true): 1 gói không tồn tại trên distro/DE đang
# build không nên làm fail toàn bộ ISO — giống removals.
if [ -f /tmp/hcl-resolved.json ] && command -v python3 >/dev/null 2>&1; then
  while IFS= read -r install_cmd; do
    [ -z "$install_cmd" ] && continue
    echo "[HCL installer] $install_cmd"
    bash -c "$install_cmd" || echo "⚠️  Lệnh installer thất bại (bỏ qua): $install_cmd" >&2
  done < <(python3 -c "
import json, os
try:
    d = json.load(open('/tmp/hcl-resolved.json'))
except Exception:
    raise SystemExit
cur_de = os.environ.get('DE', '').strip().lower()
for r in d.get('installers', []):
    cmd = r.get('run', '')
    ex = r.get('exclude_de')
    f_de = r.get('for_de')
    if cur_de:
        if ex and cur_de in [x.strip().lower() for x in str(ex).split(',') if x.strip()]:
            continue
        if f_de and cur_de not in [x.strip().lower() for x in str(f_de).split(',') if x.strip()]:
            continue
    if cmd:
        print(cmd)
" 2>/dev/null)
else
  echo "⚠️  /tmp/hcl-resolved.json không tồn tại hoặc thiếu python3 — bỏ qua installer() từ config.ini." >&2
fi

# ===========================================================================
# GNOME Extensions + Tweaks from config.ini
# ===========================================================================
# `desktop.sh` runs as root *inside a build chroot*.  A build chroot has no
# GNOME user session or session D-Bus, so these commands cannot be applied
# there:
#
#   gsettings set ...
#   gnome-extensions enable ...
#   gext install ...
#
# Previously the HCL parser exported `gnome_extensions` and `gnome_tweaks`,
# but nothing consumed them at all.  Merely running their `run=` values here
# would still fail for the same D-Bus reason.  Install APT-backed extensions
# now, then defer session-specific commands to a GNOME autostart program.  It
# runs once for every GNOME user (including the user created by Calamares),
# where gsettings and gnome-extensions have their real per-user D-Bus.
if [ "$DE" = "gnome" ] && [ -f /tmp/hcl-resolved.json ] && command -v python3 >/dev/null 2>&1; then
  echo "===== Cài GNOME extension packages theo config.ini ====="
  while IFS= read -r extension_install_cmd; do
    [ -z "$extension_install_cmd" ] && continue
    # These are deliberately only the package-install prefix of a `run=` line;
    # do not execute the following `gnome-extensions enable` in this chroot.
    extension_install_cmd="${extension_install_cmd#sudo }"
    echo "[HCL GNOME extension package] $extension_install_cmd"
    bash -c "$extension_install_cmd" || echo "⚠️  Không cài được GNOME extension package: $extension_install_cmd" >&2
  done < <(python3 -c "
import json, re
try:
    data = json.load(open('/tmp/hcl-resolved.json'))
except Exception:
    raise SystemExit
for entry in data.get('gnome_extensions', []):
    command = str(entry.get('run', '')).strip()
    head = command.split('&&', 1)[0].strip()
    if re.search(r'(^|\\s)(?:sudo\\s+)?(?:apt|apt-get)\\s+.*\\binstall\\b', head):
        print(head)
" 2>/dev/null)

  GNOME_FIRST_LOGIN_DIR="/usr/local/share/hyggshi"
  GNOME_FIRST_LOGIN_COMMANDS="$GNOME_FIRST_LOGIN_DIR/gnome-first-login-commands"
  mkdir -p "$GNOME_FIRST_LOGIN_DIR" /etc/xdg/autostart

  # Keep the commands in a root-owned data file rather than interpolating
  # config.ini into a shell heredoc.  This preserves quotes in gsettings
  # values and prevents an accidental build-time shell expansion.
  python3 -c "
import json, re
try:
    data = json.load(open('/tmp/hcl-resolved.json'))
except Exception:
    raise SystemExit
commands = []
for group in ('gnome_extensions', 'gnome_tweaks'):
    for entry in data.get(group, []):
        command = str(entry.get('run', '')).strip()
        if not command:
            continue
        head, separator, tail = command.partition('&&')
        # APT is root/build-time work.  Everything after it needs the real
        # GNOME session.  Commands without an APT prefix (e.g. pipx + gext)
        # are deferred intact.
        if separator and re.search(r'(^|\\s)(?:sudo\\s+)?(?:apt|apt-get)\\s+.*\\binstall\\b', head):
            command = tail.strip()
        if command:
            commands.append(command)
with open('$GNOME_FIRST_LOGIN_COMMANDS', 'w', encoding='utf-8') as out:
    out.write('\\n'.join(commands))
    if commands:
        out.write('\\n')
" 2>/dev/null
  chmod 0644 "$GNOME_FIRST_LOGIN_COMMANDS"

  cat > /usr/local/bin/hyggshi-apply-gnome-config <<'GNOMECONFIGEOF'
#!/bin/sh
# Run after GNOME has created the user's session D-Bus.  This cannot run in
# the ISO build chroot: gsettings and gnome-extensions are per-user settings.
set -u

case "${XDG_CURRENT_DESKTOP:-}:${DESKTOP_SESSION:-}" in
  *GNOME*|*gnome*) ;;
  *) exit 0 ;;
esac

commands=/usr/local/share/hyggshi/gnome-first-login-commands
marker="${XDG_CONFIG_HOME:-$HOME/.config}/hyggshi/gnome-config-applied"
[ -s "$commands" ] || exit 0
[ -e "$marker" ] && exit 0

mkdir -p "$(dirname "$marker")" "${XDG_CACHE_HOME:-$HOME/.cache}"
log="${XDG_CACHE_HOME:-$HOME/.cache}/hyggshi-gnome-config.log"
failed=0
while IFS= read -r command || [ -n "$command" ]; do
  [ -z "$command" ] && continue
  echo "[Hyggshi GNOME] $command" >> "$log"
  # Login PATH can omit ~/.local/bin; pipx installs gext there.
  export PATH="$HOME/.local/bin:$PATH"
  if ! sh -c "$command" >> "$log" 2>&1; then
    echo "[Hyggshi GNOME] failed: $command" >> "$log"
    failed=1
  fi
done < "$commands"

# Retry on the next login if an extension download was temporarily offline.
[ "$failed" -eq 0 ] && : > "$marker"
exit 0
GNOMECONFIGEOF
  chmod 0755 /usr/local/bin/hyggshi-apply-gnome-config

  cat > /etc/xdg/autostart/hyggshi-apply-gnome-config.desktop <<'GNOMEAUTOSTARTEOF'
[Desktop Entry]
Type=Application
Name=Apply Hyggshi GNOME configuration
Exec=/usr/local/bin/hyggshi-apply-gnome-config
OnlyShowIn=GNOME;
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Phase=Applications
NoDisplay=true
GNOMEAUTOSTARTEOF
  chmod 0644 /etc/xdg/autostart/hyggshi-apply-gnome-config.desktop
  echo "OK: GNOME extensions/tweaks sẽ được áp dụng trong phiên GNOME đầu tiên của mỗi user."
fi

echo "===== Dọn package/hình ảnh thừa theo config.ini (appremove/fileremove) ====="
# [package] khối "Remove package and image" (systemsettings-KDE =
# appremove(...), image-background = fileremove(...)) được hcl_parser.py
# resolve sẵn vào /tmp/hcl-resolved.json ("removals": [{"key", "type",
# "run"}, ...] — xem resolve_removals()/PATCH 6 trong tools/hcl_parser.py)
# nhưng trước đây KHÔNG có bước nào trong desktop.sh thực sự CHẠY các lệnh
# đó. Hệ quả: appremove/fileremove chỉ nằm chết trong JSON, ISO build ra
# vẫn còn nguyên "KDE System Settings" trong menu ứng dụng và thư mục
# /usr/share/backgrounds/xfce cũ — dù validate --strict pass và
# tools/hcl_parser.py không báo lỗi gì (parser chỉ RESOLVE, không tự ý
# THỰC THI side-effect thay cho desktop.sh).
#
# Chạy TRỄ ở đây (sau khi mọi DE/icon/keyboard/extra package đã cài xong,
# TRƯỚC khi tạo user live) vì: appremove có thể cần gỡ gói vừa được kéo
# vào như dependency của DE/package khác trong các bước phía trên; và
# fileremove xoá file/thư mục do 1 gói apt tạo ra (vd wallpaper mặc định
# đi kèm xfce4-desktop) nên phải chạy sau khi gói đó đã được cài, không
# thể chạy trước.
#
# Mỗi lệnh chạy độc lập với cảnh báo thay vì `set -e` fail cứng — 1 lệnh
# remove lỗi (vd gói không có sẵn trên distro/DE đang build) không nên
# làm fail toàn bộ ISO, giống triết lý các bước dọn dẹp khác trong script
# này (autoremove, purge theme lỗi...).
if [ -f /tmp/hcl-resolved.json ] && command -v python3 >/dev/null 2>&1; then
  while IFS= read -r removal_cmd; do
    [ -z "$removal_cmd" ] && continue
    echo "[HCL removal] $removal_cmd"
    bash -c "$removal_cmd" || echo "⚠️  Lệnh remove thất bại (bỏ qua): $removal_cmd" >&2
  done < <(python3 -c "
import json, os
try:
    d = json.load(open('/tmp/hcl-resolved.json'))
except Exception:
    raise SystemExit
cur_de = os.environ.get('DE', '').strip().lower()
for r in d.get('removals', []):
    cmd = r.get('run', '')
    key = r.get('key', '')
    ex = r.get('exclude_de')
    f_de = r.get('for_de')
    # Bảo vệ an toàn tuyệt đối: nếu DE là kde thì không bao giờ gỡ systemsettings
    if cur_de == 'kde':
        if key == 'systemsettings-KDE' or ('systemsettings' in cmd and ('remove' in cmd or 'purge' in cmd)):
            continue
    if cur_de:
        if ex and cur_de in [x.strip().lower() for x in str(ex).split(',') if x.strip()]:
            continue
        if f_de and cur_de not in [x.strip().lower() for x in str(f_de).split(',') if x.strip()]:
            continue
    if cmd:
        print(cmd)
" 2>/dev/null)
else
  echo "⚠️  /tmp/hcl-resolved.json không tồn tại hoặc thiếu python3 — bỏ qua bước dọn package/hình ảnh theo config.ini (appremove/fileremove sẽ không có tác dụng gì trên ISO này)." >&2
fi

if [ "$DE" = "lxqt" ]; then
  echo "===== Gỡ KDE còn sót sau khi cài toàn bộ package cho LXQt ====="
  LXQT_KDE_CANDIDATES=(
    kde-plasma-desktop kde-standard kde-full task-kde-desktop
    plasma-desktop plasma-desktop-data plasma-workspace plasma-workspace-wayland
    plasma-session plasma-session-x11 plasma-session-wayland plasma-nm plasma-pa
    kde-config-sddm systemsettings bluedevil konsole dolphin kate kwrite ark
    gwenview okular kcalc spectacle plasma-discover plasma-systemmonitor
  )
  LXQT_KDE_PACKAGES=()
  for pkg in "${LXQT_KDE_CANDIDATES[@]}"; do
    if dpkg-query -W -f='${db:Status-Abbrev}' "$pkg" 2>/dev/null | grep -q '^ii'; then
      LXQT_KDE_PACKAGES+=("$pkg")
    fi
  done

  mapfile -t LXQT_PLASMA_SESSIONS < <(
    find /usr/share/xsessions /usr/share/wayland-sessions \
      -maxdepth 1 -type f -iname '*plasma*.desktop' -print 2>/dev/null
  )
  for session_file in "${LXQT_PLASMA_SESSIONS[@]}"; do
    while IFS= read -r owner; do
      [ -n "$owner" ] || continue
      if [[ ! " ${LXQT_KDE_PACKAGES[*]} " == *" $owner "* ]]; then
        LXQT_KDE_PACKAGES+=("$owner")
      fi
    done < <(dpkg-query -S "$session_file" 2>/dev/null | sed 's/: .*//')
  done

  if [ ${#LXQT_KDE_PACKAGES[@]} -gt 0 ]; then
    printf 'Sẽ purge các gói KDE: %s\n' "${LXQT_KDE_PACKAGES[*]}"
    apt-get purge -y "${LXQT_KDE_PACKAGES[@]}"
    apt-get autoremove --purge -y
  fi

  mapfile -t LXQT_PLASMA_SESSIONS < <(
    find /usr/share/xsessions /usr/share/wayland-sessions \
      -maxdepth 1 -type f -iname '*plasma*.desktop' -print 2>/dev/null
  )
  if [ ${#LXQT_PLASMA_SESSIONS[@]} -gt 0 ]; then
    printf 'LỖI: còn session Plasma trong ISO LXQt:\n' >&2
    printf '  %s\n' "${LXQT_PLASMA_SESSIONS[@]}" >&2
    exit 1
  fi
  echo "OK: không còn session Plasma trong ISO LXQt."
fi

# Đảm bảo LibreOffice không bị sót lại nếu có bất kỳ metapackage/recommends nào kéo theo
# (đặc biệt khi cài EXTRA_PACKAGES sau bước purge đầu tiên ở dòng 1175)
if [ "$INCLUDE_OFFICE" != "true" ]; then
  if dpkg -l 'libreoffice*' 2>/dev/null | grep -q '^ii'; then
    echo "INCLUDE_OFFICE!=true — kiểm tra và gỡ bỏ LibreOffice bị kéo theo sau EXTRA_PACKAGES..."
    apt-get purge -y 'libreoffice*' 2>/dev/null || true
    apt-get autoremove -y 2>/dev/null || true
  fi
fi

# Guard riêng cho KDE: gỡ các app rác từ kde-standard / task-kde-desktop Recommends
# (akregator, kmail, dragonplayer, juk, konqueror, kaddressbook, korganizer, sweeper...)
# Các app này KHÔNG có trong danh sách config.ini nhưng bị kéo vào qua Recommends.
if [ "$DE" = "kde" ]; then
  KDE_BLOAT="akregator kmail ktnef kaddressbook korganizer dragonplayer juk konqueror sweeper kdeconnect kdeconnect-plasma"
  KDE_BLOAT_FOUND=""
  for pkg in $KDE_BLOAT; do
    if dpkg -l "$pkg" 2>/dev/null | grep -q '^ii'; then
      KDE_BLOAT_FOUND="$KDE_BLOAT_FOUND $pkg"
    fi
  done
  if [ -n "$KDE_BLOAT_FOUND" ]; then
    echo "KDE DE — gỡ các app rác bị kéo theo qua Recommends:$KDE_BLOAT_FOUND"
    apt-get purge -y $KDE_BLOAT_FOUND 2>/dev/null || true
    apt-get autoremove -y 2>/dev/null || true
  fi
fi

echo "===== Copy file theo config.ini (filecopy source=/target=) ====="
# [Desktop-Environment] khối "Apply image background" ("xfce4-desktop-config
# = filecopy(source=..., target=...)") được hcl_parser.py resolve sẵn vào
# /tmp/hcl-resolved.json ("file_copies": [{"key","source","target"}, ...] —
# xem resolve_file_copies()/PATCH 7 trong tools/hcl_parser.py) nhưng trước
# đây KHÔNG có bước nào THỰC SỰ chạy lệnh copy đó, giống bug appremove/
# fileremove ở khối ngay trên trước khi được sửa. "source" là path TRONG
# REPO (vd ./iso-config/xfce/xfce4-desktop.xml) — không tồn tại trực tiếp
# trong chroot, nên bước "Copy scripts vào chroot" (workflow .yml /
# local-build.sh) phải stage sẵn từng "source" này vào
# /tmp/hcl-filecopy-src/<path-tương-đối-trong-repo> TRƯỚC khi desktop.sh
# chạy — xem stage step tương ứng. "target" là path chroot-relative
# (không có "/" ở đầu, vd "etc/xdg/xfce4/...") -> đích thật trong chroot là
# "/$target" (desktop.sh đang chạy TRONG chroot nên "/" ở đây chính là gốc
# chroot, không phải gốc host).
if [ -f /tmp/hcl-resolved.json ] && command -v python3 >/dev/null 2>&1; then
  while IFS=$'\t' read -r fc_key fc_src fc_tgt fc_rename; do
    [ -z "$fc_tgt" ] && continue
    staged="/tmp/hcl-filecopy-src/${fc_src#./}"
    dest="/${fc_tgt#/}"
    dest="${dest//\{username\}/$OS_USERNAME}"
    if [ -d "$staged" ]; then
      mkdir -p "$dest"
      cp -a "$staged/." "$dest/"
      echo "OK: [HCL filecopy dir] $fc_key: $fc_src -> $dest"
      if [[ "$fc_tgt" == *"{username}"* ]]; then
        skel_rel="${fc_tgt#*/\{username\}/}"
        skel_dest="/etc/skel/$skel_rel"
        mkdir -p "$skel_dest"
        cp -a "$staged/." "$skel_dest/" 2>/dev/null || true
      fi
    elif [ -f "$staged" ]; then
      mkdir -p "$(dirname "$dest")"
      # Dùng tmpfile cùng thư mục rồi mv -f sang đích để ghi đè nguyên tử (atomic overwrite),
      # kể cả khi file cũ tồn tại và là read-only thuộc package (vd gnome-background.xml của
      # desktop-base). mv -f thay thế inode trực tiếp, không bị cản bởi permissions của file cũ.
      tmp_dest="${dest}.hcl-tmp-$$"
      cp -f "$staged" "$tmp_dest"
      mv -f "$tmp_dest" "$dest"
      if [[ "$fc_tgt" == *"{username}"* ]]; then
        skel_rel="${fc_tgt#*/\{username\}/}"
        skel_dest="/etc/skel/$skel_rel"
        mkdir -p "$(dirname "$skel_dest")"
        cp -f "$staged" "$skel_dest" 2>/dev/null || true
      fi
      if [ -n "$fc_rename" ]; then
        echo "OK: [HCL copy+rename] $fc_key: $fc_src -> $dest (rename: $fc_rename)"
      else
        echo "OK: [HCL filecopy] $fc_key: $fc_src -> $dest"
      fi
    else
      echo "⚠️  [HCL filecopy] $fc_key: không thấy source đã stage ($staged) — bỏ qua. Kiểm tra bước stage /tmp/hcl-filecopy-src trong workflow/local-build.sh." >&2
    fi
  done < <(python3 -c "
import json
try:
    d = json.load(open('/tmp/hcl-resolved.json'))
except Exception:
    raise SystemExit
for fc in d.get('file_copies', []):
    src = fc.get('source')
    tgt = fc.get('resolved_target') or fc.get('target')
    rename = fc.get('rename') or ''
    if src and tgt:
        print(f\"{fc.get('key','')}\t{src}\t{tgt}\t{rename}\")
" 2>/dev/null)
else
  echo "⚠️  /tmp/hcl-resolved.json không tồn tại hoặc thiếu python3 — bỏ qua filecopy(source=,target=) theo config.ini." >&2
fi

# user mặc định cho live session
useradd -m -s /bin/bash -G sudo "$OS_USERNAME" || true
[ -d "/home/$OS_USERNAME" ] && chown -R "$OS_USERNAME:$OS_USERNAME" "/home/$OS_USERNAME" 2>/dev/null || true

# Đối với Fluxbox / Flex Edition: chạy lại desktop-fluxbox.sh để đồng bộ đầy đủ cấu hình vào /home/$OS_USERNAME
if ([ "$DE" = "fluxbox" ] || [ "$DE" = "flex" ]) && [ -f /tmp/desktop-fluxbox.sh ]; then
  echo "===== Đồng bộ cấu hình Flex Edition vào user '$OS_USERNAME' ====="
  chmod +x /tmp/desktop-fluxbox.sh
  /tmp/desktop-fluxbox.sh || true
fi
# BUG CŨ: khi DEBUG_MODE=true (set -x ở đầu file), lệnh chpasswd bên dưới
# sẽ bị xtrace in thẳng "OS_USERNAME:OS_PASSWORD" ra install-debug.log —
# log này được upload làm artifact (retention 14 ngày) -> lộ mật khẩu
# plaintext. Tắt xtrace tạm thời quanh đúng 1 dòng nhạy cảm này.
{ set +x; } 2>/dev/null
echo "$OS_USERNAME:$OS_PASSWORD" | chpasswd
[ "$DEBUG_MODE" = "true" ] && set -x

echo "===== sudo không hỏi mật khẩu cho user live (terminal, apt, v.v.) ====="
# Giống lý do bỏ password prompt cho Calamares ở trên: đây là LIVE SESSION,
# user đã autologin thẳng vào desktop (không hề nhập mật khẩu để vào máy),
# nên mỗi lần gõ "sudo ..." trong terminal lại bị hỏi password của chính
# user đó là thừa/khó chịu, không tăng thêm bảo mật thực sự nào (ai ngồi
# trước máy live cũng coi như đã có toàn quyền root rồi, xem ISO này chạy
# hoàn toàn trong RAM). CHỈ áp dụng đúng 1 user live ($OS_USERNAME), không
# đụng tới nhóm sudo nói chung (không ảnh hưởng user khác nếu có ai đó tự
# tạo thêm sau này).
#
# QUAN TRỌNG: đây là tiện lợi CHỈ DÀNH CHO LIVE SESSION — hệ thống THẬT sau
# khi Calamares cài đặt xong PHẢI bị gỡ bỏ, không thì máy cài xong ai đăng
# nhập được cũng sudo tự do không cần mật khẩu (lỗ hổng bảo mật nghiêm
# trọng). Việc gỡ nằm chung trong shellprocess@removeautologin bên dưới
# (đã đổi tên ý nghĩa thành "dọn các tiện lợi chỉ dành cho live session",
# xem chú thích ở khối Calamares users.conf).
mkdir -p /etc/sudoers.d
cat <<EOF > /etc/sudoers.d/90-hyggshi-live-nopasswd
$OS_USERNAME ALL=(ALL) NOPASSWD: ALL
EOF
chmod 440 /etc/sudoers.d/90-hyggshi-live-nopasswd
# visudo -c kiểm tra cú pháp TRƯỚC khi tin file này — sudoers.d lỗi cú pháp
# có thể làm sudo NGỪNG hoạt động hoàn toàn cho MỌI user, kể cả root qua
# sudo (không phải lỗi "chỉ live user", mà lỗi phá cả hệ thống quyền).
if visudo -c -f /etc/sudoers.d/90-hyggshi-live-nopasswd >/dev/null 2>&1; then
  echo "OK: đã ghi /etc/sudoers.d/90-hyggshi-live-nopasswd (chỉ áp dụng cho user '$OS_USERNAME')."
else
  echo "LỖI: cú pháp sai trong sudoers.d vừa ghi — xoá ngay để không phá sudo trên toàn hệ thống." >&2
  rm -f /etc/sudoers.d/90-hyggshi-live-nopasswd
fi

echo "===== Đặt đúng Display Manager mặc định cho từng DE ====="
# ROOT CAUSE bug "LXQt/Cinnamon ra màn hình login của XFCE":
# Debian/Ubuntu giữ DM cũ trong /etc/X11/default-display-manager nếu không
# ghi đè rõ ràng. Khi lightdm đã tồn tại (từ EXTRA_PACKAGES hoặc Recommends),
# nó sẽ được dùng cho cả LXQt/KDE thay vì sddm — khiến màn login trông như XFCE.
# Fix: luôn ghi /etc/X11/default-display-manager đúng theo DE, bất kể thứ tự cài.
case "$DE" in
  kde|lxqt)
    if [ -f /usr/bin/sddm ]; then
      echo "/usr/bin/sddm" > /etc/X11/default-display-manager
      if command -v systemctl >/dev/null 2>&1; then
        systemctl disable lightdm 2>/dev/null || true
        systemctl enable sddm 2>/dev/null || true
      fi
      echo "OK: đặt sddm làm DM mặc định cho DE=$DE"
    else
      echo "CANH BAO: sddm khong tim thay cho DE=$DE" >&2
    fi
    ;;
  gnome)
    if [ -f /usr/sbin/gdm3 ] || [ -f /usr/bin/gdm3 ]; then
      echo "/usr/sbin/gdm3" > /etc/X11/default-display-manager
      if command -v systemctl >/dev/null 2>&1; then
        systemctl disable lightdm 2>/dev/null || true
        systemctl disable sddm 2>/dev/null || true
        systemctl enable gdm3 2>/dev/null || true
      fi
      echo "OK: đặt gdm3 làm DM mặc định cho DE=gnome"
    else
      echo "CANH BAO: gdm3 khong tim thay cho DE=gnome" >&2
    fi
    ;;
  hde)
    if [ -f /usr/sbin/lightdm ]; then
      echo "/usr/sbin/lightdm" > /etc/X11/default-display-manager
      mkdir -p /etc/lightdm/lightdm.conf.d
      printf '[Seat:*]\nuser-session=hde\n' > /etc/lightdm/lightdm.conf.d/50-hde.conf
      if command -v systemctl >/dev/null 2>&1; then
        systemctl disable sddm 2>/dev/null || true
        systemctl disable gdm3 2>/dev/null || true
        systemctl enable lightdm 2>/dev/null || true
      fi
      echo "OK: đặt lightdm làm DM mặc định cho DE=hde"
    else
      echo "CANH BAO: lightdm khong tim thay cho DE=hde" >&2
    fi
    ;;
  fluxbox|flex)
    if [ -f /usr/sbin/lightdm ]; then
      echo "/usr/sbin/lightdm" > /etc/X11/default-display-manager
      mkdir -p /etc/lightdm/lightdm.conf.d
      printf '[Seat:*]\nuser-session=fluxbox\n' > /etc/lightdm/lightdm.conf.d/50-fluxbox.conf
      if command -v systemctl >/dev/null 2>&1; then
        systemctl disable sddm 2>/dev/null || true
        systemctl disable gdm3 2>/dev/null || true
        systemctl enable lightdm 2>/dev/null || true
      fi
      echo "OK: đặt lightdm làm DM mặc định cho DE=$DE"
    else
      echo "CANH BAO: lightdm khong tim thay cho DE=$DE" >&2
    fi
    ;;
  *)
    # XFCE, MATE, Cinnamon dùng LightDM
    if [ -f /usr/sbin/lightdm ]; then
      echo "/usr/sbin/lightdm" > /etc/X11/default-display-manager
      if command -v systemctl >/dev/null 2>&1; then
        systemctl disable sddm 2>/dev/null || true
        systemctl disable gdm3 2>/dev/null || true
        systemctl enable lightdm 2>/dev/null || true
      fi
      echo "OK: đặt lightdm làm DM mặc định cho DE=$DE"
    else
      echo "CANH BAO: lightdm khong tim thay cho DE=$DE" >&2
    fi
    ;;
esac

echo "===== Autologin cho live session (AUTOLOGIN=$AUTOLOGIN) ====="
# QUAN TRỌNG: nếu không bật autologin, live ISO sẽ dừng ở màn hình đăng
# nhập LightDM/SDDM. Không ai chạm tới thì KHÔNG session desktop nào được
# tạo, nghĩa là autostart script set-wallpaper trong branding.sh (chỉ chạy
# lúc có phiên desktop) không bao giờ được thực thi -> nhìn như "hình nền
# không tự apply", dù bản thân script set-wallpaper hoàn toàn không có lỗi.
#
# AUTOLOGIN=false: chỉ đơn giản KHÔNG ghi config autologin — display manager
# (đã cài ở trên theo từng DE) mặc định fallback về màn hình đăng nhập bình
# thường, không cần xoá/undo gì thêm.
if [ "$AUTOLOGIN" != "true" ]; then
  echo "AUTOLOGIN=false — bỏ qua, giữ màn hình đăng nhập mặc định của DM."
elif [ "$DE" = "kde" ]; then
  mkdir -p /etc/sddm.conf.d
  cat <<EOF > /etc/sddm.conf.d/hyggshi-autologin.conf
[Autologin]
User=$OS_USERNAME
Session=plasma
EOF
elif [ "$DE" = "lxqt" ]; then
  # BUG CŨ: nếu để rơi vào nhánh else (lightdm + Session=xfce) như trước khi
  # thêm case này, live ISO chọn LXQt sẽ autologin vào 1 session "xfce" chưa
  # từng được cài (chỉ cài lxqt ở trên) -> đăng nhập xong màn hình đen/lỗi.
  mkdir -p /etc/sddm.conf.d
  cat <<EOF > /etc/sddm.conf.d/hyggshi-autologin.conf
[Autologin]
User=$OS_USERNAME
Session=lxqt
EOF
elif [ "$DE" = "gnome" ]; then
  # GNOME dùng gdm3, không phải lightdm/sddm — cấu hình autologin riêng theo
  # đúng cú pháp custom.conf của gdm3, khác hẳn 2 nhánh trên.
  mkdir -p /etc/gdm3
  if [ -f /etc/gdm3/custom.conf ]; then
    sed -i '/^\[daemon\]/,/^\[/ s/^#\?AutomaticLoginEnable *=.*/AutomaticLoginEnable = true/' /etc/gdm3/custom.conf
    sed -i "/^\[daemon\]/,/^\[/ s/^#\?AutomaticLogin *=.*/AutomaticLogin = $OS_USERNAME/" /etc/gdm3/custom.conf
  else
    cat <<EOF > /etc/gdm3/custom.conf
[daemon]
AutomaticLoginEnable = true
AutomaticLogin = $OS_USERNAME
EOF
  fi
elif [ "$DE" = "mate" ]; then
  mkdir -p /etc/lightdm/lightdm.conf.d
  cat <<EOF > /etc/lightdm/lightdm.conf.d/50-hyggshi-autologin.conf
[Seat:*]
autologin-user=$OS_USERNAME
autologin-user-timeout=0
autologin-session=mate
EOF
elif [ "$DE" = "cinnamon" ]; then
  # Cinnamon dùng slick-greeter (cài bên trên). Nếu slick-greeter đã cài,
  # cấu hình lightdm dùng nó làm greeter-session, tránh màn đăng nhập
  # trông giống XFCE (lightdm-gtk-greeter). Nếu chưa có slick-greeter
  # (fallback cài lightdm-gtk-greeter) thì không set greeter-session.
  mkdir -p /etc/lightdm/lightdm.conf.d
  if dpkg -l slick-greeter 2>/dev/null | grep -q '^ii'; then
    cat <<EOF > /etc/lightdm/lightdm.conf.d/50-hyggshi-autologin.conf
[Seat:*]
autologin-user=$OS_USERNAME
autologin-user-timeout=0
autologin-session=cinnamon
greeter-session=slick-greeter
EOF
  else
    cat <<EOF > /etc/lightdm/lightdm.conf.d/50-hyggshi-autologin.conf
[Seat:*]
autologin-user=$OS_USERNAME
autologin-user-timeout=0
autologin-session=cinnamon
EOF
  fi
elif [ "$DE" = "hde" ]; then
  mkdir -p /etc/lightdm/lightdm.conf.d
  cat <<EOF > /etc/lightdm/lightdm.conf.d/50-hyggshi-autologin.conf
[Seat:*]
autologin-user=$OS_USERNAME
autologin-user-timeout=0
autologin-session=hde
user-session=hde
EOF
elif [ "$DE" = "fluxbox" ] || [ "$DE" = "flex" ]; then
  mkdir -p /etc/lightdm/lightdm.conf.d
  cat <<EOF > /etc/lightdm/lightdm.conf.d/50-hyggshi-autologin.conf
[Seat:*]
autologin-user=$OS_USERNAME
autologin-user-timeout=0
autologin-session=fluxbox
user-session=fluxbox
EOF
else
  # Mặc định: XFCE + lightdm-gtk-greeter
  mkdir -p /etc/lightdm/lightdm.conf.d
  cat <<EOF > /etc/lightdm/lightdm.conf.d/50-hyggshi-autologin.conf
[Seat:*]
autologin-user=$OS_USERNAME
autologin-user-timeout=0
autologin-session=xfce
EOF
fi

echo "===== Auto scale màn hình (AUTOSCALE_DISPLAY=$AUTOSCALE_DISPLAY) ====="
# Mục tiêu: máy có màn hình/độ phân giải khác nhau (laptop HiDPI, VM, máy
# chiếu...) tự dò xrandr và chọn --auto (mode ưu tiên) cho MỌI output đang
# cắm, đồng thời set Xft/DPI hợp lý theo chiều cao thực tế để chữ/icon
# không bị quá nhỏ trên màn HiDPI. Chạy 1 lần mỗi khi có phiên desktop mới
# (autostart), không đụng tới cấu hình đã có nếu user tự chỉnh tay sau đó
# trong cùng phiên (chỉ chạy lúc login).
if [ "$AUTOSCALE_DISPLAY" = "true" ]; then
  mkdir -p /usr/local/bin
  cat <<'SCRIPT' > /usr/local/bin/hyggshi-autoscale.sh
#!/bin/bash
# hyggshi-autoscale.sh — tự dò output + đặt mode/scale màn hình lúc login.
# Không set -e: 1 output lỗi không được làm script chết giữa chừng, các
# output còn lại vẫn phải được xử lý.
LOG="$HOME/.cache/hyggshi-autoscale.log"
mkdir -p "$HOME/.cache"
echo "=== hyggshi-autoscale $(date) ===" >> "$LOG"

command -v xrandr >/dev/null 2>&1 || { echo "Không có xrandr, bỏ qua." >> "$LOG"; exit 0; }

# 1) Với mỗi output đang "connected", bật mode ưu tiên nhất (--auto) của
#    chính nó. An toàn hơn nhiều so với đoán 1 mode cứng, vì mỗi màn hình/
#    máy ảo báo danh sách mode khác nhau.
CONNECTED=$(xrandr --query | awk '/ connected/{print $1}')
for OUT in $CONNECTED; do
  xrandr --output "$OUT" --auto >> "$LOG" 2>&1 \
    || echo "Cảnh báo: xrandr --auto thất bại cho $OUT" >> "$LOG"
done

# 2) Ước lượng DPI/scale từ độ phân giải thật của output chính (đầu tiên),
#    để chữ/icon không bị tí hon trên panel 4K nhưng vẫn giữ 96dpi mặc định
#    cho màn hình phổ thông (không ép scale khi không cần).
PRIMARY=$(echo "$CONNECTED" | head -n1)
if [ -n "$PRIMARY" ]; then
  HEIGHT=$(xrandr --query | awk -v o="$PRIMARY" '$1==o && / connected/{ \
    for(i=1;i<=NF;i++){ if ($i ~ /^[0-9]+x[0-9]+\+/) { split($i,a,"x"); split(a[2],b,"+"); print b[1]; exit } } }')
  if [ -n "$HEIGHT" ] && [ "$HEIGHT" -ge 1440 ] 2>/dev/null; then
    # Màn hình cao >=1440px (2K/4K) -> nâng DPI lên 144 (tương đương scale 1.5x)
    xrdb -merge <<< "Xft.dpi: 144" >> "$LOG" 2>&1 || true
    echo "HiDPI ($PRIMARY, height=$HEIGHT) -> Xft.dpi=144" >> "$LOG"
  fi
fi
echo "xong." >> "$LOG"
SCRIPT
  chmod +x /usr/local/bin/hyggshi-autoscale.sh

  mkdir -p /etc/skel/.config/autostart
  cat <<'DESKTOP' > /etc/skel/.config/autostart/hyggshi-autoscale.desktop
[Desktop Entry]
Type=Application
Name=Hyggshi Auto Scale Display
Exec=/usr/local/bin/hyggshi-autoscale.sh
X-GNOME-Autostart-enabled=true
NoDisplay=true
DESKTOP

  # System-wide (như hyggshi-wallpaper.desktop trong branding.sh) để áp dụng
  # cho MỌI user, kể cả user Calamares tạo sau này chứ không chỉ user live.
  mkdir -p /etc/xdg/autostart
  cp /etc/skel/.config/autostart/hyggshi-autoscale.desktop \
    /etc/xdg/autostart/hyggshi-autoscale.desktop
  echo "OK: đã cài autoscale autostart system-wide."
else
  echo "AUTOSCALE_DISPLAY=false — bỏ qua, không cài autostart autoscale."
fi

echo "===== Calamares: user live đi thẳng vào máy, không hỏi mật khẩu khi setup ====="
# Yêu cầu: live ISO thì autologin cho tiện trải nghiệm (đã xử lý ở khối
# AUTOLOGIN phía trên), nhưng hệ thống THẬT sau khi Calamares cài xong thì
# TẮT autologin để bảo mật hơn — reboot xong phải ra màn hình LightDM hỏi
# username/password, không tự vào thẳng desktop.
# Áp dụng cho module "users" của Calamares (chạy lúc CÀI ĐẶT thật vào đĩa,
# khác với autologin ở live session phía trên):
#   - setRootPassword: false  -> KHÔNG có trang hỏi mật khẩu root riêng.
#   - doAutologin: false      -> KHÔNG tick sẵn "log in automatically";
#     hệ thống sau khi cài xong ra màn hình đăng nhập bình thường (username
#     + password), không tự vào thẳng desktop như live nữa.
#   - allowWeakPasswords: true + password rỗng vẫn qua được -> không bị
#     chặn ở bước "Set up your account" bởi yêu cầu mật khẩu mạnh (user vẫn
#     được TỰ CHỌN đặt password mạnh nếu muốn, chỉ là không ép buộc).
# LƯU Ý: doAutologin: false chỉ quyết định checkbox mặc định trong trang
# "Create your account" và việc module "users" có tự ghi cấu hình autologin
# cho hệ thống đích hay không — nó KHÔNG tự xoá các file cấu hình autologin
# của LIVE SESSION (lightdm.conf.d/50-hyggshi-autologin.conf,
# sddm.conf.d/hyggshi-autologin.conf, gdm3/custom.conf...) mà chính
# desktop.sh đã ghi vào squashfs ở khối AUTOLOGIN phía trên — squashfs đó
# được Calamares (unpackfs) chép y nguyên sang đĩa, nên nếu không dọn thì
# hệ thống thật vẫn autologin dù users.conf đã tắt. Việc dọn các file đó
# nằm ở khối "shellprocess@removeautologin" ngay bên dưới.
if command -v calamares >/dev/null 2>&1; then
  mkdir -p /etc/calamares/modules
  cat <<EOF > /etc/calamares/modules/users.conf
---
defaultGroups:
  - sudo
  - live
  - network
  - plugdev
  - video
  - audio
autologinGroup: autologin
doAutologin: false
sudoersGroup: sudo
setRootPassword: false
doReusePassword: true
allowWeakPasswords: true
allowWeakPasswordsDefault: true
userShell: /bin/bash
hostname: $OS_HOSTNAME
EOF
  echo "OK: đã ghi /etc/calamares/modules/users.conf (tắt autologin cho hệ thống thật, không ép mật khẩu mạnh)."

  echo "===== Calamares: xoá các tiện lợi CHỈ DÀNH CHO LIVE SESSION khỏi hệ thống thật ====="
  # shellprocess@removeautologin — job Calamares chạy TRONG chroot của hệ
  # thống đích (dontChroot: false), ngay trước lúc umount, để dọn sạch mọi
  # cấu hình chỉ hợp lý cho LIVE SESSION (autologin + sudo không mật khẩu)
  # mà desktop.sh đã ghi ở trên nhưng bị unpackfs chép nhầm sang cài đặt
  # thật. Giữ nguyên tên job "removeautologin" (đã được chèn vào
  # settings.conf từ trước, đổi tên sẽ phải sửa lại sed anchor phía dưới
  # không cần thiết) dù giờ dọn thêm cả sudoers — về bản chất vẫn là 1 việc:
  # "dọn mọi thứ live-only trước khi giao máy cho user thật".
  # Xoá/an toàn cho MỌI display manager (mate/cinnamon/xfce dùng lightdm,
  # kde/lxqt dùng sddm, gnome dùng gdm3) — lệnh nào không áp dụng cho DE
  # đang build thì đơn giản là no-op (file không tồn tại, "|| true").
  #
  # BUG VỪA PHÁT HIỆN (regression): job này TRƯỚC ĐÂY còn có tên
  # "shellprocess@removeuser" và có xoá luôn tài khoản + home của user live
  # (comment cũ đã nói vậy), nhưng lúc gộp vào "removeautologin" thì lệnh
  # userdel bị RỚT MẤT — kết quả: user live ($OS_USERNAME, vd "hyggshi")
  # cùng /home/$OS_USERNAME của nó sống sót nguyên vẹn trên hệ thống đã cài,
  # song song với tài khoản thật user tự tạo trong Calamares (nếu họ gõ
  # username khác, vd "my") -> 2 thư mục trong /home, folder mới bị chặn
  # quyền truy cập vì đang login bằng account live cũ.
  # Ghi 1 script cleanup riêng (thay vì nhét hết vào 1 dòng exec YAML) để dễ
  # đọc/debug, và AN TOÀN: chỉ xoá user live nếu phát hiện có ÍT NHẤT 1 user
  # thật KHÁC (uid 1000-59999, khác $OS_USERNAME) đã được Calamares tạo —
  # tức là user đã đổi username khi cài. Nếu user giữ nguyên username cũ
  # (gõ lại đúng "$OS_USERNAME" ở bước Create your account) thì KHÔNG xoá,
  # vì lúc đó chính tài khoản đó là tài khoản thật.
  mkdir -p /etc/calamares/modules
  cat <<EOF > /usr/local/sbin/hyggshi-cleanup-live-user.sh
#!/bin/sh
set -e
LIVE_USER="$OS_USERNAME"
OTHER_USER=\$(awk -F: -v lu="\$LIVE_USER" '\$3>=1000 && \$3<60000 && \$1!=lu {print \$1; exit}' /etc/passwd)
if [ -n "\$OTHER_USER" ] && id "\$LIVE_USER" >/dev/null 2>&1; then
  echo "hyggshi-cleanup-live-user: phat hien user that '\$OTHER_USER' khac user live '\$LIVE_USER' -> xoa user live."
  userdel -r "\$LIVE_USER" 2>/dev/null || userdel "\$LIVE_USER" 2>/dev/null || true
  rm -rf "/home/\$LIVE_USER" 2>/dev/null || true
else
  echo "hyggshi-cleanup-live-user: khong co user that nao khac '\$LIVE_USER' -> giu nguyen, khong xoa."
fi
EOF
  chmod 755 /usr/local/sbin/hyggshi-cleanup-live-user.sh
  echo "OK: đã ghi /usr/local/sbin/hyggshi-cleanup-live-user.sh (LIVE_USER=$OS_USERNAME)."

  # QUAN TRỌNG (đây là root cause thật sự của toàn bộ bug sudoers/autologin
  # sống sót, xác nhận qua session.log lúc cài thật):
  # Calamares tra config của 1 job INSTANCE (dạng "module@instance") theo
  # TÊN INSTANCE, tức phải là "<instance>.conf" (ở đây là
  # "removeautologin.conf") — KHÔNG PHẢI "<module>-<instance>.conf". Bản cũ
  # ghi nhầm thành "shellprocess-removeautologin.conf" nên Calamares không
  # tìm thấy config, fallback tìm theo tên MODULE gốc "shellprocess.conf"
  # (cũng không có luôn), rồi load job với "No commands to execute" — job
  # chạy "thành công" trong log nhưng thực chất KHÔNG LÀM GÌ CẢ. Đây là lý
  # do 90-hyggshi-live-nopasswd và autologin sống sót nguyên vẹn dù mọi thứ
  # khác (ghi file, chèn vào sequence) đều đúng.
  cat <<'EOF' > /etc/calamares/modules/removeautologin.conf
---
dontChroot: false
timeout: 30
script:
  - "rm -f /etc/lightdm/lightdm.conf.d/50-hyggshi-autologin.conf"
  - "rm -f /etc/sddm.conf.d/hyggshi-autologin.conf"
  - "sh -c \"if [ -f /etc/gdm3/custom.conf ]; then sed -i -E 's/^#?[[:space:]]*AutomaticLoginEnable[[:space:]]*=.*/AutomaticLoginEnable = false/' /etc/gdm3/custom.conf; sed -i -E 's/^#?[[:space:]]*AutomaticLogin[[:space:]]*=.*/#AutomaticLogin =/' /etc/gdm3/custom.conf; fi; true\""
  - "rm -f /etc/sudoers.d/90-hyggshi-live-nopasswd"
  - "sh -c \"[ -x /usr/local/sbin/hyggshi-cleanup-live-user.sh ] && /usr/local/sbin/hyggshi-cleanup-live-user.sh || true\""
  - "rm -f /usr/local/sbin/hyggshi-cleanup-live-user.sh"
  - "sh -c \"! test -e /etc/sudoers.d/90-hyggshi-live-nopasswd && ! test -e /etc/lightdm/lightdm.conf.d/50-hyggshi-autologin.conf && ! test -e /etc/sddm.conf.d/hyggshi-autologin.conf\""
EOF
  echo "OK: đã ghi /etc/calamares/modules/removeautologin.conf (tên file PHẢI khớp instance id, không phải module-instance)."

  echo "===== Đăng ký instance shellprocess@removeautologin + chèn vào sequence ====="
  if [ -f /etc/calamares/settings.conf ]; then
    # Calamares KHÔNG tự suy ra config của custom shellprocess instance từ
    # tên file. Instance phải được khai báo rõ trong settings.conf:
    #   id: removeautologin
    #   module: shellprocess
    #   config: removeautologin.conf
    # Nếu thiếu block này, shellprocess@removeautologin có thể không dùng
    # removeautologin.conf và cleanup user/autologin/sudoers sẽ không chạy.
    if ! grep -Eq '^\s*-\s*id:[[:space:]]*removeautologin[[:space:]]*$' /etc/calamares/settings.conf; then
      if grep -Eq '^instances:[[:space:]]*$' /etc/calamares/settings.conf; then
        sed -i '/^instances:[[:space:]]*$/a - id: removeautologin\n  module: shellprocess\n  config: removeautologin.conf' /etc/calamares/settings.conf
      else
        sed -i '/^sequence:[[:space:]]*$/i instances:\n- id: removeautologin\n  module: shellprocess\n  config: removeautologin.conf\n' /etc/calamares/settings.conf
      fi
    fi

    if grep -Eq '^\s*-\s*id:[[:space:]]*removeautologin[[:space:]]*$' /etc/calamares/settings.conf; then
      echo "OK: đã đăng ký instance removeautologin -> shellprocess / removeautologin.conf."
    else
      echo "LỖI NGHIÊM TRỌNG: không đăng ký được instance removeautologin trong settings.conf." >&2
      cat /etc/calamares/settings.conf >&2
      exit 1
    fi

    if grep -Eq '^\s*-\s*shellprocess@removeautologin\s*$' /etc/calamares/settings.conf; then
      echo "settings.conf đã có shellprocess@removeautologin trong sequence — bỏ qua, không chèn trùng."
    else
      # Anchor chính vào "- packages": module này CHẮC CHẮN có trong sequence vì
      # chính desktop.sh vừa ghi /etc/calamares/modules/packages.conf ở
      # trên (mục "Ghi đè packages.conf"). Chèn SAU "packages" (job purge
      # gói live chạy gần cuối exec sequence) để đảm bảo job xoá autologin
      # chạy sau khi mọi thứ khác đã xong, ngay trước umount. Giữ đúng
      # nguyên tắc thụt lề động (dùng \1) như khối chèn "license" ở dưới,
      # tránh lỗi YAML fold dòng khi indent gốc khác 2 space.
      sed -i -E 's/^([[:space:]]*)-[[:space:]]*packages[[:space:]]*$/&\n\1- shellprocess@removeautologin/' /etc/calamares/settings.conf

      # FALLBACK: nếu calamares-settings-debian trên nhánh trixie hiện tại
      # đổi format/tên job "packages" (khác version, khác cấu trúc YAML) thì
      # anchor trên sẽ không khớp và KHÔNG được chèn — trước đây trường hợp
      # này chỉ in CẢNH BÁO rồi build vẫn tiếp tục, kết quả là ISO xuất xưởng
      # với sudoers NOPASSWD + autologin sống sót nguyên vẹn sau khi cài thật
      # (đây chính là bug đã gặp: sau Calamares + reboot, "sudo apt update"
      # không hỏi mật khẩu và cũng không có màn hình đăng nhập). Anchor dự
      # phòng vào "- umount" (job gần như luôn có, luôn là bước chroot cuối
      # cùng) và chèn TRƯỚC nó để job vẫn chạy trong lúc còn chroot.
      if ! grep -Eq '^\s*-\s*shellprocess@removeautologin\s*$' /etc/calamares/settings.conf; then
        echo "CẢNH BÁO: không tìm thấy pattern '- packages', thử anchor dự phòng '- umount'..." >&2
        sed -i -E 's/^([[:space:]]*)-[[:space:]]*umount[[:space:]]*$/\1- shellprocess@removeautologin\n&/' /etc/calamares/settings.conf
      fi

      if grep -Eq '^\s*-\s*shellprocess@removeautologin\s*$' /etc/calamares/settings.conf; then
        echo "OK: đã chèn 'shellprocess@removeautologin' vào sequence."
        echo "--- settings.conf (instance + sequence, để kiểm tra trong build log) ---"
        grep -A 8 '^instances:' /etc/calamares/settings.conf || true
        grep -A 30 '^sequence:' /etc/calamares/settings.conf || true
      else
        # KHÔNG chỉ warn rồi cho qua nữa: đây là lỗ hổng bảo mật thật sự
        # (NOPASSWD sudo + autologin sống sót sang hệ thống đã cài đặt thật)
        # nên phải làm FAIL cả build để không lỡ tay xuất xưởng ISO lỗi.
        echo "LỖI NGHIÊM TRỌNG: không tìm được cả 2 anchor ('packages' và 'umount') trong" >&2
        echo "/etc/calamares/settings.conf để chèn 'shellprocess@removeautologin'. Nếu build tiếp" >&2
        echo "tục, ISO xuất ra sẽ để lại sudoers NOPASSWD + autologin trên hệ thống cài thật." >&2
        echo "--- settings.conf hiện tại (để debug) ---" >&2
        cat /etc/calamares/settings.conf >&2
        exit 1
      fi
    fi
  else
    echo "LỖI NGHIÊM TRỌNG: /etc/calamares/settings.conf không tồn tại — không thể chèn" >&2
    echo "shellprocess@removeautologin, ISO sẽ để lại sudoers NOPASSWD + autologin sau khi cài thật." >&2
    exit 1
  fi
else
  echo "Calamares chưa được cài (xem cảnh báo phía trên) — bỏ qua bước ghi users.conf."
fi

# ============================================================
# >>> THÊM MỚI: LICENSE MODULE <<<
# Trang "License" của Calamares (module "license") hiển thị thoả thuận
# bản quyền / third-party software TRƯỚC bước locale, để user tick đồng ý
# trước khi cài. Module này KHÔNG có sẵn trong sequence mặc định của
# calamares-settings-debian nên phải: (1) ghi license.conf, (2) chèn
# "license" vào sequence của settings.conf. Chỉ làm khi calamares thật sự
# đã cài được (cùng điều kiện với users.conf ở trên) — nếu không có
# calamares thì ghi config này vô nghĩa.
if command -v calamares >/dev/null 2>&1; then
  echo "===== Ghi /etc/calamares/modules/license.conf ====="
  # Copy sẵn file LICENSE của Hyggshi OS vào chroot để Calamares hiển thị
  # NGAY trong app (entry "url: file://..." — Calamares đọc file local khi
  # url có scheme file://) thay vì chỉ mở link ngoài — user cài offline
  # (live USB không mạng) vẫn đọc được nội dung đầy đủ.
  # Dùng TẠM thẳng file LICENSE sẵn có ở root repo (Hyggshi-OS-Research-Technology/
  # Hyggshi-OS, file "LICENSE" cạnh README.md) thay vì tạo riêng 1 file
  # HYGGSHI_LICENSE.txt — workflow .yml cần copy file này vào /tmp/LICENSE
  # trong chroot TRƯỚC khi chạy desktop.sh (xem hướng dẫn thêm dòng copy
  # trong Build-Hyggshi-OS-ISO.yml, chỗ đang copy kernel-tuning.sh).
  mkdir -p /usr/share/hyggshi-os
  if [ -f /tmp/LICENSE ]; then
    cp /tmp/LICENSE /usr/share/hyggshi-os/LICENSE.txt
  else
    # Fallback tối thiểu nếu build không truyền sẵn file LICENSE qua /tmp —
    # tránh field "file:" trỏ tới đường dẫn không tồn tại làm Calamares lỗi
    # ở bước License (không mở được nội dung).
    cat <<'LICTXT' > /usr/share/hyggshi-os/LICENSE.txt
Hyggshi OS — HOSL-1.3 / MIT
Xem đầy đủ tại: https://hyggshi-os-website.pages.dev/license
LICTXT
    echo "CẢNH BÁO: không tìm thấy /tmp/LICENSE — đã ghi license.conf với nội dung rút gọn. Kiểm tra lại bước copy LICENSE trong .yml." >&2
  fi

  mkdir -p /etc/calamares/modules
  cat <<'EOF' > /etc/calamares/modules/license.conf
---
# Key HỢP LỆ của module license theo license.schema.yaml của Calamares
# (như nhau trên 3.2.x/3.3.x, additionalProperties:false):
#   id, name, vendor, type, url, required, expand
# required:true là cách DUY NHẤT bắt tick "I accept..." mới Next được —
# LicensePage.cpp: m_isNextEnabled = checked || m_allLicensesOptional, nên
# mọi entry optional (hoặc key lạ như "isMandatory"/"isOptedIn"/"file" bị
# schema bỏ qua LẶNG LẼ — bug cũ khiến checkbox bị làm ngơ) thì Next luôn
# sáng. url file:// hiển thị nội dung inline (offline được), http(s) hiện
# nút mở browser. bản sao trong repo: iso-config/calamares/modules/license.conf
entries:
  - id:          "hyggshi-os-license"
    name:        "Hyggshi OS"
    vendor:      "Hyggshi OS Research Technology (HORT)"
    url:         "file:///usr/share/hyggshi-os/LICENSE.txt"
    required:    true
  - id:          "hyggshi-os-license-web"
    name:        "Hyggshi OS — license (online)"
    vendor:      "Hyggshi OS Research Technology (HORT)"
    url:         "https://hyggshi-os-website.pages.dev/license"
    required:    true
EOF
  echo "OK: đã ghi /etc/calamares/modules/license.conf"

  echo "===== Chèn 'license' vào sequence (settings.conf) — sau welcome, trước locale ====="
  if [ -f /etc/calamares/settings.conf ]; then
    if grep -Eq '^\s*-\s*license\s*$' /etc/calamares/settings.conf; then
      echo "settings.conf đã có 'license' trong sequence từ trước — bỏ qua, không chèn trùng."
    else
      # Chỉ chèn nếu dòng "- welcome" thực sự có trong khối show — nếu
      # calamares-settings-debian đổi format (khác thụt lề/quote) ở version
      # mới hơn, sed sẽ KHÔNG khớp gì và không chèn được gì cả -> phải kiểm
      # tra lại bằng grep bên dưới, không được coi exit code 0 của sed là
      # "đã chèn thành công".
      #
      # QUAN TRỌNG: KHÔNG hardcode số cột thụt lề (trước đây dùng cứng 4
      # space "    - license") — calamares-settings-debian thường thụt lề
      # "- welcome" bằng 2 space, nên dòng chèn cứng 4 space bị THỤT SÂU HƠN
      # dòng "- welcome" phía trên. Với YAML, một dòng "- license" thụt sâu
      # hơn ngay sau một scalar list item ("- welcome") KHÔNG được hiểu là
      # phần tử anh em cùng cấp, mà bị gộp (folded) vào làm PHẦN TIẾP THEO
      # của chuỗi "welcome", ra một item DUY NHẤT là "welcome - license".
      # Calamares sau đó cố nạp module tên "welcome - license" (không tồn
      # tại) -> lỗi "Calamares Initialization Failed" với thông báo
      # "welcome - license@welcome - license". Fix: dùng nhóm bắt
      # (\1 = phần thụt lề thật sự của dòng "- welcome") và chèn dòng mới
      # với ĐÚNG thụt lề đó, đảm bảo "- license" luôn là anh em cùng cấp
      # với "- welcome" bất kể file gốc thụt lề bao nhiêu space.
      sed -i -E 's/^([[:space:]]*)-[[:space:]]*welcome[[:space:]]*$/&\n\1- license/' /etc/calamares/settings.conf

      if grep -Eq '^\s*-\s*license\s*$' /etc/calamares/settings.conf; then
        echo "OK: đã chèn 'license' vào sequence."
      else
        echo "CẢNH BÁO: không tìm thấy pattern '- welcome' để chèn 'license' —" >&2
        echo "kiểm tra thủ công /etc/calamares/settings.conf, có thể format khác chuẩn." >&2
      fi
    fi
    echo "--- settings.conf (đoạn sequence) ---"
    grep -A 20 '^sequence:' /etc/calamares/settings.conf || true
  else
    echo "CẢNH BÁO: /etc/calamares/settings.conf không tồn tại — bỏ qua chèn license module." >&2
  fi
else
  echo "Calamares chưa được cài — bỏ qua bước ghi license.conf."
fi
# >>> HẾT PHẦN THÊM MỚI: LICENSE MODULE <<<
# ============================================================

# ============================================================
# Swap RAM (zram) — Áp dụng khi có cấu hình swap (config.ini / env) hoặc edition=lite
# Hoạt động trên cả Debian, Ubuntu và Linux Mint.
# ============================================================
SWAP_MODE_VAL="${HCL_SWAP_MODE:-${SWAP_MODE:-fixed}}"
SWAP_MB_VAL="${HCL_SWAP_MB:-${SWAP_MB:-0}}"
SWAP_ENABLED=false

if [ "$SWAP_MODE_VAL" != "off" ] && [ -n "$SWAP_MB_VAL" ] && [ "$SWAP_MB_VAL" -gt 0 ] 2>/dev/null; then
  SWAP_ENABLED=true
elif [ "$SWAP_MODE_VAL" != "off" ] && [ "$SWAP_MODE_VAL" != "false" ] && [ -n "$SWAP_MODE_VAL" ]; then
  SWAP_ENABLED=true
elif [ "$EDITION" = "lite" ]; then
  SWAP_ENABLED=true
fi

if [ "$SWAP_ENABLED" = "true" ]; then
  echo "===== Thiết lập Swap RAM (zram-tools) (mode=$SWAP_MODE_VAL, size=${SWAP_MB_VAL}MB, edition=$EDITION) ====="
  apt-get install -y zram-tools || echo "CẢNH BÁO: không cài được zram-tools." >&2

  mkdir -p /etc/default /etc/modules-load.d
  echo "zram" > /etc/modules-load.d/zram.conf

  ZRAM_CONF=$(hyggshi_zram_conf "$EDITION" "$SWAP_MB_VAL")
  echo "$ZRAM_CONF" > /etc/default/zramswap
  echo "Đã ghi /etc/default/zramswap:"
  cat /etc/default/zramswap

  if command -v systemctl >/dev/null 2>&1; then
    systemctl enable zramswap.service 2>/dev/null || true
  fi
else
  echo "Swap RAM (zram): tắt hoặc không cấu hình (mode=$SWAP_MODE_VAL)."
fi

# ============================================================
# Edition (kernel tuning) — CHỈ áp dụng cho Debian, theo đúng yêu cầu
# ("arch và debian thêm tuỳ chọn chỉnh thông số kernel"). Ubuntu/Mint chạy
# chung script này nhưng không áp dụng, để không đổi hành vi đã ổn định.
# ============================================================
if [ "$BASE_DISTRO" = "debian" ]; then
  echo "===== Áp dụng Edition=$EDITION (kernel sysctl tuning) ====="
  mkdir -p /etc/sysctl.d
  hyggshi_sysctl_conf "$EDITION" > /etc/sysctl.d/99-hyggshi-tuning.conf

  EDITION_PKGS=$(hyggshi_edition_packages_apt "$EDITION" "$SWAP_ENABLED")
  if [ -n "$EDITION_PKGS" ]; then
    echo "Gói thêm cho edition '$EDITION': $EDITION_PKGS"
    apt-get install -y $EDITION_PKGS || true
  fi

  # Mask service nền không cần cho lite — dùng `systemctl mask` (không phải
  # disable) để không service nào, kể cả do gói khác kéo vào sau, tự bật lại.
  # `|| true`: service chưa cài (chưa có unit) không được làm fail cả build.
  for svc in $(hyggshi_edition_services_mask "$EDITION"); do
    echo "Mask service '$svc' cho edition '$EDITION'"
    systemctl mask "$svc" 2>/dev/null || true
  done
fi

# ===== Cinnamon: nút menu trên panel dùng logo Hyggshi =====
# Applet menu@cinnamon.org mặc định hiện logo kiểu Mint/Cinnamon (không phải
# icon theme nên không bị đổi khi gỡ Mint-Y). Ghi cấu hình applet (instance 0
# trong layout mặc định) để dùng ảnh logo Hyggshi do branding.sh ghi vào
# /usr/share/pixmaps/hyggshi-logo.png.
if [ "$DE" = "cinnamon" ]; then
  MENU_CFG_JSON='{"menu-icon-custom":{"type":"switch","default":false,"value":true},"menu-icon":{"type":"iconfilechooser","default":"","value":"/usr/share/pixmaps/hyggshi-logo.png"}}'
  for cfg_home in /etc/skel "/home/$OS_USERNAME"; do
    [ -d "$cfg_home" ] || continue
    mkdir -p "$cfg_home/.config/cinnamon/spices/menu@cinnamon.org"
    printf '%s\n' "$MENU_CFG_JSON" > "$cfg_home/.config/cinnamon/spices/menu@cinnamon.org/0.json"
  done
  [ -d "/home/$OS_USERNAME" ] && chown -R "$OS_USERNAME:$OS_USERNAME" "/home/$OS_USERNAME/.config" 2>/dev/null || true
  echo "OK: Cinnamon menu applet dùng logo Hyggshi."
fi

# ===== Linux Mint: gỡ icon theme + artwork của Mint =====
# Mint repo kéo theo mint-y-icons / mint-x-icons / mint-l-icons (icon theme)
# và mint-artwork / mint-backgrounds-* / mint-themes (logo, hình nền, theme
# Mint). Hyggshi OS dùng Hyggshi-Icons + logo Hyggshi nên gỡ chúng đi.
# An toàn: mô phỏng trước (apt-get -s) và HUỶ việc gỡ nếu nó kéo theo gỡ
# desktop/greeter/installer — khi đó chỉ xoá thư mục icon theme Mint và ghim
# apt để không bị cài lại.
if [ "$BASE_DISTRO" = "linuxmint" ]; then
  echo "===== Gỡ icon theme + artwork của Linux Mint ====="
  MINT_ICON_PKGS="mint-y-icons mint-x-icons mint-l-icons"
  MINT_ART_PKGS="mint-artwork mint-backgrounds-wilma mint-backgrounds-xia mint-backgrounds-zena mint-backgrounds-virginia mint-backgrounds-victoria mint-backgrounds-vera mint-backgrounds-vanessa mint-backgrounds-una mint-backgrounds-ulyana mint-backgrounds-ulyssa mint-backgrounds-uma mint-themes mint-y-theme"
  MINT_REMOVE_CANDIDATES=""
  for pkg in $MINT_ICON_PKGS $MINT_ART_PKGS; do
    dpkg -s "$pkg" > /dev/null 2>&1 && MINT_REMOVE_CANDIDATES="$MINT_REMOVE_CANDIDATES $pkg"
  done
  if [ -n "$MINT_REMOVE_CANDIDATES" ]; then
    echo "Gói Mint tìm thấy:$MINT_REMOVE_CANDIDATES"
    MINT_SIM="$(apt-get -s purge $MINT_REMOVE_CANDIDATES 2>/dev/null | grep '^Remv ' || true)"
    # Những gói KHÔNG được phép bị kéo theo khi gỡ.
    if echo "$MINT_SIM" | grep -Eq '^Remv (cinnamon|cinnamon-core|cinnamon-common|cinnamon-desktop-environment|nemo|lightdm|slick-greeter|calamares|ubuntu-desktop|xfce4|lxqt|task-)'; then
      echo "⚠️  Gỡ gói Mint sẽ kéo theo gỡ desktop/installer — bỏ qua purge, chỉ xoá thư mục icon theme Mint."
    else
      apt-get purge -y $MINT_REMOVE_CANDIDATES || echo "⚠️  apt purge gói Mint lỗi — sẽ xoá thư mục icon theme Mint thủ công."
    fi
  else
    echo "Không có gói icon/artwork Mint nào được cài."
  fi

  # Ghim để apt không tự kéo lại các gói này (kể cả qua Recommends).
  mkdir -p /etc/apt/preferences.d
  {
    for pkg in $MINT_ICON_PKGS $MINT_ART_PKGS; do
      printf 'Package: %s\nPin: release *\nPin-Priority: -1\n\n' "$pkg"
    done
  } > /etc/apt/preferences.d/99-hyggshi-no-mint-artwork

  # Xoá sạch thư mục icon theme Mint còn sót (kể cả khi purge bị bỏ qua).
  for d in /usr/share/icons/Mint-*; do
    [ -d "$d" ] && { echo "Xoá $d"; rm -rf "$d"; }
  done
  rm -rf /usr/share/linuxmint/logos 2>/dev/null || true

  # Icon theme mặc định không được trỏ về Mint-* nữa (dconf/gsettings override).
  if grep -rlE "icon-theme='Mint-" /etc/dconf /usr/share/glib-2.0/schemas 2>/dev/null | grep -q .; then
    echo "⚠️  Còn cấu hình trỏ về icon theme Mint trong dconf/schemas — kiểm tra lại:"
    grep -rnE "icon-theme='Mint-" /etc/dconf /usr/share/glib-2.0/schemas 2>/dev/null || true
  fi
  command -v gtk-update-icon-cache > /dev/null 2>&1 \
    && gtk-update-icon-cache -f -q /usr/share/icons/hicolor 2>/dev/null || true
  command -v dconf > /dev/null 2>&1 && dconf update 2>/dev/null || true
fi

if mountpoint -q /var/cache/apt/archives; then
  echo "APT cache được bind-mount từ host — giữ nguyên kho .deb để tái sử dụng ở các lần build sau."
else
  apt-get clean
fi
rm -rf /var/lib/apt/lists/*

echo "===== Dọn thêm để giảm kích thước ISO (doc/man sót từ base debootstrap, cache, log) ====="
# path-exclude ở ĐẦU file chỉ chặn được các gói cài SAU nó trong desktop.sh
# này — base rootfs debootstrap (chạy TRƯỚC desktop.sh, ở build.sh trên
# host) có thể đã unpack sẵn doc/man cho các gói base trước khi ta kịp cài
# dpkg.cfg.d. Dọn nốt phần còn sót ở đây.
#
# Giữ lại copyright (yêu cầu Debian Policy §12.5) bằng cách backup ra /tmp
# TRƯỚC khi xoá /usr/share/doc, rồi khôi phục lại đúng cấu trúc
# <package>/copyright sau khi xoá phần còn lại.
if [ -d /usr/share/doc ]; then
  while IFS= read -r d || [ -n "$d" ]; do
    if [ -f "$d/copyright" ]; then
      cp "$d/copyright" "/tmp/$(basename "$d")-copyright" 2>/dev/null || true
    fi
  done < <(find /usr/share/doc -mindepth 1 -maxdepth 1 -type d 2>/dev/null; true) || true
fi
rm -rf /usr/share/doc/* /usr/share/man/* /usr/share/info/* /usr/share/groff/* 2>/dev/null || true
mkdir -p /usr/share/doc
for f in /tmp/*-copyright; do
  [ -f "$f" ] || continue
  pkgname="$(basename "$f" -copyright)"
  mkdir -p "/usr/share/doc/$pkgname" 2>/dev/null || true
  mv "$f" "/usr/share/doc/$pkgname/copyright" 2>/dev/null || true
done

# Dọn các locale không dùng (chỉ giữ en*, vi*, locale.alias để tiết kiệm ~200MB)
if [ -d /usr/share/locale ]; then
  find /usr/share/locale -mindepth 1 -maxdepth 1 ! -name 'en*' ! -name 'vi*' ! -name 'locale.alias' -exec rm -rf {} + 2>/dev/null || true
fi

# Dọn Python bytecode cache, debconf backups, dpkg backups
find /usr -type d -name __pycache__ -exec rm -rf {} + 2>/dev/null || true
find /usr -type f -name '*.pyc' -delete 2>/dev/null || true
rm -f /var/cache/debconf/*-old /var/lib/dpkg/*-old 2>/dev/null || true

# Cache/log/tmp không cần đóng gói trong ISO — hệ thống tự tạo lại lúc chạy
# thật. truncate thay vì rm cho log hệ thống vẫn muốn giữ file (một số
# service không tự tạo lại file nếu thiếu, chỉ ghi tiếp vào file rỗng).
rm -rf /var/cache/apt/archives/*.deb /tmp/* /var/tmp/* 2>/dev/null || true
find /var/log -type f -exec truncate -s 0 {} \; 2>/dev/null || true

# Colloid được cài vào /usr/share/themes rồi xoá repo /tmp, không còn .git thừa.
# Dọn phòng chống thừa nếu có file .git sót lại.
rm -rf /usr/share/themes/Colloid-Light/.git \
        /usr/share/themes/Colloid-Dark/.git \
        /usr/share/themes/Skeuos-Blue-Dark/.git \
        /usr/share/themes/Skeuos-Blue-Dark-XFWM/.git 2>/dev/null || true

echo "Checkpoint kernel CUỐI desktop.sh: $(ls /boot/vmlinuz-* 2>/dev/null || echo 'KHÔNG CÓ FILE')"
echo "===== desktop.sh xong ====="
