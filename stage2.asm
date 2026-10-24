; MBoot v1.1 - Stage 2 (loaded at 0x7E00 by stage 1, 8 sectors)
;   * loads up to 512 KiB of kernel from LBA 9 to 0x10000, then copies it to 1 MiB
;   * collects BIOS memory map (E820), VBE linear framebuffer (32 bpp) and the BIOS 8x16 font
;   * hands everything to the kernel in a boot-info block at 0x5000 (see MEMO-kernel/include/memo/bootinfo.h)
[org 0x7E00]
[bits 16]

KERNEL_LOAD_SEGMENT  equ 0x1000
KERNEL_TOTAL_SECTORS equ 1024            ; 512 KiB maximum kernel size
KERNEL_START_LBA     equ 9
SECTORS_PER_READ     equ 64

BOOTINFO   equ 0x5000
MMAP_BUF   equ 0x5040                    ; up to 40 entries * 24 bytes
VBE_BUF    equ 0x5800
FONT_BUF   equ 0x6000                    ; 4096 bytes
BI_MAGIC   equ 0x4D424F54

stage2_start:
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov si, msg_stage2
    call print_string

    mov word [sectors_left], KERNEL_TOTAL_SECTORS
    mov word [current_lba], KERNEL_START_LBA
    mov word [current_segment], KERNEL_LOAD_SEGMENT

read_loop:
    mov ax, [sectors_left]
    cmp ax, 0
    je read_done
    mov cx, SECTORS_PER_READ
    cmp ax, cx
    jae .use_max
    mov cx, ax
.use_max:
    mov ax, [current_segment]
    mov word [dap_offset], 0
    mov [dap_segment], ax
    mov [dap_count], cx
    mov ax, [current_lba]
    mov [dap_lba], ax
    mov word [dap_lba+2], 0
    mov ah, 0x42
    mov dl, [boot_drive]
    mov si, dap
    int 0x13
    jc disk_error
    mov ax, [sectors_left]
    sub ax, cx
    mov [sectors_left], ax
    mov ax, [current_lba]
    add ax, cx
    mov [current_lba], ax
    mov ax, cx
    shl ax, 5
    add [current_segment], ax
    jmp read_loop

read_done:
    mov si, msg_kernel_loaded
    call print_string
    call enable_a20
    mov si, msg_a20
    call print_string

    ; ---- boot info block ----
    xor ax, ax
    mov es, ax
    mov di, BOOTINFO
    mov cx, 16
    xor eax, eax
    rep stosd
    mov dword [BOOTINFO + 0],  BI_MAGIC
    mov dword [BOOTINFO + 4],  1
    xor eax, eax
    mov al, [boot_drive]
    mov [BOOTINFO + 0x2C], eax

    call get_e820
    call get_font
    call set_vbe

    cli
    lgdt [gdt_descriptor]
    mov eax, cr0
    or eax, 0x1
    mov cr0, eax
    jmp CODE_SEG:protected_mode_start

; ---------------------------------------------------------------- E820
get_e820:
    xor ebx, ebx
    mov di, MMAP_BUF
    xor bp, bp
.next:
    mov eax, 0xE820
    mov edx, 0x534D4150
    mov ecx, 24
    mov dword [es:di+20], 1
    int 0x15
    jc .done
    cmp eax, 0x534D4150
    jne .done
    test cx, cx
    jz .skip
    mov eax, [es:di+8]
    or eax, [es:di+12]
    jz .skip                              ; zero-length entry
    inc bp
    add di, 24
    cmp bp, 40
    jae .done
.skip:
    test ebx, ebx
    jnz .next
.done:
    movzx eax, bp
    mov [BOOTINFO + 0x20], eax
    mov dword [BOOTINFO + 0x24], MMAP_BUF
    or dword [BOOTINFO + 8], 4            ; BI_MMAP
    ret

; ---------------------------------------------------------------- font
get_font:
    push ds
    push es
    push bp
    mov ax, 0x1130
    mov bh, 6                             ; ROM 8x16 font
    int 0x10
    push es
    pop ds
    mov si, bp
    xor ax, ax
    mov es, ax
    mov di, FONT_BUF
    mov cx, 2048
    cld
    rep movsw
    pop bp
    pop es
    pop ds
    mov dword [BOOTINFO + 0x28], FONT_BUF
    or dword [BOOTINFO + 8], 2            ; BI_FONT
    ret

; ---------------------------------------------------------------- VBE
; Walk the BIOS mode list (VBE numbers for 32 bpp are vendor specific) and pick a 32 bpp
; direct-colour linear-framebuffer mode: 1024x768, else 800x600, else 640x480.
VBE_INFO equ 0x5A00

set_vbe:
    mov dword [VBE_INFO], 0x32454256      ; "VBE2"
    mov ax, 0x4F00
    mov di, VBE_INFO
    int 0x10
    cmp ax, 0x004F
    jne .fail
    mov ax, [VBE_INFO + 0x10]
    mov [vbe_list_seg], ax
    mov ax, [VBE_INFO + 0x0E]
    mov [vbe_list_off], ax
    mov bp, want_list
.res:
    mov ax, [bp]
    test ax, ax
    jz .fail
    mov [want_w], ax
    mov ax, [bp + 2]
    mov [want_h], ax
    add bp, 4
    call scan_modes
    jc .res
    movzx eax, word [VBE_BUF + 0x10]
    mov [BOOTINFO + 0x10], eax            ; pitch
    movzx eax, word [VBE_BUF + 0x12]
    mov [BOOTINFO + 0x14], eax            ; width
    movzx eax, word [VBE_BUF + 0x14]
    mov [BOOTINFO + 0x18], eax            ; height
    movzx eax, byte [VBE_BUF + 0x19]
    mov [BOOTINFO + 0x1C], eax            ; bpp
    mov eax, [VBE_BUF + 0x28]
    mov [BOOTINFO + 0x0C], eax            ; framebuffer address
    movzx eax, word [vbe_mode]
    mov [BOOTINFO + 0x30], eax
    or dword [BOOTINFO + 8], 1            ; BI_FB
.fail:
    ret

; CF=0: mode set, VBE_BUF holds its info.  CF=1: nothing matched.
scan_modes:
    mov si, [vbe_list_off]
.m:
    mov fs, [vbe_list_seg]
    mov cx, [fs:si]
    cmp cx, 0xFFFF
    je .none
    add si, 2
    mov [vbe_mode], cx
    pusha
    mov ax, 0x4F01
    mov di, VBE_BUF
    int 0x10
    cmp ax, 0x004F
    popa
    jne .m
    mov ax, [VBE_BUF]
    and ax, 0x0081
    cmp ax, 0x0081
    jne .m
    cmp byte [VBE_BUF + 0x19], 32
    jne .m
    cmp byte [VBE_BUF + 0x1B], 6          ; direct colour
    jne .m
    mov ax, [VBE_BUF + 0x12]
    cmp ax, [want_w]
    jne .m
    mov ax, [VBE_BUF + 0x14]
    cmp ax, [want_h]
    jne .m
    pusha
    mov ax, 0x4F02
    mov bx, [vbe_mode]
    or bx, 0x4000                         ; linear framebuffer
    int 0x10
    cmp ax, 0x004F
    popa
    jne .m
    clc
    ret
.none:
    stc
    ret

want_list dw 1024, 768, 800, 600, 640, 480, 0
want_w dw 0
want_h dw 0
vbe_list_seg dw 0
vbe_list_off dw 0
vbe_mode dw 0

boot_drive db 0x80
sectors_left dw 0
current_lba dw 0
current_segment dw 0

enable_a20:
    in al, 0x92
    or al, 2
    out 0x92, al
    ret

print_string:
    lodsb
    or al, al
    jz .done
    mov ah, 0x0E
    mov bh, 0
    int 0x10
    jmp print_string
.done:
    ret

disk_error:
    mov si, msg_disk_error
    call print_string
    mov bl, ah
    mov si, msg_err_code
    call print_string
    call print_hex_byte
.hang:
    hlt
    jmp .hang

print_hex_byte:
    mov al, bl
    shr al, 4
    call print_hex_digit
    mov al, bl
    and al, 0x0F
    call print_hex_digit
    ret

print_hex_digit:
    cmp al, 10
    jl .digit
    add al, 'A' - 10
    jmp .out
.digit:
    add al, '0'
.out:
    mov ah, 0x0E
    mov bh, 0
    int 0x10
    ret

msg_stage2 db "MBoot v1.1 Stage 2: OK", 13, 10, 0
msg_kernel_loaded db "Kernel loaded from disk", 13, 10, 0
msg_a20 db "A20 line enabled", 13, 10, 0
msg_disk_error db "Disk read error! ", 0
msg_err_code db "Error code: 0x", 0

dap:
    db 0x10
    db 0
dap_count: dw 0
dap_offset: dw 0
dap_segment: dw 0
dap_lba: dd 0
    dd 0

gdt_start:
    dq 0x0
gdt_code:
    dw 0xFFFF
    dw 0x0
    db 0x0
    db 10011010b
    db 11001111b
    db 0x0
gdt_data:
    dw 0xFFFF
    dw 0x0
    db 0x0
    db 10010010b
    db 11001111b
    db 0x0
gdt_end:

gdt_descriptor:
    dw gdt_end - gdt_start - 1
    dd gdt_start

CODE_SEG equ gdt_code - gdt_start
DATA_SEG equ gdt_data - gdt_start

[bits 32]
protected_mode_start:
    mov ax, DATA_SEG
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x90000

    mov esi, 0x10000
    mov edi, 0x100000
    mov ecx, (KERNEL_TOTAL_SECTORS * 512) / 4
    rep movsd

    mov eax, BI_MAGIC
    mov ebx, BOOTINFO
    jmp 0x100000

times 4096 - ($ - $$) db 0
