#!/bin/bash
# auto-install.sh —— T2 A1990 全自动装机器
# 由 t2-autoinstall.service 调用; 仅当 casper live 且内核 cmdline 含 'autoinstall' 时运行。
# 动作: 把 live 的 server squashfs 刷到内部 NVMe -> 装 GRUB(带 T2 引导修复) -> 建用户 -> 重启。
# !!! 会无条件抹掉目标 NVMe 整盘 !!!
set -x
exec > >(tee -a /var/log/auto-install.log) 2>&1

say(){ echo; echo "############ $* ############"; }

say "T2 全自动安装器  cmdline=$(cat /proc/cmdline)"

# 安全闸: 没有 autoinstall 参数就不装(rescue 菜单项不带它 -> 进 live TTY)
grep -qw autoinstall /proc/cmdline || { echo "无 autoinstall, 跳过(进 live)"; exit 0; }

# 目标 = 第一块 nvme(A1990 内部 SSD); U 盘是 sda 不会被选
DISK=$(lsblk -dno NAME,TYPE | awk '$2=="disk" && $1 ~ /^nvme/ {print "/dev/"$1; exit}')
SQUASH=/cdrom/casper/filesystem.squashfs
[ -n "$DISK" ] && [ -b "$DISK" ] || { echo "!! 找不到目标 NVMe, 中止"; exit 1; }
[ -f "$SQUASH" ] || { echo "!! 找不到 squashfs $SQUASH, 中止"; exit 1; }

say "目标盘 $DISK ($(lsblk -dno SIZE,MODEL "$DISK")) —— 15 秒后开始并抹盘, 关机可取消"
for i in $(seq 15 -1 1); do echo -n "$i "; sleep 1; done; echo

say "1/6 分区 (GPT: ESP 512M + root 余下)"
umount "${DISK}"* 2>/dev/null || true
wipefs -a "$DISK"
sgdisk --zap-all "$DISK"
sgdisk -n 1:0:+512M -t 1:EF00 -c 1:EFI  "$DISK"
sgdisk -n 2:0:0     -t 2:8300 -c 2:root "$DISK"
partprobe "$DISK"; sleep 2
ESP="${DISK}p1"; ROOT="${DISK}p2"
[ -b "$ESP" ] && [ -b "$ROOT" ] || { echo "!! 分区节点未出现, 中止"; exit 1; }

say "2/6 格式化"
mkfs.vfat -F 32 -n EFI "$ESP"
mkfs.ext4 -F -L root "$ROOT"

say "3/6 解 squashfs 到硬盘"
mkdir -p /target
mount "$ROOT" /target
unsquashfs -f -d /target "$SQUASH"
mkdir -p /target/boot/efi
mount "$ESP" /target/boot/efi

say "4/6 fstab + 用户(xy/xy) + 主机名"
ROOT_UUID=$(blkid -s UUID -o value "$ROOT")
ESP_UUID=$(blkid -s UUID -o value "$ESP")
cat > /target/etc/fstab <<EOF
UUID=$ROOT_UUID  /          ext4  defaults    0 1
UUID=$ESP_UUID   /boot/efi  vfat  umask=0077  0 1
EOF
echo "ubuntu-t2" > /target/etc/hostname
printf '127.0.0.1\tlocalhost\n127.0.1.1\tubuntu-t2\n' > /target/etc/hosts

for d in dev dev/pts proc sys run; do mount --bind "/$d" "/target/$d"; done

chroot /target bash -c '
  set -x
  id xy >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo xy
  echo "xy:xy" | chpasswd
  systemctl enable ssh || true
  systemctl set-default multi-user.target || true
  # 装好的系统不要再触发安装器
  systemctl disable t2-autoinstall.service 2>/dev/null || true
  rm -f /usr/local/sbin/auto-install.sh /etc/systemd/system/t2-autoinstall.service
'

say "5/6 装 GRUB + T2 引导修复(文字模式 + grubx64 替 shim)"
G=/target/etc/default/grub
sed -i 's|^#\?GRUB_TERMINAL=.*|GRUB_TERMINAL=console|' "$G"
grep -q '^GRUB_TERMINAL=console' "$G" || echo 'GRUB_TERMINAL=console' >> "$G"
NEW='i915.enable_guc=3 pm_async=off intel_iommu=on iommu=pt'
if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' "$G"; then
  grep -q 'i915.enable_guc=3' "$G" || sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=\"|GRUB_CMDLINE_LINUX_DEFAULT=\"$NEW |" "$G"
else
  echo "GRUB_CMDLINE_LINUX_DEFAULT=\"$NEW quiet splash\"" >> "$G"
fi
grep -q '^GRUB_DISABLE_OS_PROBER=true' "$G" || echo 'GRUB_DISABLE_OS_PROBER=true' >> "$G"
chroot /target update-grub
chroot /target grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ubuntu --no-nvram
cp /target/boot/efi/EFI/ubuntu/grubx64.efi /target/boot/efi/EFI/BOOT/BOOTX64.EFI
cp /target/boot/efi/EFI/ubuntu/grubx64.efi /target/boot/efi/EFI/ubuntu/shimx64.efi

say "6/6 收尾 + 重启"
sync
for d in run sys proc dev/pts dev; do umount "/target/$d" 2>/dev/null || true; done
umount /target/boot/efi 2>/dev/null || true
umount /target 2>/dev/null || true
say "安装完成! 10 秒后重启, 请拔出 U 盘。登录: xy / xy (sudo)"
sleep 10
systemctl reboot
