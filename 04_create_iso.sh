#!/bin/bash
set -eu -o pipefail

cd "${IMAGE_PATH}"
### Generate md5sum.txt. Generate it two times, to get the own checksum right.
(find . -type f -print0 | xargs -0 md5sum >"${IMAGE_PATH}/md5sum.txt")


echo >&2 "===]> Info: Create Isolinux... "
### T2 Mac 修复: 用现代 -append_partition + -appended_part_as_gpt, 让 GPT 里的 EFI 分区
### 类型为真正的 EFI System Partition(EF00, GUID C12A7328-...), 而非旧式
### -isohybrid-gpt-basdat 标出的 Microsoft basic data(0700)。
### T2 固件只读 GPT 找 EF00 ESP 来加载 /EFI/BOOT/BOOTX64.EFI; 旧式标法在 GPT 里没有
### 合法 ESP, 固件找不到可引导 EFI 就掉进 macOS 互联网恢复(旋转地球+选WiFi)。
### -partition_offset 16 让 ISO 分区从扇区16开始, 同时消除旧式 isohybrid 的 GPT 与
### ISO 数据区重叠(gdisk "partition table overlaps the first partition")。
### efiboot.img 作为附加分区(appended partition 2)同时承担 EFI El Torito 引导镜像。
xorriso -as mkisofs \
  -iso-level 3 \
  -full-iso9660-filenames \
  -volid "UBUNTU_MBP" \
  --grub2-mbr "/usr/lib/grub/i386-pc/boot_hybrid.img" \
  -partition_offset 16 \
  --mbr-force-bootable \
  -append_partition 2 0xEF isolinux/efiboot.img \
  -appended_part_as_gpt \
  -iso_mbr_part_type 0x83 \
  -c boot/grub/boot.cat \
  -b boot/grub/bios.img \
  -no-emul-boot \
  -boot-load-size 4 \
  -boot-info-table \
  --grub2-boot-info \
  -eltorito-alt-boot \
  -e '--interval:appended_partition_2:all::' \
  -no-emul-boot \
  -output "${ROOT_PATH}/ubuntu-24.04-${KERNEL_VERSION}.iso" \
  -graft-points \
  "." \
  /boot/grub/bios.img=isolinux/bios.img \
  /EFI/efiboot.img=isolinux/efiboot.img

### 注: -iso_mbr_part_type 0x83 已直接把 MBR 第1分区类型设为 0x83(Linux),
### balenaEtcher 等工具识别分区表不再弹警告, 无需再手工 dd 补字节。
### (旧脚本曾用 -isohybrid-mbr files/isohdpfx.bin, 现已改用 --grub2-mbr,
###  files/isohdpfx.bin 不再被引用。)
