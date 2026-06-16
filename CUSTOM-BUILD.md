# T2-Ubuntu 定制构建说明（A1990 服务器版）

在 officelr（Debian 13, 8核31G, docker 已装）上构建定制 ISO。
定制目标：**预装 SSH server + 默认无图形 TTY + 合盖不挂起 + 加 i915.enable_guc=3**。

构建产物是标准 isohybrid ISO（自带正确 ESP + casper，symlink 完整），
**做盘时直接 dd 块级写即可，不会有手工 FAT32 复制盘那些 symlink/ESP 坑**。

> ⚠️ **重要修复（2026-06-15）**：早期 `04_create_iso.sh` 用老式 `-isohybrid-gpt-basdat`，
> 它把 GPT 里的 EFI 分区类型标成 `0700`(Microsoft basic data) 而**不是** `EF00`(EFI System
> Partition)，并且 GPT 与 ISO 数据区重叠。**T2 固件只读 GPT 找 EF00 ESP**，找不到就掉进
> **macOS 互联网恢复（旋转地球 + 选 WiFi）**——这正是 dd 刷盘后选 EFI Boot 进不了安装器的根因。
> 已改为现代 `-append_partition 2 0xEF + -appended_part_as_gpt + -partition_offset 16`，
> GPT 里现在是真正的 EF00 ESP 且无重叠。**只有用打了此修复的脚本重新构建出的 ISO，dd/balena 才能在 T2 上引导。**
> 验证：`gdisk -l 产物.iso` 看 partition 2 的 Code 应为 `EF00`（GUID `C12A7328-F81F-11D2-BA4B-00A0C93EC93B`）。

---

## 一、定制改动（构建前手动改两个文件）

### 1. files/chroot_build.sh —— 系统内容定制

仓库目录：`~/Documents/git-repo/T2-Ubuntu/files/chroot_build.sh`

#### (a) 预装 SSH server
找到这一段（"Install useful applications and sound configuration"）的 apt-get install 列表，
在 `gdisk \` 后面加一行 `openssh-server \`：

```bash
apt-get install -y -qq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" \
  git \
  curl \
  nano \
  make \
  gcc \
  dkms \
  gdisk \
  openssh-server \        # <== 新增
  apple-t2-audio-config \
  apple-firmware-script
```

#### (b) 在脚本末尾、"Cleanup the chroot environment" 之前，加入以下整段：

```bash
echo >&2 "===]> Info: [定制] 预装SSH/合盖不挂起... "

# 预装 SSH 自启 (live 和目标系统都有)
systemctl enable ssh

# 合盖不挂起,只关屏
mkdir -p /etc/systemd/logind.conf.d
cat <<LIDEOF >/etc/systemd/logind.conf.d/lid.conf
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
LIDEOF
```

> ⚠️ **不要在这里禁图形（2026-06-15 修订）**：早期版本在 squashfs 里 `set-default
> multi-user.target` + `disable gdm`，结果**连 live 会话也变成纯 TTY → 弹不出 GUI 安装器**，
> 每次还得手动 `systemctl start gdm3`。现在改为：**live 保持图形（开机自动弹 ubiquity 安装器）**，
> "无图形"只在**安装后**由 `files/preseed/post-install-t2.sh` 对**目标系统**生效（见下方第 3 节）。

### 3. files/preseed/post-install-t2.sh + mbp.seed —— 安装后自动收尾（新增）

`mbp.seed` / `mbp164.seed` 里加了一行 `ubiquity ubiquity/success_command string bash
/cdrom/preseed/post-install-t2.sh`，**安装完成、重启之前**自动在目标系统上跑 `post-install-t2.sh`：
1. **目标系统改无图形**：`set-default multi-user.target` + 禁 gdm（live 不受影响）。
2. **修 A1990 硬盘引导**（否则装完重启卡 Apple logo）：`GRUB_TERMINAL=console` 文字模式 +
   `i915.enable_guc=3` + **用 grubx64 替换出不了画面的 966KB shim**（`EFI/BOOT/BOOTX64.EFI`
   和 `EFI/ubuntu/shimx64.efi` 都换成 grubx64）。

这样实现「插盘 → 进安装器 → 装 → 重启**直接进无图形系统**，零手工」。

### 2. files/grub/grub.cfg —— 启动菜单加 A1990 显示参数

仓库目录：`~/Documents/git-repo/T2-Ubuntu/files/grub/grub.cfg`

给 "Try or Install Ubuntu" 和 "Ubuntu (Safe Graphics)" 两个 menuentry 的 linux 行，
在 `intel_iommu=on iommu=pt` 后加 `i915.enable_guc=3`。例如：

```
menuentry "Try or Install Ubuntu" {
   linux /casper/vmlinuz file=/cdrom/preseed/mbp.seed boot=casper ro quiet splash pm_async=off intel_iommu=on iommu=pt i915.enable_guc=3 ---
   initrd /casper/initrd
}
```

---

## 二、构建

```bash
cd ~/Documents/git-repo/T2-Ubuntu

# (可选)改内核版本: build.sh 顶部 KERNEL_VERSION / PKGREL,默认 7.0.9 / 1
# 构建(docker 内跑, 需 --privileged, 约 20-40 分钟, 吃 CPU/IO/网络)
./build_in_docker.sh

# 产物:
ls -lh ~/Documents/git-repo/T2-Ubuntu/ubuntu-24.04-*.iso
```

> build_in_docker.sh 用 ubuntu:24.04 容器跑 build.sh,会:
> debootstrap 建 chroot → chroot_build.sh 装包配置 → mksquashfs 压缩 → xorriso 打包 isohybrid ISO

---

## 三、做盘

> ⚠️ **T2 Mac 推荐用 FAT(ESP) 法，不要用 dd（2026-06-15 实测结论）**
>
> 即使 04 脚本修好了 EF00 ESP、dd 出的盘能在 A1990 上进 GRUB 菜单，但选了
> "Try or Install Ubuntu" 后 **casper 报 `Unable to find a medium containing a
> live file system`**：固件→内核 USB 交接后，casper 那 60 秒扫不到这种"整盘
> iso9660 混合体"。而**之前装 152 成功用的就是 FAT(ESP) 法**，casper 挂一个普通
> FAT 分区即可稳稳找到 `/casper`。
>
> **首选做盘脚本：`make-usb-fat.sh`**（整盘 GPT + FAT32 ESP，把 ISO 内容拷进去）
> ```bash
> sudo ./make-usb-fat.sh ubuntu-24.04-7.0.9-t2-noble.iso /dev/sdX
> ```
> 它会：整盘抹掉 → 建一个 EF00 FAT32 分区 → 拷全部 ISO 内容 → 放好
> `/EFI/BOOT/BOOTX64.EFI`。启动菜单内嵌在 BOOTX64.EFI 里，盘上不需要 grub.cfg。

### （备选）dd 块级写 —— 仅在快速 USB / 非 T2 机器上可考虑

dd 出的是官方流程产出的标准 isohybrid（自带 ESP + 完整 casper symlink），
在普通 PC 或快盘上通常可用，但 **T2 Mac 上 casper 找介质不稳，慎用**：

```bash
# Linux 上:
sudo dd if=ubuntu-24.04-7.0.9-1-t2-noble.iso of=/dev/sdX bs=4M status=progress conv=fsync

# macOS 上:
sudo dd if=ubuntu-24.04-*.iso of=/dev/rdiskN bs=4m
```

dd 完整保留 ISO9660 结构,**不会有 FAT32 复制盘的 symlink/casper 问题**。

A1990 启动前提:恢复模式关安全启动(无安全性 + 允许外部介质)。
开机按 Option 选 EFI Boot。装好后默认进 TTY(本定制),SSH 已自启。

---

## 四、与手工做盘 skill 的关系

手工做盘(macOS 上 FAT32 复制盘 + 修 ESP/casper)那套是"没有 Linux 构建环境时的应急方案",
坑很多(见 t2mac-linux-usb skill)。**有了这个定制构建,优先用它 + dd,干净得多。**

---

## 五、预期终态（用 balenaEtcher 做盘）

目标：**定制 ISO 用 balenaEtcher 做 U 盘 → A1990 直接装成功**。

### 为什么这次 balena 能成（之前不行的真相）
- balenaEtcher = 块级写盘（等价 dd）。这个定制 ISO 是**标准 isohybrid**（自带 ESP + 完整 casper symlink），
  块级写完整保留这些结构 → casper 不会再报 `/dev/loop1` / `minimal.standard.squashfs does not exist`。
- 之前 balena 写官方 ISO "失败"，根因是**显示黑屏（安全启动/引导结构）**，不是 balena 的错；
  后来改"FAT32 复制文件"才引入 symlink 坑。**块级写 + 关安全启动**才是正解。

### balena 操作注意
1. balenaEtcher 选这个 ISO 时**可能弹 "Missing partition table" / "not a bootable image" 警告** ——
   这是 T2-Ubuntu 的 GPT+APM hybrid 结构触发的，**点 "Continue / 仍要继续" 即可**，写出来的盘是好的。
2. 写完直接拔，插到 A1990。

### A1990 安装前提（缺一不可）
- 恢复模式（开机 Cmd+R）→ 启动安全性实用工具 → **无安全性 + 允许从外部介质启动**。
- 开机按住 **Option** → 选 **EFI Boot**（黄色外置盘）。

### 装好后的终态（本定制已内置，无需手工配）
- 默认进**纯 TTY**（无图形）
- **SSH 已自启**（开机即可远程连）
- **合盖不挂起**（只关屏）
- 内核带 **i915.enable_guc=3**（A1990 双显卡屏幕唤醒）

> 若装完重启卡 Apple logo / 硬盘 GRUB 黑屏：见 t2mac-linux-usb skill 的「装完后硬盘 GRUB 黑屏修复」
> （核心：GRUB_TERMINAL=console + 把 ESP 的 shim 换成 grubx64）。定制 ISO 大幅降低踩此坑概率，但 A1990 仍可能需要。
