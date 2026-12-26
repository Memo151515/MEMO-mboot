# MBoot - BIOS path needs nasm; UEFI path needs GNU-EFI, mtools, parted, and QEMU/OVMF.
KERNEL ?= memo_flat.bin
UEFI_KERNEL ?= memo_flat.bin
UEFI_BUILD ?= build/uefi
UEFI_LDS ?= /usr/lib/elf_x86_64_efi.lds
UEFI_CRT ?= /usr/lib/crt0-efi-x86_64.o
UEFI_LIBDIR ?= /usr/lib
OVMF_CODE ?= /usr/share/OVMF/OVMF_CODE.fd
OVMF_VARS ?= /usr/share/OVMF/OVMF_VARS.fd
UEFI_TEST_TIMEOUT ?= 15

all: disk.img

stage1.bin: stage1.asm
	nasm -f bin $< -o $@
stage2.bin: stage2.asm
	nasm -f bin $< -o $@

disk.img: stage1.bin stage2.bin $(KERNEL)
	./mkdisk.sh $(KERNEL) disk.img

mboot-test: disk.img
	qemu-system-x86_64 -drive file=disk.img,format=raw -m 128 -vga std -serial stdio

$(UEFI_BUILD):
	mkdir -p $@

$(UEFI_BUILD)/trampoline.bin: uefi/trampoline.S | $(UEFI_BUILD)
	nasm -f bin $< -o $@

$(UEFI_BUILD)/trampoline_bin.h: $(UEFI_BUILD)/trampoline.bin
	xxd -i -n uefi_trampoline_bin $< > $@

$(UEFI_BUILD)/mboot_uefi.o: uefi/mboot_uefi.c $(UEFI_BUILD)/trampoline_bin.h | $(UEFI_BUILD)
	gcc -I/usr/include/efi -I/usr/include/efi/x86_64 -Iuefi -I$(UEFI_BUILD) -ffreestanding -fno-builtin -fno-stack-protector -fshort-wchar -mno-red-zone -fno-asynchronous-unwind-tables -fPIC -c $< -o $@

$(UEFI_BUILD)/mboot_uefi.so: $(UEFI_BUILD)/mboot_uefi.o
	ld -nostdlib -znocombreloc -shared -Bsymbolic -T $(UEFI_LDS) $(UEFI_CRT) $< -lefi -lgnuefi -L$(UEFI_LIBDIR) -o $@

$(UEFI_BUILD)/BOOTX64.EFI: $(UEFI_BUILD)/mboot_uefi.so
	objcopy --input-target=elf64-x86-64 --output-target=efi-app-x86_64 -j .text -j .sdata -j .data -j .rodata -j .dynamic -j .dynsym -j .rel -j .rela -j .reloc $< $@

uefi-loader: $(UEFI_BUILD)/BOOTX64.EFI

uefi-image: uefi-loader
	@test -f "$(UEFI_KERNEL)" || { echo "Kernel not found: $(UEFI_KERNEL)"; exit 1; }
	truncate -s 70M $(UEFI_BUILD)/disk.img
	parted -s $(UEFI_BUILD)/disk.img mklabel gpt mkpart ESP fat32 1MiB 65MiB set 1 esp on
	mformat -i "$(UEFI_BUILD)/disk.img@@1048576" -F ::
	mmd -i "$(UEFI_BUILD)/disk.img@@1048576" ::/EFI ::/EFI/BOOT
	mcopy -i "$(UEFI_BUILD)/disk.img@@1048576" $(UEFI_BUILD)/BOOTX64.EFI ::/EFI/BOOT/BOOTX64.EFI
	mcopy -i "$(UEFI_BUILD)/disk.img@@1048576" $(UEFI_KERNEL) ::/memo_flat.bin

uefi-test: uefi-image
	cp $(OVMF_VARS) $(UEFI_BUILD)/OVMF_VARS.fd
	@set +e; timeout $(UEFI_TEST_TIMEOUT)s qemu-system-x86_64 -drive if=pflash,format=raw,readonly=on,file=$(OVMF_CODE) -drive if=pflash,format=raw,file=$(UEFI_BUILD)/OVMF_VARS.fd -drive file=$(UEFI_BUILD)/disk.img,format=raw,if=ide,index=0 -m 256 -nographic -monitor none > $(UEFI_BUILD)/uefi-test.log 2>&1; status=$$?; set -e; cat $(UEFI_BUILD)/uefi-test.log; grep -Fq 'root@memo:/#' $(UEFI_BUILD)/uefi-test.log || { echo "UEFI test failed (QEMU exit $$status)"; exit 1; }; echo "UEFI QEMU test: PASS (kernel shell reached; QEMU exit $$status)"

clean:
	rm -f stage1.bin stage2.bin disk.img
	rm -rf build/uefi

.PHONY: all mboot-test uefi-loader uefi-image uefi-test clean
