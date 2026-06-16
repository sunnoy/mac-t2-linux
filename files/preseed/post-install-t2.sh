#!/bin/bash
# post-install-t2.sh
# 由 ubiquity 的 ubiquity/success_command 调用(见 mbp.seed)。
# 运行环境: 安装器(live)环境, /target = 刚装好的硬盘系统(尚未首次重启)。
# 目的:
#   (1) 把目标系统改成无图形(headless): 默认 multi-user, 禁 gdm (live 仍是图形, 仅目标无图形)
#   (2) 修 A1990 硬盘引导, 否则装完重启卡 Apple logo:
#       GRUB_TERMINAL=console(文字模式) + i915.enable_guc=3 + 用 grubx64 替换出不了画面的 966KB shim
# 失败也不要中断安装(命令都加 || true), 日志写到目标系统 /var/log/t2-post-install.log。
set -x
T=/target
exec >>"$T/var/log/t2-post-install.log" 2>&1
echo "=== t2 post-install start ==="

# chroot 需要的虚拟文件系统(ubiquity 通常已挂, 缺了就补, 记下自己挂的好收尾)
ADDED=""
for d in proc sys dev dev/pts run; do
  if ! mountpoint -q "$T/$d" 2>/dev/null; then
    mount --bind "/$d" "$T/$d" 2>/dev/null && ADDED="$T/$d $ADDED"
  fi
done

# (1) 目标系统无图形 (live 不受影响)
chroot "$T" systemctl set-default multi-user.target || true
chroot "$T" systemctl disable gdm3 2>/dev/null || chroot "$T" systemctl disable gdm 2>/dev/null || true
chroot "$T" systemctl enable ssh 2>/dev/null || true

# (2) A1990 硬盘引导修复
G="$T/etc/default/grub"
if [ -f "$G" ]; then
  sed -i 's|^#\?GRUB_TERMINAL=.*|GRUB_TERMINAL=console|' "$G"
  grep -q '^GRUB_TERMINAL=console' "$G" || echo 'GRUB_TERMINAL=console' >> "$G"
  grep -q 'i915.enable_guc=3' "$G" || sed -i 's|GRUB_CMDLINE_LINUX_DEFAULT="|GRUB_CMDLINE_LINUX_DEFAULT="i915.enable_guc=3 |' "$G"
  grep -q '^GRUB_DISABLE_OS_PROBER=true' "$G" || echo 'GRUB_DISABLE_OS_PROBER=true' >> "$G"
fi
chroot "$T" update-grub || true
chroot "$T" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ubuntu --no-nvram || true

# 用 grubx64 替换 shim: A1990 上安装器装的 966KB shim 出不了画面, 是硬盘黑屏/卡 Apple logo 元凶
if [ -f "$T/boot/efi/EFI/ubuntu/grubx64.efi" ]; then
  cp "$T/boot/efi/EFI/ubuntu/grubx64.efi" "$T/boot/efi/EFI/BOOT/BOOTX64.EFI" || true
  cp "$T/boot/efi/EFI/ubuntu/grubx64.efi" "$T/boot/efi/EFI/ubuntu/shimx64.efi" || true
fi
sync

# 收尾: 卸载自己补挂的
for m in $ADDED; do umount "$m" 2>/dev/null || true; done
echo "=== t2 post-install done ==="
