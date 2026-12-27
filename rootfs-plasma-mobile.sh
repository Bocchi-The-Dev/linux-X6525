#!/bin/bash
# Arch Linux ARM + KDE Plasma Mobile image. Run as root on arm64.
set -e
url=http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz
curl -fL -o alarm.tar.gz $url
curl -fL -o alarm.sig $url.sig
export GNUPGHOME=$(mktemp -d)
gpg --keyserver keyserver.ubuntu.com --recv-keys 68B3537F39A313B3E574D06777193F152BDBE6A6
gpg --verify alarm.sig alarm.tar.gz
unset GNUPGHOME
mkdir root
bsdtar -xpf alarm.tar.gz -C root
mount --bind root root
mount --make-private root
for d in dev proc sys; do mount --rbind /$d root/$d; mount --make-rslave root/$d; done
rm root/etc/resolv.conf
cp -L /etc/resolv.conf root/etc/resolv.conf
sed -i 's/^CheckSpace/#CheckSpace/; s/^\[options\]/[options]\nDisableSandbox/' root/etc/pacman.conf
run() { chroot root "$@"; }
run pacman-key --init
run pacman-key --populate archlinuxarm
run pacman -Rns --noconfirm linux-aarch64
run pacman -Syu --noconfirm --needed sudo mesa networkmanager pipewire pipewire-pulse wireplumber \
	plasma-mobile plasma-settings plasma-keyboard kscreen bluedevil konsole \
	sddm firefox noto-fonts noto-fonts-emoji openssh git

run userdel -r alarm
run useradd -m -G wheel,video,input,render m5a
echo 'm5a:1234' | run chpasswd
echo '%wheel ALL=(ALL) ALL' > root/etc/sudoers.d/wheel
echo m5a > root/etc/hostname
echo 'PARTLABEL=linux / ext4 defaults,noatime,x-systemd.growfs 0 1' > root/etc/fstab
mkdir -p root/etc/sddm.conf.d
printf '[Autologin]\nUser=m5a\nSession=plasma-mobile\n' > root/etc/sddm.conf.d/autologin.conf
run systemctl enable sddm NetworkManager serial-getty@ttyGS0.service

yes | run pacman -Scc
rm root/etc/resolv.conf
ln -s ../run/systemd/resolve/stub-resolv.conf root/etc/resolv.conf
for p in /proc/[0-9]*; do
	if [ "$(readlink "$p/root")" = "$(realpath root)" ]; then kill -9 "${p#/proc/}" || true; fi
done
sleep 1
umount -R root
truncate -s 9G rootfs.img
mkfs.ext4 -q -L linux -d root rootfs.img
xz -T0 -3 -c rootfs.img > plasma-mobile-rootfs.img.xz
