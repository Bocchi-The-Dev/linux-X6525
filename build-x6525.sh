#!/bin/sh
# boot.img for the Infinix Smart 8 (X6525). Output: out-x6525/boot-mainline-x6525.img
# Patches and firmware are from https://github.com/Seuj09/pmos-infinix-x6525
set -e
PMOS=https://raw.githubusercontent.com/Seuj09/pmos-infinix-x6525/a4d8375edd4f98b3fcdb8deb9ba6baffff87e060/firmware
BASE=4a5b97b821b846f9a25a99a4fdcb3040fd910965
top=$(cd "$(dirname "$0")" && pwd)
out=$top/out-x6525
if [ ! -d "$top/linux-x6525" ]; then
	git init -q "$top/linux-x6525"
	git -C "$top/linux-x6525" fetch -q --depth 1 https://github.com/external-mirrors/ums9230-mainline-linux $BASE
	git -C "$top/linux-x6525" checkout -q FETCH_HEAD
fi
cd "$top/linux-x6525"
git reset -q --hard
git clean -qfd
for p in "$top"/x6525/patches/*.patch "$top"/patches/010[01]-*.patch; do git apply "$p"; done

# device tree swap and watchdog, as in build.sh
cp "$top"/x6525/boot/x6525_handoff.c "$top"/x6525/boot/x6525_wdt.c arch/arm64/kernel/
echo 'obj-y += x6525_handoff.o x6525_wdt.o' >> arch/arm64/kernel/Makefile
sed -i '/^static void __init setup_machine_fdt(phys_addr_t dt_phys)/i void __init x6525_handoff(void *lk, int capacity);\n' arch/arm64/kernel/setup.c
sed -i 's/^\(\s*\)if (!early_init_dt_scan(dt_virt, dt_phys)) {/\1if (dt_virt)\n\1\tx6525_handoff(dt_virt, size);\n\n&/' arch/arm64/kernel/setup.c
grep -q 'x6525_handoff(dt_virt, size)' arch/arm64/kernel/setup.c

# initramfs and built-in firmware
cp "$top/x6525/boot/initramfs.list" .
mkdir -p x6525/firmware/postmarketos/sprd
cp "$top/x6525/boot/init" x6525/
cp "$top"/firmware/regulatory.db* x6525/firmware/
for f in firmware-infinix-x6525-1.tar.gz firmware-infinix-x6525-wcn-3.tar.gz; do
	curl -fsSL -o x6525/$f $PMOS/$f
done
tar xzf x6525/firmware-infinix-x6525-1.tar.gz -C x6525/firmware/postmarketos/sprd
tar xzf x6525/firmware-infinix-x6525-wcn-3.tar.gz -C x6525/firmware

# sound profiles: the M5A's, renamed for this card (same codec and speaker amp)
u=x6525/ucm
rm -rf $u
mkdir -p $u/Unisoc/ums9230 $u/conf.d/infinix-x6525 $u/conf.d/ums9230-card
cp -r "$top/ucm/Unisoc/ums9230/freeyond-m5a" $u/Unisoc/ums9230/infinix-x6525
mv $u/Unisoc/ums9230/infinix-x6525/freeyond-m5a.conf $u/Unisoc/ums9230/infinix-x6525/infinix-x6525.conf
for d in infinix-x6525 ums9230-card; do
	cp "$top/ucm/conf.d/ums9230-card/freeyond-m5a.conf" $u/conf.d/$d/infinix-x6525.conf
done
find $u -type f -exec sed -i 's/freeyond-m5a/infinix-x6525/g; s/FreeYond M5A/Infinix Smart 8/g' {} +
(cd x6525 && find ucm -type d | sed 's|.*|dir /& 755 0 0|'; find ucm -type f | sed 's|.*|file /& x6525/& 644 0 0|') >>initramfs.list

if [ "$(uname -m)" = aarch64 ]; then
	cp /bin/busybox x6525/busybox
else
	export CROSS_COMPILE=aarch64-linux-gnu-
	. /etc/os-release
	ports=http://ports.ubuntu.com/ubuntu-ports
	deb=$(curl -fsSL $ports/dists/$VERSION_CODENAME/main/binary-arm64/Packages.xz | xz -dc |
		awk '$1=="Package:"{p=$2} p=="busybox-static" && $1=="Filename:"{print $2}')
	curl -fsSL -o busybox.deb $ports/$deb
	dpkg-deb -x busybox.deb busybox-arm64
	cp "$(find busybox-arm64 -type f -name busybox)" x6525/busybox
fi

export ARCH=arm64
make -s defconfig
# drop every other vendor's SoC support
for a in $(sed -n 's/^CONFIG_\(ARCH_[A-Z0-9_]*\)=y$/\1/p' .config); do
	grep -q "^config $a\$" arch/arm64/Kconfig.platforms && [ $a != ARCH_SPRD ] &&
		sed -i "s/^CONFIG_$a=y/# CONFIG_$a is not set/" .config
done
cat "$top/m5a.config" "$top/x6525/boot/x6525.config" >> .config
make -s olddefconfig
for c in ARCH_SPRD SPRD_UMS9230_CLK MMC_SDHCI_SPRD MMC_BLOCK USB_MUSB_SPRD USB_CONFIGFS_ACM DRM_SPRD DRM_PANEL_TD4160_HX TOUCHSCREEN_OVT_TCM_SPI SND_SOC_GTM601 SND_SOC_SPRD_UMS9230 SPRD_AGDSP ARM_SPRD_CPUFREQ_V2 FUEL_GAUGE_SC27XX POWER_RESET_SC27XX DRM_PANFROST INITRAMFS_FORCE CMDLINE_FORCE; do
	grep -q "^CONFIG_$c=y" .config || { echo "missing $c"; exit 1; }
done
make -s sprd/ums9230-infinix-x6525.dtb
(echo 'static const u8 x6525_dtb[] __initconst __aligned(8) = {'
 xxd -i < arch/arm64/boot/dts/sprd/ums9230-infinix-x6525.dtb
 echo '};') > arch/arm64/kernel/x6525_dtb.h
make -s -j"$(nproc)" Image

mkdir -p "$out" x6525/py/gki x6525/rd/first_stage_ramdisk
echo 'generate_gki_certificate = None' > x6525/py/gki/generate_gki_certificate.py
(cd x6525/rd && find . | cpio -o -H newc -R 0:0 | gzip -9n) > x6525/ramdisk.gz
PYTHONPATH=x6525/py mkbootimg --header_version 4 --ramdisk x6525/ramdisk.gz --kernel arch/arm64/boot/Image -o "$out/boot-mainline-x6525.img"
curl -fsSL -o x6525/avbtool.py https://raw.githubusercontent.com/LineageOS/android_external_avb/5b9967317241775cdf985c9236741ac4243de420/avbtool.py
python3 x6525/avbtool.py add_hash_footer --image "$out/boot-mainline-x6525.img" --partition_name boot --partition_size 67108864
cp arch/arm64/boot/dts/sprd/ums9230-infinix-x6525.dtb System.map "$out/"
cp .config "$out/config"
ls -l "$out"
