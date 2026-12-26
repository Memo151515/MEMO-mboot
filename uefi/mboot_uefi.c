/* MNG/MEMO - UEFI loader (gnu-efi).
 *
 * Handover: loads \memo_flat.bin from the ESP volume to physical 1 MiB,
 * allocates a position-independent trampoline below 4 GiB,
 * then jumps to the trampoline which drops to 32-bit protected mode
 * and enters the kernel at 0x100000 — identical to MBoot stage2 handover.
 *
 * Build (see the MEMO-mboot Makefile 'uefi-loader' target).
 */

#include <efi.h>
#include <efilib.h>
#include <efiprot.h>
#include "trampoline_bin.h"

#define KERNEL_PHYS   0x100000       /* where MBoot loads the kernel flat image */
#define BOOTINFO_PHYS 0x5000
#define BOOTINFO_MAGIC 0x4d424f54u
#define BOOTINFO_MMAP  (1u << 2)
#define BOOTINFO_MMAP_MAX 40

struct memo_boot_info {
    UINT32 magic, version, flags;
    UINT32 fb_addr, fb_pitch, fb_width, fb_height, fb_bpp;
    UINT32 mmap_count, mmap_addr, font_addr, boot_drive, vbe_mode;
} __attribute__((packed));

struct memo_mmap_entry {
    UINT64 base, len;
    UINT32 type, acpi;
} __attribute__((packed));

static void copy_to_phys(EFI_PHYSICAL_ADDRESS dst, const UINT8 *src, UINTN size)
{
    volatile UINT8 *out = (volatile UINT8 *)(UINTN)dst;
    for (UINTN i = 0; i < size; i++) out[i] = src[i];
}

/* Obtain a fresh map key and leave UEFI Boot Services before kernel entry. */
static UINTN fill_memo_bootinfo(EFI_MEMORY_DESCRIPTOR *map, UINTN map_size,
                                UINTN desc_size, UINT8 *bootinfo_buffer)
{
    struct memo_boot_info *bi = (struct memo_boot_info *)bootinfo_buffer;
    struct memo_mmap_entry *entries =
        (struct memo_mmap_entry *)(bootinfo_buffer + sizeof(*bi));
    UINTN count = 0;

    SetMem(bootinfo_buffer, 4096, 0);
    bi->magic = BOOTINFO_MAGIC;
    bi->version = 1;
    bi->flags = BOOTINFO_MMAP;
    bi->mmap_addr = BOOTINFO_PHYS + sizeof(*bi);

    for (UINTN off = 0; off + sizeof(EFI_MEMORY_DESCRIPTOR) <= map_size;
         off += desc_size) {
        EFI_MEMORY_DESCRIPTOR *d = (EFI_MEMORY_DESCRIPTOR *)((UINT8 *)map + off);
        if (d->Type != EfiConventionalMemory || count == BOOTINFO_MMAP_MAX) continue;
        entries[count].base = d->PhysicalStart;
        entries[count].len = d->NumberOfPages * 4096ULL;
        entries[count].type = 1; /* MMAP_USABLE in the kernel boot protocol */
        entries[count].acpi = 0;
        count++;
    }
    bi->mmap_count = count;
    return sizeof(*bi) + count * sizeof(*entries);
}

static EFI_STATUS exit_boot_services(EFI_HANDLE image_handle,
                                     UINT8 *bootinfo_buffer,
                                     UINTN *bootinfo_size)
{
    EFI_MEMORY_DESCRIPTOR *map = NULL;
    UINTN map_size = 0, map_key = 0, desc_size = 0;
    UINT32 desc_version = 0;
    EFI_STATUS s;

    s = uefi_call_wrapper(BS->GetMemoryMap, 5, &map_size, NULL, &map_key,
                          &desc_size, &desc_version);
    if (s != EFI_BUFFER_TOO_SMALL || desc_size == 0) return s;

    map_size += desc_size * 64;
    s = uefi_call_wrapper(BS->AllocatePool, 3, EfiLoaderData, map_size,
                          (void **)&map);
    if (EFI_ERROR(s)) return s;

    for (unsigned int attempt = 0; attempt < 8; attempt++) {
        UINTN current_size = map_size;
        s = uefi_call_wrapper(BS->GetMemoryMap, 5, &current_size, map,
                              &map_key, &desc_size, &desc_version);
        if (s == EFI_BUFFER_TOO_SMALL) return s;
        if (EFI_ERROR(s)) return s;

        *bootinfo_size = fill_memo_bootinfo(map, current_size, desc_size,
                                            bootinfo_buffer);

        s = uefi_call_wrapper(BS->ExitBootServices, 2, image_handle, map_key);
        if (s == EFI_SUCCESS) return s;
        if (s != EFI_INVALID_PARAMETER) return s;
    }
    return EFI_INVALID_PARAMETER;
}

/* Read \memo_flat.bin from the ESP volume into a heap buffer. */
static EFI_STATUS
load_kernel_from_esp(EFI_HANDLE image_handle, UINT8 **out_buf, UINTN *out_size)
{
    EFI_LOADED_IMAGE_PROTOCOL *li;
    EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *sfs;
    EFI_FILE_PROTOCOL *root = NULL, *file = NULL;
    EFI_FILE_INFO *info;
    UINTN info_size, file_size, rd;
    UINT8 *buf;
    EFI_STATUS s;
    CHAR16 path[256];
    const CHAR16 *kpath = L"\\memo_flat.bin";
    int i;

    s = uefi_call_wrapper(BS->HandleProtocol, 3, image_handle,
                          &gEfiLoadedImageProtocolGuid, (void **)&li);
    if (EFI_ERROR(s)) return s;

    s = uefi_call_wrapper(BS->HandleProtocol, 3, li->DeviceHandle,
                          &gEfiSimpleFileSystemProtocolGuid, (void **)&sfs);
    if (EFI_ERROR(s)) return s;

    s = uefi_call_wrapper(sfs->OpenVolume, 2, sfs, &root);
    if (EFI_ERROR(s)) return s;

    for (i = 0; kpath[i] && i < 255; i++) path[i] = kpath[i];
    path[i] = 0;

    s = uefi_call_wrapper(root->Open, 5, root, &file, path,
                          EFI_FILE_MODE_READ, 0);
    if (EFI_ERROR(s)) { uefi_call_wrapper(root->Close, 1, root); return s; }

    info_size = sizeof(EFI_FILE_INFO) + 256;
    info = AllocatePool(info_size);
    if (!info) {
        uefi_call_wrapper(file->Close, 1, file);
        uefi_call_wrapper(root->Close, 1, root);
        return EFI_OUT_OF_RESOURCES;
    }

    s = uefi_call_wrapper(file->GetInfo, 4, file, &gEfiFileInfoGuid,
                          &info_size, info);
    if (EFI_ERROR(s)) {
        FreePool(info);
        uefi_call_wrapper(file->Close, 1, file);
        uefi_call_wrapper(root->Close, 1, root);
        return s;
    }

    file_size = info->FileSize;
    FreePool(info);

    /* Reject oversized images instead of silently booting a truncated kernel. */
    if (file_size == 0 || file_size > 512 * 1024) {
        uefi_call_wrapper(file->Close, 1, file);
        uefi_call_wrapper(root->Close, 1, root);
        return EFI_BAD_BUFFER_SIZE;
    }

    buf = AllocatePool(file_size);
    if (!buf) {
        uefi_call_wrapper(file->Close, 1, file);
        uefi_call_wrapper(root->Close, 1, root);
        return EFI_OUT_OF_RESOURCES;
    }

    rd = file_size;
    s = uefi_call_wrapper(file->Read, 3, file, &rd, buf);

    uefi_call_wrapper(file->Close, 1, file);
    uefi_call_wrapper(root->Close, 1, root);

    if (EFI_ERROR(s)) {
        FreePool(buf);
        return s;
    }
    if (rd != file_size) {
        FreePool(buf);
        return EFI_DEVICE_ERROR;
    }

    *out_buf = buf;
    *out_size = rd;
    return EFI_SUCCESS;
}

EFI_STATUS EFIAPI efi_main(EFI_HANDLE image_handle, EFI_SYSTEM_TABLE *system_table)
{
    InitializeLib(image_handle, system_table);
    Print(L"MEMO UEFI loader\r\n");

    /* 1. Load the kernel from the ESP into a temporary buffer. */
    UINT8 *kernel = NULL;
    UINTN size = 0;
    EFI_STATUS s = load_kernel_from_esp(image_handle, &kernel, &size);
    if (EFI_ERROR(s) || !kernel) {
        Print(L"ERROR: cannot load \\memo_flat.bin (%r)\r\n", s);
        return s ? s : EFI_NOT_FOUND;
    }
    Print(L"kernel: %d bytes (heap buffer %p)\r\n", size, kernel);

    /* 2. Place the kernel at physical 1 MiB (AllocateAddress). */
    EFI_PHYSICAL_ADDRESS kaddr = KERNEL_PHYS;
    UINTN kpages = EFI_SIZE_TO_PAGES(size);
    s = uefi_call_wrapper(BS->AllocatePages, 4, AllocateAddress,
                          EfiLoaderData, kpages, &kaddr);
    if (EFI_ERROR(s)) {
        Print(L"ERROR: AllocatePages at 1 MiB failed (%r)\r\n", s);
        return s;
    }
    copy_to_phys(kaddr, kernel, size);
    Print(L"kernel placed at physical 0x%lx\r\n", kaddr);
    Print(L"kernel bytes:");
    for (UINTN i = 0; i < 8; i++) Print(L" %02x", ((volatile UINT8 *)(UINTN)kaddr)[i]);
    Print(L"\r\n");

    /* 3. Allocate the trampoline dynamically: low conventional addresses may
       be reserved or unmapped by firmware. The PIC image supports any address
       below 4 GiB, which is what AllocateMaxAddress guarantees here. */
    EFI_PHYSICAL_ADDRESS taddr = 0xffffffffULL;
    UINTN tpages = EFI_SIZE_TO_PAGES(uefi_trampoline_bin_len);
    s = uefi_call_wrapper(BS->AllocatePages, 4, AllocateMaxAddress,
                          EfiLoaderData, tpages, &taddr);
    if (EFI_ERROR(s)) {
        Print(L"ERROR: cannot allocate trampoline below 4 GiB (%r)\r\n", s);
        return s;
    }
    copy_to_phys(taddr, uefi_trampoline_bin, uefi_trampoline_bin_len);
    Print(L"trampoline placed at physical 0x%lx (%d bytes)\r\n", taddr, uefi_trampoline_bin_len);
    Print(L"trampoline bytes:");
    for (UINTN i = 0; i < 12; i++) Print(L" %02x", ((volatile UINT8 *)(UINTN)taddr)[i]);
    Print(L"\r\n");

    /* Reserve one low-address page for the existing MBoot boot-info ABI.
       The trampoline copies it to physical 0x5000 after paging is disabled. */
    EFI_PHYSICAL_ADDRESS biaddr = 0xffffffffULL;
    s = uefi_call_wrapper(BS->AllocatePages, 4, AllocateMaxAddress,
                          EfiLoaderData, 1, &biaddr);
    if (EFI_ERROR(s)) {
        Print(L"ERROR: cannot allocate boot-info staging page (%r)\r\n", s);
        return s;
    }

    /* 4. Stop using UEFI services, then enter the trampoline. No UEFI
       protocol calls are legal after ExitBootServices succeeds. */
    Print(L"exiting UEFI Boot Services; handoff target 0x%lx\r\n", taddr);
    UINTN bootinfo_size = 0;
    s = exit_boot_services(image_handle, (UINT8 *)(UINTN)biaddr, &bootinfo_size);
    if (EFI_ERROR(s)) for (;;) __asm__ volatile("cli; hlt");

    /* It copies boot-info to 0x5000, drops to 32-bit protected mode, and
       enters the kernel. Both staged addresses are below 4 GiB. */
    __asm__ volatile("mov %0, %%rdi\n\tmov %1, %%rsi\n\tjmp *%2"
                     : : "r"((UINTN)biaddr), "r"(bootinfo_size),
                         "r"((UINTN)taddr)
                     : "rdi", "rsi", "memory");
    __builtin_unreachable();

}
