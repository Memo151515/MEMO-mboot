#!/bin/sh
# MBoot disk image builder:  ./mkdisk.sh <kernel_flat.bin> [disk.img]
# Layout: LBA0 stage1 | LBA1-8 stage2 | LBA9.. kernel (max 512 KiB)
set -e
KERNEL=${1:?usage: mkdisk.sh <kernel_flat.bin> [disk.img]}
IMG=${2:-disk.img}
HERE=$(pwd)
case "$KERNEL" in /*) ;; *) KERNEL="$HERE/$KERNEL" ;; esac
case "$IMG" in /*) ;; *) IMG="$HERE/$IMG" ;; esac
cd "$(dirname "$0")"
nasm -f bin stage1.asm -o stage1.bin
nasm -f bin stage2.asm -o stage2.bin
[ "$(wc -c < stage1.bin)" -eq 512 ]  || { echo "stage1 must be 512 bytes"; exit 1; }
[ "$(wc -c < stage2.bin)" -eq 4096 ] || { echo "stage2 must be 4096 bytes"; exit 1; }
[ "$(wc -c < "$KERNEL")" -le 524288 ] || { echo "kernel larger than 512 KiB"; exit 1; }
dd if=/dev/zero of="$IMG" bs=1M count=4 status=none
dd if=stage1.bin of="$IMG" bs=512 seek=0 conv=notrunc status=none
dd if=stage2.bin of="$IMG" bs=512 seek=1 conv=notrunc status=none
dd if="$KERNEL" of="$IMG" bs=512 seek=9 conv=notrunc status=none
echo "Created $IMG"
