#!/bin/bash

set -eu -o pipefail

CODENAME=noble

echo >&2 "===]> Info: Configure environment... "

mount none -t proc /proc
mount none -t sysfs /sys
mount none -t devpts /dev/pts

export HOME=/root
export LC_ALL=C

echo "ubuntu-${CODENAME}-live" >/etc/hostname

echo >&2 "===]> Info: Configure and update apt... "

cat <<EOF >/etc/apt/sources.list
deb http://mirrors.tuna.tsinghua.edu.cn/ubuntu/ ${CODENAME} main restricted universe multiverse
deb-src http://mirrors.tuna.tsinghua.edu.cn/ubuntu/ ${CODENAME} main restricted universe multiverse
deb http://mirrors.tuna.tsinghua.edu.cn/ubuntu/ ${CODENAME}-security main restricted universe multiverse
deb-src http://mirrors.tuna.tsinghua.edu.cn/ubuntu/ ${CODENAME}-security main restricted universe multiverse
deb http://mirrors.tuna.tsinghua.edu.cn/ubuntu/ ${CODENAME}-updates main restricted universe multiverse
deb-src http://mirrors.tuna.tsinghua.edu.cn/ubuntu/ ${CODENAME}-updates main restricted universe multiverse
EOF
apt-get update

echo >&2 "===]> Info: Install systemd and Ubuntu MBP Repo... "

apt-get install -y systemd-sysv gnupg curl wget

mkdir -p /etc/apt/sources.list.d
curl -s --compressed "https://adityagarg8.github.io/t2-ubuntu-repo/KEY.gpg" | gpg --dearmor | tee /etc/apt/trusted.gpg.d/t2-ubuntu-repo.gpg >/dev/null
curl -s --compressed -o /etc/apt/sources.list.d/t2.list "https://adityagarg8.github.io/t2-ubuntu-repo/t2.list"
echo "deb [signed-by=/etc/apt/trusted.gpg.d/t2-ubuntu-repo.gpg] https://github.com/AdityaGarg8/t2-ubuntu-repo/releases/download/${CODENAME} ./" | tee -a /etc/apt/sources.list.d/t2.list
apt-get update

echo >&2 "===]> Info: Configure machine-id and divert... "

dbus-uuidgen >/etc/machine-id
ln -fs /etc/machine-id /var/lib/dbus/machine-id
dpkg-divert --local --rename --add /sbin/initctl
ln -s /bin/true /sbin/initctl

echo >&2 "===]> Info: Install packages needed for Live System... "

export DEBIAN_FRONTEND=noninteractive
apt-get install -y -qq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" \
  ubuntu-standard \
  sudo \
  casper \
  discover \
  laptop-detect \
  os-prober \
  network-manager \
  systemd-resolved \
  net-tools \
  wireless-tools \
  locales \
  initramfs-tools \
  binutils \
  linux-generic \
  linux-headers-generic \
  grub-efi-amd64-signed \
  intel-microcode \
  thermald \
  grub2

#curl -L https://github.com/t2linux/T2-Ubuntu-Kernel/releases/download/v7.0.9-1/linux-headers-7.0.9-${ALTERNATIVE}_7.0.9-1_amd64.deb > /tmp/headers.deb
#curl -L https://github.com/t2linux/T2-Ubuntu-Kernel/releases/download/v7.0.9-1/linux-image-7.0.9-${ALTERNATIVE}_7.0.9-1_amd64.deb > /tmp/image.deb
#file /tmp/*
#apt install /tmp/headers.deb /tmp/image.deb

echo >&2 "===]> Info: Install the T2 kernel... "

# T2 内核 image 有 112MB, 经代理在容器内 apt 下载常超时(GitHub 签名 URL 5 分钟过期)。
# 优先用仓库预取的本地 .deb(见 files/t2-kernel/README.md, 构建时在 /tmp/setup_files/t2-kernel/);
# 本地没有(如新 clone 未预取)则回退 apt 从 t2 repo 装。
if ls /tmp/setup_files/t2-kernel/*.deb >/dev/null 2>&1; then
  echo >&2 "  -> 用本地预取的 .deb"
  dpkg -i /tmp/setup_files/t2-kernel/*.deb \
    || apt-get install -f -y -qq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"
else
  echo >&2 "  -> 本地无预取 .deb, 走 apt(可能慢/超时, 见 README 预取办法)"
  apt-get install -y -qq -o Acquire::Retries=5 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" \
    linux-t2=7.0.9-1-${CODENAME}
fi

echo >&2 "===]> Info: [SERVER] Install installer tooling (no desktop, no ubiquity)... "

# server 版: 不装桌面(ubuntu-desktop-minimal/gnome/snapd)、不装图形安装器(ubiquity)。
# 改装"开机全自动刷盘安装器"(files/installer/auto-install.sh)需要的工具:
#   squashfs-tools=unsquashfs, dosfstools=mkfs.vfat, parted=partprobe (sgdisk 在后面的列表里)
apt-get install -y -qq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" \
  squashfs-tools \
  dosfstools \
  parted \
  plymouth-theme-ubuntu-text

echo >&2 "===]> Info: Install useful applications and sound configuration... "

apt-get install -y -qq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" \
  git \
  curl \
  nano \
  make \
  gcc \
  dkms \
  gdisk \
  openssh-server \
  apple-t2-audio-config \
  apple-firmware-script

echo >&2 "===]> Info: Change initramfs format (for grub)... "
sed -i "s/COMPRESS=lz4/COMPRESS=gzip/g" "/etc/initramfs-tools/initramfs.conf"

echo >&2 "===]> Info: Configure drivers... "

# thunderbolt is working for me.
#printf '\nblacklist thunderbolt' >>/etc/modprobe.d/blacklist.conf

printf 'apple-bce' >>/etc/modules-load.d/t2.conf
#printf '\n### apple-bce start ###\nsnd\nsnd_pcm\napple-bce\n### apple-bce end ###' >>/etc/initramfs-tools/modules
#printf '\n# display f* key in touchbar\noptions apple-ib-tb fnmode=1\n'  >> /etc/modprobe.d/apple-tb.conf
#printf '\n# delay loading of the touchbar driver\ninstall apple-ib-tb /bin/sleep 7; /sbin/modprobe --ignore-install apple-ib-tb' >> /etc/modprobe.d/delay-tb.conf

echo >&2 "===]> Info: Setup auto-fetch firmware service... "

curl -s https://raw.githubusercontent.com/t2linux/wiki/refs/heads/master/docs/tools/get-apple-firmware.service -o /etc/systemd/system/get-apple-firmware.service

systemctl enable get-apple-firmware.service

echo >&2 "===]> Info: Update initramfs... "

## Add custom drivers to be loaded at boot
/usr/sbin/depmod -a "${KERNEL_VERSION}"
update-initramfs -u -v -k "${KERNEL_VERSION}"

echo >&2 "===]> Info: Remove unused applications ... "

apt-get purge -y -qq \
  transmission-gtk \
  transmission-common \
  gnome-mahjongg \
  gnome-mines \
  gnome-sudoku \
  aisleriot \
  hitori \
  xiterm+thai \
  vim \
  linux-generic \
  linux-headers-6.8.0-31 \
  linux-headers-6.8.0-31-generic \
  linux-headers-generic \
  linux-image-6.8.0-31-generic \
  linux-image-generic \
  linux-modules-6.8.0-31-generic \
  linux-modules-extra-6.8.0-31-generic \

apt-get autoremove -y

echo >&2 "===]> Info: Reconfigure environment ... "

locale-gen --purge en_US.UTF-8 en_US
printf 'LANG="C.UTF-8"\nLANGUAGE="C.UTF-8"\n' >/etc/default/locale

cat <<EOF >/etc/NetworkManager/NetworkManager.conf
[main]
plugins=ifupdown,keyfile

[ifupdown]
managed=false

[device]
wifi.scan-rand-mac-address=no
EOF
dpkg-reconfigure network-manager

echo >&2 "===]> Info: Add udev Rule to stop annoying WiFi popup... "
mkdir -p /etc/NetworkManager/conf.d
cat <<EOF | sudo tee /etc/udev/rules.d/99-network-t2-ncm.rules
SUBSYSTEM=="net", ACTION=="add", ATTR{address}=="ac:de:48:00:11:22", NAME="t2_ncm"
EOF

cat <<EOF | sudo tee /etc/NetworkManager/conf.d/99-network-t2-ncm.conf
[main]
no-auto-default=t2_ncm
EOF

echo >&2 "===]> Info: Add udev Rule for AMD GPU Power Management... "
cat <<EOF > /etc/udev/rules.d/30-amdgpu-pm.rules
KERNEL=="card[012]", SUBSYSTEM=="drm", DRIVERS=="amdgpu", ATTR{device/power_dpm_force_performance_level}="low"
EOF

echo >&2 "===]> Info: [SERVER] SSH 自启 + 合盖不挂起 + 全自动安装器... "

# 预装 SSH 自启 (live 和装好的系统都有)
systemctl enable ssh

# server 版无桌面: squashfs 默认就是 multi-user(纯 TTY), 不需要再 disable gdm。

# 合盖不挂起,只关屏
mkdir -p /etc/systemd/logind.conf.d
cat <<LIDEOF >/etc/systemd/logind.conf.d/lid.conf
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
LIDEOF

# 网络(无图形服务器): 用 systemd-networkd, 插任何 USB 有线网卡(enx*)自动 DHCP。
# netplan renderer=networkd + match en*(热插上来就匹配并 DHCP; 不碰 T2 内部 t2_ncm,
# 那个被前面 udev 规则改名成 t2_ncm, 不匹配 en*)。DNS 交给 systemd-resolved。
mkdir -p /etc/netplan
cat <<'NETEOF' >/etc/netplan/01-dhcp.yaml
network:
  version: 2
  renderer: networkd
  ethernets:
    en-dhcp:
      match:
        name: "en*"
      dhcp4: true
      optional: true
NETEOF
chmod 600 /etc/netplan/01-dhcp.yaml

# 启用 networkd + resolved; 停掉 NetworkManager(服务器不需要, 留着会和 networkd 抢)
systemctl disable NetworkManager 2>/dev/null || true
systemctl enable systemd-networkd systemd-resolved
# resolv.conf 交给 resolved 的 stub; 清掉会抢 resolv.conf 的 resolvconf(若被装上)
ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
apt-get purge -y -qq resolvconf 2>/dev/null || true

# 全自动刷盘安装器: casper live + cmdline 含 autoinstall 时自动把本 squashfs 装到内部 NVMe。
# 装好的系统里安装器会被 auto-install.sh 自身删除/禁用(且 cmdline 不带 autoinstall 也不会触发)。
install -m 0755 /tmp/setup_files/installer/auto-install.sh /usr/local/sbin/auto-install.sh
install -m 0644 /tmp/setup_files/installer/t2-autoinstall.service /etc/systemd/system/t2-autoinstall.service
systemctl enable t2-autoinstall.service

echo >&2 "===]> Info: Cleanup the chroot environment... "

truncate -s 0 /etc/machine-id
rm /sbin/initctl
dpkg-divert --rename --remove /sbin/initctl
apt-get clean
rm -rf /tmp/* ~/.bash_history
rm -rf /tmp/setup_files

umount -lf /dev/pts
umount -lf /sys
umount -lf /proc

export HISTSIZE=0
