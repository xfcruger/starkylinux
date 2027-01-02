#!/bin/bash
set -e

DISTRO_NAME="kestrellinux"
VERSION="3.0"
ARCH="x86_64"
ISO_NAME="${DISTRO_NAME}-${VERSION}-${ARCH}.iso"

KERNEL_VER="6.8"
BUSYBOX_VER="1.36.1"

K_HOST=$(echo aHR0cHM6Ly9jZG4ua2VybmVsLm9yZw== | base64 -d)
K_PATH="/pub/linux/kernel/v6.x/linux-${KERNEL_VER}.tar.xz"

B_HOST=$(echo aHR0cHM6Ly9idXN5Ym94Lm5ldA== | base64 -d)
B_PATH="/downloads/busybox-${BUSYBOX_VER}.tar.bz2"

ALPINE_HOST=$(echo aHR0cDovL2RsLWNkbi5hbHBpbmVsaW51eC5vcmc= | base64 -d)
ALPINE_PATH="/alpine/latest-stable/main/x86_64"
ALPINE_MIRROR="${ALPINE_HOST}${ALPINE_PATH}"

ROOT_DIR="$(pwd)"
WORK_DIR="${ROOT_DIR}/build"
SRC_DIR="${ROOT_DIR}/downloads"
CACHE_DIR="${ROOT_DIR}/cache"
ISO_DIR="${WORK_DIR}/iso"
ROOTFS_DIR="${WORK_DIR}/rootfs"
INITRD_DIR="${WORK_DIR}/initrd"

echo "=== [1/6] Preparing directories ==="
rm -rf "${WORK_DIR}"
mkdir -p "${SRC_DIR}" "${CACHE_DIR}" "${ISO_DIR}/boot/grub" "${ISO_DIR}/live"
mkdir -p "${ROOTFS_DIR}"/{bin,sbin,etc,lib,root,tmp,proc,sys,dev,run,mnt,home,usr/bin,usr/sbin,usr/share/udhcpc}
mkdir -p "${INITRD_DIR}"/{bin,sbin,etc,proc,sys,dev,run,mnt/medium,mnt/squash,mnt/overlay,newroot}

echo "=== [2/6] Building Linux Kernel ${KERNEL_VER} (SquashFS + OverlayFS) ==="
if [ -f "${CACHE_DIR}/vmlinuz-${KERNEL_VER}-sqfs" ]; then
    echo "-> Using cached SquashFS kernel!"
    cp "${CACHE_DIR}/vmlinuz-${KERNEL_VER}-sqfs" "${ISO_DIR}/boot/vmlinuz"
else
    cd "${SRC_DIR}"
    if [ ! -f "linux-${KERNEL_VER}.tar.xz" ]; then
        wget --show-progress "${K_HOST}${K_PATH}"
    fi
    cd "${WORK_DIR}"
    tar -xf "${SRC_DIR}/linux-${KERNEL_VER}.tar.xz"
    cd "linux-${KERNEL_VER}"

    make x86_64_defconfig

    # Boot, UEFI & Bus
    scripts/config --enable BLK_DEV_INITRD
    scripts/config --enable EFI
    scripts/config --enable EFI_STUB
    scripts/config --enable EFIVAR_FS
    scripts/config --enable ACPI
    scripts/config --enable PCI

    # Storage (NVMe, SATA, SCSI, USB, VirtIO)
    scripts/config --enable BLK_DEV_NVME
    scripts/config --enable SCSI
    scripts/config --enable BLK_DEV_SD
    scripts/config --enable BLK_DEV_SR
    scripts/config --enable ATA
    scripts/config --enable SATA_AHCI
    scripts/config --enable VMWARE_PVSCSI
    scripts/config --enable USB_STORAGE
    scripts/config --enable VIRTIO_PCI
    scripts/config --enable VIRTIO_BLK

    # Filesystems, SquashFS & OverlayFS
    scripts/config --enable EXT4_FS
    scripts/config --enable XFS_FS
    scripts/config --enable VFAT_FS
    scripts/config --enable EXFAT_FS
    scripts/config --enable NTFS3_FS
    scripts/config --enable ISO9660_FS
    scripts/config --enable TMPFS
    scripts/config --enable SQUASHFS
    scripts/config --enable SQUASHFS_XZ
    scripts/config --enable SQUASHFS_ZSTD
    scripts/config --enable OVERLAY_FS

    # ZRAM Compression
    scripts/config --enable ZSMALLOC
    scripts/config --enable ZRAM
    scripts/config --enable CRYPTO_LZ4
    scripts/config --enable ZRAM_DEF_COMP_LZ4

    # Display, Input & Sound
    scripts/config --enable DRM
    scripts/config --enable DRM_FBDEV_EMULATION
    scripts/config --enable DRM_SIMPLEDRM
    scripts/config --enable DRM_VMWGFX
    scripts/config --enable HID_GENERIC
    scripts/config --enable USB_HID
    scripts/config --enable I2C_HID
    scripts/config --enable MOUSE_PS2
    scripts/config --enable SOUND
    scripts/config --enable SND
    scripts/config --enable SND_HDA_INTEL

    # Networking (Ethernet, USB Tethering, Wireless)
    scripts/config --enable NETDEVICES
    scripts/config --enable ETHERNET
    scripts/config --enable E1000
    scripts/config --enable E1000E
    scripts/config --enable IGB
    scripts/config --enable R8169
    scripts/config --enable VIRTIO_NET
    scripts/config --enable USB_NET_DRIVERS
    scripts/config --enable USB_USBNET
    scripts/config --enable USB_NET_CDCETHER
    scripts/config --enable USB_NET_CDC_NCM
    scripts/config --enable USB_NET_RNDIS_HOST
    scripts/config --enable USB_IPHETH
    scripts/config --enable USB_RTL8152
    scripts/config --enable CFG80211
    scripts/config --enable MAC80211
    scripts/config --enable WLAN
    scripts/config --enable IWLWIFI
    scripts/config --enable IWLMVM
    scripts/config --enable RTW88
    scripts/config --enable RTW88_PCI
    scripts/config --enable RTW89
    scripts/config --enable RTW89_PCI

    # Strip Debug & Bloat
    scripts/config --disable DEBUG_INFO
    scripts/config --disable KPROBES
    scripts/config --disable PROFILING
    scripts/config --disable FTRACE
    scripts/config --disable NFS_FS
    scripts/config --disable CIFS
    scripts/config --disable WIRELESS_EXT
    scripts/config --disable WERROR

    make olddefconfig

    make -j$(nproc) CC="gcc -std=gnu11 -Wno-error=unterminated-string-initialization" bzImage
    cp arch/x86/boot/bzImage "${CACHE_DIR}/vmlinuz-${KERNEL_VER}-sqfs"
    cp "${CACHE_DIR}/vmlinuz-${KERNEL_VER}-sqfs" "${ISO_DIR}/boot/vmlinuz"
fi

echo "=== [3/6] Building Static BusyBox ${BUSYBOX_VER} ==="
if [ -d "${CACHE_DIR}/busybox-rootfs-${BUSYBOX_VER}" ]; then
    echo "-> Using cached BusyBox!"
    cp -a "${CACHE_DIR}/busybox-rootfs-${BUSYBOX_VER}/"* "${ROOTFS_DIR}/"
    cp -a "${CACHE_DIR}/busybox-rootfs-${BUSYBOX_VER}/"* "${INITRD_DIR}/"
else
    cd "${SRC_DIR}"
    if [ ! -f "busybox-${BUSYBOX_VER}.tar.bz2" ]; then
        wget --show-progress "${B_HOST}${B_PATH}"
    fi
    cd "${WORK_DIR}"
    tar -xf "${SRC_DIR}/busybox-${BUSYBOX_VER}.tar.bz2"
    cd "busybox-${BUSYBOX_VER}"

    make defconfig
    sed -i 's/# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
    sed -i 's/CONFIG_TC=y/# CONFIG_TC is not set/' .config
    make -j$(nproc) CC="gcc -std=gnu11"
    mkdir -p "${CACHE_DIR}/busybox-rootfs-${BUSYBOX_VER}"
    make CONFIG_PREFIX="${CACHE_DIR}/busybox-rootfs-${BUSYBOX_VER}" install
    cp -a "${CACHE_DIR}/busybox-rootfs-${BUSYBOX_VER}/"* "${ROOTFS_DIR}/"
    cp -a "${CACHE_DIR}/busybox-rootfs-${BUSYBOX_VER}/"* "${INITRD_DIR}/"
fi

echo "=== [4/6] Integrating musl libc, offline tools, SquashFS & Wi-Fi ==="
cd "${WORK_DIR}"
if [ ! -s "${CACHE_DIR}/APKINDEX.main" ]; then
    rm -f "${CACHE_DIR}/APKINDEX.main" "${CACHE_DIR}/APKINDEX.tar.gz"
    wget -q -T 20 -O "${CACHE_DIR}/APKINDEX.tar.gz" "${ALPINE_MIRROR}/APKINDEX.tar.gz"
    tar -xzf "${CACHE_DIR}/APKINDEX.tar.gz" -C "${WORK_DIR}"
    mv "${WORK_DIR}/APKINDEX" "${CACHE_DIR}/APKINDEX.main"
fi

PREINSTALL_PKGS="musl ncurses-terminfo-base libncursesw ncurses-libs libuuid libblkid libeconf libsmartcols libmount libfdisk cfdisk fdisk sfdisk e2fsprogs e2fsprogs-libs libcom_err dosfstools grub grub-efi grub-bios efibootmgr efivar-libs popt device-mapper-libs lvm2-libs libaio freetype libpng brotli-libs libbz2 squashfs-tools zstd-libs zlib xz-libs lzo lz4-libs libnl3 iw libcrypto3 libssl3 dbus-libs pcsc-lite-libs wpa_supplicant"
for P in $PREINSTALL_PKGS; do
    P_VER=$(awk -v pkg="$P" '$0 == "P:"pkg { f=1; next } f && /^V:/ { print substr($0, 3); exit } /^$/ { f=0 }' "${CACHE_DIR}/APKINDEX.main")
    if [ -n "$P_VER" ]; then
        APK_NAME="${P}-${P_VER}.apk"
        if [ ! -s "${CACHE_DIR}/${APK_NAME}" ]; then
            echo "-> Fetching ${APK_NAME}..."
            wget -q -T 20 -O "${CACHE_DIR}/${APK_NAME}" "${ALPINE_MIRROR}/${APK_NAME}" || rm -f "${CACHE_DIR}/${APK_NAME}"
        fi
        [ -s "${CACHE_DIR}/${APK_NAME}" ] && tar -xzf "${CACHE_DIR}/${APK_NAME}" -C "${ROOTFS_DIR}" 2>/dev/null || true
    fi
done

for FW_PKG in linux-firmware-iwlwifi linux-firmware-rtw88 linux-firmware-rtw89; do
    FW_VER=$(awk -v pkg="$FW_PKG" '$0 == "P:"pkg { f=1; next } f && /^V:/ { print substr($0, 3); exit } /^$/ { f=0 }' "${CACHE_DIR}/APKINDEX.main")
    if [ -n "$FW_VER" ]; then
        FW_APK="${FW_PKG}-${FW_VER}.apk"
        if [ ! -s "${CACHE_DIR}/${FW_APK}" ]; then
            echo "-> Fetching ${FW_APK}..."
            wget -q -T 20 -O "${CACHE_DIR}/${FW_APK}" "${ALPINE_MIRROR}/${FW_APK}" || rm -f "${CACHE_DIR}/${FW_APK}"
        fi
        [ -s "${CACHE_DIR}/${FW_APK}" ] && tar -xzf "${CACHE_DIR}/${FW_APK}" -C "${ROOTFS_DIR}" 2>/dev/null || true
    fi
done

rm -f "${ROOTFS_DIR}"/.PKGINFO "${ROOTFS_DIR}"/.SIGN* "${ROOTFS_DIR}"/.pre-install "${ROOTFS_DIR}"/.post-install "${ROOTFS_DIR}"/.trigger

echo "=== [5/6] Packing filesystem.squashfs & early initrd.img ==="
cp -r "${ROOT_DIR}/rootfs/"* "${ROOTFS_DIR}/"
mkdir -p "${ROOTFS_DIR}/lib64"
ln -sf /lib/ld-musl-x86_64.so.1 "${ROOTFS_DIR}/lib64/ld-linux-x86-64.so.2"
printf "/lib\n/usr/lib\n/usr/local/lib\n" > "${ROOTFS_DIR}/etc/ld-musl-x86_64.path"

chmod 1777 "${ROOTFS_DIR}/tmp"
chmod 600 "${ROOTFS_DIR}/etc/shadow" 2>/dev/null || true
chmod +x "${ROOTFS_DIR}/init"
chmod +x "${ROOTFS_DIR}/etc/init.d/rcS"
chmod +x "${ROOTFS_DIR}/usr/bin/kespkg"
chmod +x "${ROOTFS_DIR}/usr/bin/kesnet"
chmod +x "${ROOTFS_DIR}/usr/bin/kessvc"
chmod +x "${ROOTFS_DIR}/usr/bin/keshw"
chmod +x "${ROOTFS_DIR}/usr/bin/kesweb"
chmod +x "${ROOTFS_DIR}/usr/share/udhcpc/default.script"
ln -sf kespkg "${ROOTFS_DIR}/usr/bin/pkg"

# Move kesinst strictly into early initrd so installed system has zero installer traces
mkdir -p "${INITRD_DIR}/usr/bin"
mv -f "${ROOTFS_DIR}/usr/bin/kesinst" "${INITRD_DIR}/usr/bin/kesinst"
rm -f "${ROOTFS_DIR}/usr/bin/kesinst" "${ROOTFS_DIR}/usr/bin/setup"
sed -i '/alias setup=/d' "${ROOTFS_DIR}/etc/profile" 2>/dev/null || true
chmod +x "${INITRD_DIR}/usr/bin/kesinst"

# Build compressed SquashFS image of the clean system
mksquashfs "${ROOTFS_DIR}" "${ISO_DIR}/live/filesystem.squashfs" -comp zstd -noappend -quiet

# Build ultra-fast early initrd
cp "${ROOTFS_DIR}/init" "${INITRD_DIR}/init"
chmod +x "${INITRD_DIR}/init"
cd "${INITRD_DIR}"
find . -print0 | cpio --null -ov --format=newc 2>/dev/null | xz -9 --check=crc32 > "${ISO_DIR}/boot/initrd.img"

echo "=== [6/6] Configuring GRUB and creating ISO ==="
cat << 'GRUB_EOF' > "${ISO_DIR}/boot/grub/grub.cfg"
set timeout=3
set default=0

menuentry "KestrelLinux 3.0 (x86_64)" {
    linux /boot/vmlinuz quiet loglevel=3 console=tty1
    initrd /boot/initrd.img
}
GRUB_EOF

cd "${ROOT_DIR}"
grub-mkrescue -o "${ISO_NAME}" "${ISO_DIR}" 2>/dev/null
echo "=== Done! Image created: ${ISO_NAME} ($(du -h "${ISO_NAME}" | cut -f1)) ==="
