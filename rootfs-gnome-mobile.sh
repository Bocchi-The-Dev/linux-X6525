#!/bin/bash
# Arch Linux ARM + GNOME Mobile image. Run as root on arm64.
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
	gnome-shell mutter gdm gnome-session gnome-settings-daemon gnome-control-center \
	nautilus gnome-console gnome-text-editor firefox noto-fonts openssh \
	base-devel git meson ninja gobject-introspection sassc asciidoc bash-completion \
	wayland-protocols xorg-xwayland sysprof evolution-data-server glib2-devel python-docutils

# build the mobile forks over the stock packages
for p in mutter gnome-shell; do
	run git clone --depth 1 --branch "${MOBILE_BRANCH:-mobile-51}" --recurse-submodules \
		"https://gitlab.gnome.org/World/MobileShell/$p-mobile.git" /tmp/$p
	[ $p = mutter ] && opts=-Dtests=disabled || opts=-Dtests=false
	run meson setup /tmp/$p/build /tmp/$p --prefix=/usr --libexecdir=lib --buildtype=release $opts
	run meson install -C /tmp/$p/build
	rm -rf root/tmp/$p
done
run glib-compile-schemas /usr/share/glib-2.0/schemas
# keep upgrades from overwriting the mobile builds
sed -i 's/^\[options\]/[options]\nIgnorePkg = mutter gnome-shell/' root/etc/pacman.conf

run userdel -r alarm
run useradd -m -G wheel,video,input,render m5a
echo 'm5a:1234' | run chpasswd
echo '%wheel ALL=(ALL) ALL' > root/etc/sudoers.d/wheel
printf '[daemon]\nAutomaticLoginEnable=True\nAutomaticLogin=m5a\n' > root/etc/gdm/custom.conf
echo m5a > root/etc/hostname
echo 'LABEL=linux / ext4 defaults,noatime,x-systemd.growfs 0 1' > root/etc/fstab
run systemctl enable gdm NetworkManager serial-getty@ttyGS0.service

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
xz -v -T0 -3 -c rootfs.img > gnome-mobile-rootfs.img.xz
