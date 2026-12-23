#!/bin/bash
# Turn /rootfs into a single-partition UEFI disk image in the current directory
set -o errexit -o nounset -o pipefail -o xtrace

# Docker bind mounts /etc/hostname and /etc/hosts during RUN, so write them here
echo pianoroll >/rootfs/etc/hostname
echo '127.0.0.1 localhost pianoroll' >/rootfs/etc/hosts
mksquashfs /rootfs filesystem.squashfs -comp zstd -e boot -quiet
# Log to serial for QEMU and to the screen; the last console becomes /dev/console
kernel_parameters=(
    boot=live 'console=ttyS0,115200' console=tty0 kiosk.app=fallingnotes printk.devkmsg=on
    live-media=/dev/disk/by-label/PIANOROLL
)
ukify build \
    --cmdline="${kernel_parameters[*]}" \
    --initrd="$(echo /rootfs/boot/initrd.img-*)" \
    --linux="$(echo /rootfs/boot/vmlinuz-*)" \
    --output=BOOTX64.EFI
size_mebibytes=$(($(du --block-size=1M --total BOOTX64.EFI filesystem.squashfs \
    | tail -n1 | cut -f1) + 64))
mkfs.vfat -C -F 32 -n PIANOROLL partition.img $((size_mebibytes << 10))
mmd -i partition.img ::EFI ::EFI/BOOT ::live ::songs
mcopy -i partition.img BOOTX64.EFI ::EFI/BOOT/
mcopy -i partition.img filesystem.squashfs ::live/
mcopy -i partition.img /rootfs/srv/fallingnotes/songs/*.mid ::songs/
truncate --size=$((size_mebibytes + 2))M disk.img
echo "start=1MiB, size=${size_mebibytes}MiB, type=U" | sfdisk --label=gpt disk.img
dd bs=1M conv=notrunc if=partition.img of=disk.img seek=1
