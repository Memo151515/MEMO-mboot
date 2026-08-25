# MBoot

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

## Gereksinimler / Requirements

- `nasm`
- `qemu` (test için / for testing)

## Derleme ve Test / Build and Test

Önce [MEMO Kernel](https://github.com/Memo151515/MEMO-kernel)'i derleyip `memo_flat.bin` dosyasını bu projenin klasörüne kopyalayın (veya Makefile'daki yolu kendi kurulumunuza göre düzenleyin).

First build the [MEMO Kernel](https://github.com/Memo151515/MEMO-kernel) and copy `memo_flat.bin` into this project's folder (or adjust the path in the Makefile to match your setup).

```bash
make mboot-test
```

Bu komut, Stage 1, Stage 2 ve kernel'i birleştirip bir disk imajı (`disk.img`) oluşturur ve QEMU'da çalıştırır.

This assembles Stage 1, Stage 2, and the kernel into a disk image (`disk.img`) and boots it in QEMU.

## Yol Haritası / Roadmap

- GRUB benzeri, birden fazla işletim sistemini tarayıp seçim yapılabilen bir açılış menüsü (planlanıyor)
  A GRUB-like boot menu that scans for and lets the user choose between multiple installed OSes (planned)

## Lisans / License

Bu proje **MEMO Free Code License (MFCL)** ile lisanslanmıştır — kodu istediğiniz gibi değiştirebilir, kapalı kaynak türevler oluşturabilirsiniz; tek şart orijinal yazara atıf yapmaktır. Detaylar için `LICENSE` dosyasına bakın.

This project is licensed under the **MEMO Free Code License (MFCL)** — you may modify the code freely and create closed-source derivatives; the only requirement is crediting the original author. See the `LICENSE` file for details.
