#!/bin/bash
set -o errexit -o nounset -o pipefail -o xtrace

echo pianoroll >/rootfs/etc/hostname
echo '127.0.0.1 localhost pianoroll' >/rootfs/etc/hosts
mksquashfs /rootfs filesystem.squashfs -comp zstd -e boot -quiet
root_uuid=$(</proc/sys/kernel/random/uuid)
options="root=PARTUUID=$root_uuid rootfstype=squashfs rootwait ro"
options+=' kiosk.app=fallingnotes usb-storage.delay_use=0'
ukify build --cmdline="$options" --linux=/vmlinuz --output=BOOTX64.EFI

mkfs.vfat -C -F 32 -n PIANOROLL partition.img 65536
mmd -i partition.img ::EFI ::EFI/BOOT ::EFI/Unicoda ::loader ::loader/entries ::songs
mcopy -i partition.img /usr/lib/systemd/boot/efi/systemd-bootx64.efi ::EFI/BOOT/BOOTX64.EFI
mcopy -i partition.img BOOTX64.EFI ::EFI/Unicoda/kiosk.efi
printf 'default fallingnotes.conf\ntimeout 0\nauto-entries no\n' \
    | mcopy -i partition.img - ::loader/loader.conf
for app in fallingnotes neothesia; do
    printf 'title %s\nlinux /EFI/Unicoda/kiosk.efi\noptions %s\n' \
        "$app" "${options/fallingnotes/$app}" | mcopy -i partition.img - "::loader/entries/$app.conf"
done
mcopy -i partition.img /rootfs/srv/fallingnotes/songs/*.mid ::songs/
root_mib=$(du --apparent-size --block-size=1M filesystem.squashfs | cut -f1)
truncate --size=$((root_mib + 66))M disk.img
sfdisk --label=gpt disk.img <<PARTITIONS
start=1MiB, size=64MiB, type=U
start=65MiB, size=${root_mib}MiB, type=L, uuid=$root_uuid
PARTITIONS
dd bs=1M conv=notrunc if=partition.img of=disk.img seek=1
dd bs=1M conv=notrunc if=filesystem.squashfs of=disk.img seek=65
