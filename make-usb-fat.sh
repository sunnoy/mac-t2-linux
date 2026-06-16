#!/bin/bash
# make-usb-fat.sh —— 把 T2-Ubuntu 定制 ISO 做成 FAT(ESP) 启动盘 (T2 Mac 可靠引导)
#
# 用法: sudo ./make-usb-fat.sh <iso文件> <目标设备,如 /dev/sdb>
#
# 为什么不用 dd:
#   dd 出的 iso9660 混合体在 T2 Mac 上 casper 经常报
#   "Unable to find a medium containing a live file system"
#   (固件->内核 USB 交接后, casper 60 秒扫不到这种整盘 iso9660 混合体)。
# FAT(ESP) 法:
#   整盘做成 GPT + 一个 FAT32 ESP(EF00) 分区, 把 ISO 全部内容拷进去。
#   T2 固件从 /EFI/BOOT/BOOTX64.EFI 引导 -> GRUB 用内嵌 cfg `search --file /ubuntu`
#   在这同一个 FAT 分区上定位 root -> 加载 casper -> casper 挂一个"普通 FAT 分区"
#   即可找到 /casper/filesystem.squashfs。这是 t2mac-linux-usb skill 方案B 实战验证的稳路子。
#
# 依赖: util-linux(wipefs/lsblk/blockdev) gdisk(sgdisk) dosfstools(mkfs.vfat) rsync
set -euo pipefail

ISO="${1:?用法: $0 <iso> <设备,如 /dev/sdb>}"
DEV="${2:?用法: $0 <iso> <设备,如 /dev/sdb>}"

[ -f "$ISO" ] || { echo "ISO 不存在: $ISO" >&2; exit 1; }
[ -b "$DEV" ] || { echo "不是块设备: $DEV" >&2; exit 1; }

BASE=$(basename "$DEV")
# 安全闸: 必须是 USB/可移动设备, 且不能挂着根分区 (防误抹系统盘)
TRAN=$(lsblk -ndo TRAN "$DEV" 2>/dev/null || true)
RM=$(cat "/sys/block/$BASE/removable" 2>/dev/null || echo 0)
if [ "${ALLOW_NONUSB:-0}" != "1" ] && [ "$TRAN" != "usb" ] && [ "$RM" != "1" ]; then
  echo "拒绝: $DEV 不是 USB/可移动设备 (TRAN=$TRAN removable=$RM)。" >&2
  echo "      若确认无误, 用 ALLOW_NONUSB=1 覆盖 (危险)。" >&2
  exit 1
fi
if lsblk -no MOUNTPOINT "$DEV" 2>/dev/null | grep -qx "/"; then
  echo "拒绝: $DEV 上挂着根分区 /。" >&2; exit 1
fi

echo "=== 目标设备 ==="
lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,MOUNTPOINT "$DEV"
echo "ISO: $ISO ($(stat -c %s "$ISO") bytes)"
echo ">>> 3 秒后将整盘抹掉并重做为 FAT(ESP) 启动盘, Ctrl-C 取消..."; sleep 3

# 卸载残留挂载
for p in "${DEV}"*; do umount "$p" 2>/dev/null || true; done

echo "=== 清签名 + 建 GPT + 一个 FAT32 ESP(EF00) 分区 ==="
wipefs -a "$DEV" >/dev/null
sgdisk --zap-all "$DEV" >/dev/null
sgdisk -n 1:0:0 -t 1:EF00 -c 1:"UBUNTU_MBP" "$DEV" >/dev/null
udevadm settle 2>/dev/null || true
partprobe "$DEV" 2>/dev/null || true
partx -a "$DEV" 2>/dev/null || true          # loop 等设备需要这步才生成分区节点
blockdev --rereadpt "$DEV" 2>/dev/null || true

# 等分区节点出现 (sdb1 或 loop0p1/nvme0n1p1)
PART=""
for _ in $(seq 1 10); do
  for cand in "${DEV}1" "${DEV}p1"; do
    [ -b "$cand" ] && { PART="$cand"; break; }
  done
  [ -n "$PART" ] && break
  sleep 1; partprobe "$DEV" 2>/dev/null || true; partx -a "$DEV" 2>/dev/null || true
done
[ -n "$PART" ] || { echo "找不到分区节点 (${DEV}1 / ${DEV}p1)" >&2; exit 1; }

echo "=== 格式化 FAT32 ==="
mkfs.vfat -F 32 -n UBUNTU_MBP "$PART" >/dev/null

echo "=== 挂载 ISO + U盘, 拷贝全部内容 ==="
MNT_ISO=$(mktemp -d); MNT_USB=$(mktemp -d)
mount -o ro,loop "$ISO" "$MNT_ISO"
mount "$PART" "$MNT_USB"

# -L 解引用 symlink(FAT 不支持; 本 ISO 实测无 symlink, -L 保险)
rsync -rLt --no-perms --no-owner --no-group "$MNT_ISO"/ "$MNT_USB"/

# T2 固件要的引导器: /EFI/BOOT/BOOTX64.EFI = 真 GRUB(约3.1MB, 来自 isolinux/BOOTx64.EFI)
mkdir -p "$MNT_USB/EFI/BOOT"
cp "$MNT_ISO/isolinux/BOOTx64.EFI" "$MNT_USB/EFI/BOOT/BOOTX64.EFI"

echo "=== 校验关键文件就位 ==="
# 注: 启动菜单内嵌在 BOOTX64.EFI(grub-mkstandalone memdisk)里, 盘上不需要 boot/grub/grub.cfg。
# BOOTX64.EFI 跑起来后用内嵌 cfg `search --file /ubuntu` 在本 FAT 盘定位 root -> 加载 casper。
for f in EFI/BOOT/BOOTX64.EFI ubuntu casper/vmlinuz casper/initrd casper/filesystem.squashfs preseed/mbp.seed; do
  if [ -e "$MNT_USB/$f" ]; then printf "  OK   %s (%s)\n" "$f" "$(stat -c %s "$MNT_USB/$f")"; else printf "  MISS %s\n" "$f"; fi
done

sync
umount "$MNT_USB"; umount "$MNT_ISO"; rmdir "$MNT_USB" "$MNT_ISO"
echo "=== 完成。拔下插 A1990 -> 开机按 Option -> 选 EFI Boot ==="
