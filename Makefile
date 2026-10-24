# MBoot - needs nasm (and qemu for the test target)
KERNEL ?= memo_flat.bin

all: disk.img

stage1.bin: stage1.asm
	nasm -f bin $< -o $@
stage2.bin: stage2.asm
	nasm -f bin $< -o $@

disk.img: stage1.bin stage2.bin $(KERNEL)
	./mkdisk.sh $(KERNEL) disk.img

mboot-test: disk.img
	qemu-system-x86_64 -drive file=disk.img,format=raw -m 128 -vga std -serial stdio

clean:
	rm -f stage1.bin stage2.bin disk.img

.PHONY: all mboot-test clean
