# MBoot v1.3

**MBoot**, x86 mimarisi için sıfırdan yazılmış bir bootloader'dır. GRUB'un GPL lisansından kaçınmak amacıyla geliştirilmiştir ve [MEMO Kernel](https://github.com/Memo151515/MEMO-kernel)'i diskten yükleyip çalıştırmak için tasarlanmıştır.

**MBoot** is a bootloader for x86, written entirely from scratch. It was built to avoid GRUB's GPL license, and is designed to load and run the [MEMO Kernel](https://github.com/Memo151515/MEMO-kernel) from disk.

## Özellikler / Features

- Stage 1: 512 byte'lık MBR boot sector, gerçek mod (real mode)
  Stage 1: 512-byte MBR boot sector, real mode
- BIOS `INT 13h` (extended/LBA) ile disk okuma
  Disk reading via BIOS `INT 13h` (extended/LBA)
- A20 line etkinleştirme
  A20 line enabling
- Kendi GDT kurulumu ve 32-bit Protected Mode geçişi
  Custom GDT setup and 32-bit Protected Mode transition
- Kernel'i diskten okuyup belleğe (1MB) yükleme
  Loading the kernel from disk into memory (1MB)

## v1.1 yenilikleri / What's new in v1.1

- Kernel boyutu 128 KiB → **512 KiB**; disk düzeni: LBA0 stage1 · LBA1-8 stage2 (4 KiB) · LBA9+ kernel
- BIOS **E820 bellek haritası**, **VBE 32-bit linear framebuffer** (1024x768 → 800x600 → 640x480; BIOS mod listesi taranır) ve BIOS 8x16 fontu
- Hepsi `0x5000` adresindeki **boot-info** bloğuyla kernel'e verilir (`MEMO-kernel/include/memo/bootinfo.h`); kernel'e `EAX=0x4D424F54`, `EBX=0x5000` ile atlanır
- `./mkdisk.sh <memo_flat.bin> [disk.img]` disk imajını oluşturur

## v1.2 yenilikleri / What's new in v1.2

- **MEMO Kernel 1.3.0** ile BIOS uyumluluğu; BIOS yükleme yolu değişmedi ve `memo_flat.bin`'i LBA9+'dan yüklemeye devam ediyor
  **MEMO Kernel 1.3.0** BIOS compatibility; the BIOS loading path is unchanged and still loads `memo_flat.bin` from LBA9+

## v1.3 yenilikleri / What's new in v1.3

- x86_64 UEFI uygulaması ESP'den `memo_flat.bin` dosyasını okur, kernel'i 1 MiB'ye yerleştirir ve UEFI Boot Services'i kapatır.
- Konumdan bağımsız geçiş kodu UEFI'nin 64-bit modundan kernel'in beklediği 32-bit korumalı moda geçer; mevcut MBoot boot-info biçimini ve UEFI bellek haritası girdilerini kernel'e iletir.
- QEMU OVMF testi kernel kabuğuna kadar açılışı doğrular: `make uefi-test UEFI_KERNEL=/path/to/memo_flat.bin`.
- EFI imajı oluşturmak için `make uefi-image UEFI_KERNEL=/path/to/memo_flat.bin`; yalnızca EFI uygulamasını derlemek için `make uefi-loader`.
- Bu yol şu an x86_64 içindir. Kernel'in kendi UEFI grafik framebuffer sürücüsü ve tam UEFI runtime hizmetleri yoktur.

The x86_64 UEFI application reads `memo_flat.bin` from the ESP, places the kernel at 1 MiB, exits UEFI Boot Services, switches from UEFI's 64-bit mode to the kernel's 32-bit protected-mode entry, and passes the existing MBoot boot-info layout with UEFI memory-map entries. The QEMU OVMF test verifies boot through the kernel shell. UEFI framebuffer and runtime services are not implemented.

## Gereksinimler / Requirements

- `nasm`
- `qemu` (test için / for testing)
- UEFI için ayrıca GNU-EFI, `mtools`, `parted`, `xxd` ve OVMF firmware dosyaları
  For UEFI: GNU-EFI, `mtools`, `parted`, `xxd`, and OVMF firmware files

## Derleme ve Test / Build and Test

Önce [MEMO Kernel](https://github.com/Memo151515/MEMO-kernel)'i derleyip `memo_flat.bin` dosyasını bu projenin klasörüne kopyalayın (veya Makefile'daki yolu kendi kurulumunuza göre düzenleyin).

First build the [MEMO Kernel](https://github.com/Memo151515/MEMO-kernel) and copy `memo_flat.bin` into this project's folder (or adjust the path in the Makefile to match your setup).

```bash
make mboot-test
```

Bu komut, Stage 1, Stage 2 ve kernel'i birleştirip bir disk imajı (`disk.img`) oluşturur ve QEMU'da çalıştırır.

This assembles Stage 1, Stage 2, and the kernel into a disk image (`disk.img`) and boots it in QEMU.

UEFI testi için kernel'i önce derleyin, sonra:

```bash
make uefi-test UEFI_KERNEL=/path/to/memo_flat.bin
```

This creates a GPT/FAT EFI System Partition and runs it with OVMF. The test passes only when the MEMO shell prompt appears in the QEMU log.

## Yol Haritası / Roadmap

- GRUB benzeri, birden fazla işletim sistemini tarayıp seçim yapılabilen bir açılış menüsü (planlanıyor)
  A GRUB-like boot menu that scans for and lets the user choose between multiple installed OSes (planned)

## Lisans / License

Bu proje **MEMO Free Code License (MFCL)** ile lisanslanmıştır — kodu istediğiniz gibi değiştirebilir, kapalı kaynak türevler oluşturabilirsiniz; tek şart orijinal yazara atıf yapmaktır. Detaylar için `LICENSE` dosyasına bakın.

This project is licensed under the **MEMO Free Code License (MFCL)** — you may modify the code freely and create closed-source derivatives; the only requirement is crediting the original author. See the `LICENSE` file for details.
