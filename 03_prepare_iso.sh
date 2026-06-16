#!/bin/bash
set -eu -o pipefail

echo >&2 "===]> Info: Create ISO Image for a LiveCD... "
cd "${IMAGE_PATH}"

### Create a grub UEFI image
### --modules 显式带上 fat/part_gpt 等: 默认 grub-mkstandalone 含 iso9660 但不含 fat,
### 导致 make-usb-fat.sh 做的 FAT(ESP) U盘上 GRUB 读不到分区 (search "no such device: /ubuntu")。
### dd 的 iso9660 盘不受影响, 但带上这些模块对两种盘都兼容。
grub-mkstandalone \
  --format=x86_64-efi \
  --modules="part_gpt part_msdos fat iso9660 normal linux search search_fs_file search_label search_fs_uuid configfile echo ls test true sleep all_video gfxterm efi_gop efi_uga" \
  --output=isolinux/BOOTx64.EFI \
  --locales="" \
  --fonts="" \
  "boot/grub/grub.cfg=isolinux/grub.cfg"

### Create a FAT16 UEFI boot disk image containing the EFI bootloader
(
  cd isolinux &&
    dd if=/dev/zero of=efiboot.img bs=1M count=10 &&
    mkfs.vfat efiboot.img &&
    LC_CTYPE=C mmd -i efiboot.img EFI EFI/BOOT &&
    LC_CTYPE=C mcopy -i efiboot.img ./BOOTx64.EFI ::EFI/BOOT/
)

### Create a grub BIOS image
grub-mkstandalone \
  --format=i386-pc \
  --output=isolinux/core.img \
  --install-modules="linux16 linux normal iso9660 biosdisk memdisk search tar ls" \
  --modules="linux16 linux normal iso9660 biosdisk search" \
  --locales="" \
  --fonts="" \
  "boot/grub/grub.cfg=isolinux/grub.cfg"

### Combine a bootable grub cdboot.img
cat "/usr/lib/grub/i386-pc/cdboot.img" "${IMAGE_PATH}/isolinux/core.img" \
  >"${IMAGE_PATH}/isolinux/bios.img"
