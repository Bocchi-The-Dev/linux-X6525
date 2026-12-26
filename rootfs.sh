#!/bin/sh
# Debian trixie + KDE Plasma image for the "linux" partition. Run as root.
set -e
rm -rf root rootfs.img*
mmdebstrap --arch=arm64 --variant=important \
	--include=systemd-sysv,udev,dbus-user-session,sudo,network-manager,kde-plasma-desktop,sddm,maliit-keyboard,konsole,e2fsprogs,libgl1-mesa-dri \
	trixie root http://deb.debian.org/debian
echo m5a > root/etc/hostname
chroot root useradd -m -s /bin/bash -G sudo,video,input,render m5a
echo 'm5a:1234' | chroot root chpasswd
mkdir -p root/etc/sddm.conf.d
printf '[Autologin]\nUser=m5a\nSession=plasma\n' > root/etc/sddm.conf.d/autologin.conf
printf 'PARTLABEL=linux / ext4 defaults,noatime,x-systemd.growfs 0 1\n' > root/etc/fstab
chroot root systemctl enable serial-getty@ttyGS0.service
chroot root apt-get clean
truncate -s 8G rootfs.img
mkfs.ext4 -q -L linux -d root rootfs.img
xz -T0 -3 rootfs.img
