# Infinix Smart 8 (X6525)

Mainline 7.1-rc1 with patches from https://github.com/Seuj09/pmos-infinix-x6525,
booted the same way as the M5A: flash `boot` only, and the kernel swaps the LK
device tree for its own. No U-Boot.

**Experimental: never booted on a phone.**

## Build (Ubuntu)

    sudo apt install gcc-aarch64-linux-gnu libc6-dev-arm64-cross flex bison bc \
        libssl-dev libelf-dev mkbootimg xxd cpio curl python3 xz-utils git
    ./build-x6525.sh

Output: `out-x6525/boot-mainline-x6525.img`

## Flash

The bootloader must be unlocked. Back up your stock boot image first, and check
that the boot partition is 67108864 bytes (0x4000000), which the image assumes:

    fastboot getvar partition-size:boot_a
    fastboot flash boot_a out-x6525/boot-mainline-x6525.img

To go back, flash the stock boot image to `boot_a`.

## What to expect

With no Linux rootfs the initramfs opens a shell over USB serial (`/dev/ttyACM0`
on the computer). If `userdata` holds an ext4 filesystem with `/sbin/init`, it
boots that instead. Android's userdata is only probed read-only. The M5A rootfs
scripts have not been adapted for this phone.

Cameras, video codec, modem and Trusty are not enabled for boot.img. Touch,
panel and Wi-Fi/BT firmware are built in, but untested.
