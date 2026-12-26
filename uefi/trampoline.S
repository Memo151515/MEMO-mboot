; MNG/MEMO - UEFI trampoline: long mode -> 32-bit protected mode -> kernel entry
; Position independent flat binary. MBoot allocates a page for it and enters
; it at the allocation address, so it does not depend on reserved low memory.
;
; Handover matches MBoot stage2: kernel flat image at physical 1 MiB,
; entered in 32-bit protected mode, paging off.

org 0
bits 64
default rel

trampoline_32:
    cli
    mov ebx, edi                    ; staged boot-info physical address
    mov ebp, esi                    ; staged boot-info byte count

    ; Build the run-time GDT base because UEFI may allocate us anywhere below 4G.
    lea rax, [rel gdt32]
    mov [rel gdt32_ptr64 + 2], rax
    lgdt [rel gdt32_ptr64]

    ; A far return is valid in 64-bit mode; selector 0x08 has L=0,D=1.
    ; This changes CS to 32-bit compatibility mode before paging is disabled.
    lea rax, [rel compat_start]
    push qword 0x08
    push rax
    db 0x48, 0xCB               ; RETFQ

bits 32
compat_start:
    ; disable paging
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax

    ; disable long mode
    mov ecx, 0xC0000080
    rdmsr
    and eax, 0xFFFFFEFF
    wrmsr

    ; segment registers to our data selector 0x10
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; stack below the kernel (kernel starts at 1 MiB)
    mov esp, 0x90000
    mov esi, ebx
    mov edi, 0x5000
    mov ecx, ebp
    cld
    rep movsb                       ; install the legacy MBoot boot-info ABI

    ; far jump to kernel entry at physical 1 MiB via code segment 0x08
    jmp 0x08:0x100000

section .data align=8

gdt32:
    dq 0                                ; null descriptor
gdt32_code:
    dw 0xffff                           ; limit 0-15
    dw 0x0000                           ; base 0-15
    db 0x00                             ; base 16-23
    db 0x9a                             ; present, ring0, code, execute/read
    db 0xcf                             ; limit 16-19, 4K granularity, 32-bit default
    db 0x00                             ; base 24-31
gdt32_data:
    dw 0xffff
    dw 0x0000
    db 0x00
    db 0x92                             ; present, ring0, data, read/write
    db 0xcf
    db 0x00
gdt32_end:

gdt32_ptr64:
    dw gdt32_end - gdt32 - 1
    dq gdt32

trampoline_end:
