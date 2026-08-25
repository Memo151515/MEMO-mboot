[org 0x7E00]
[bits 16]

KERNEL_LOAD_SEGMENT equ 0x1000
KERNEL_TOTAL_SECTORS equ 256
SECTORS_PER_READ equ 64

stage2_start:
    mov si, msg_stage2
    call print_string

    mov word [sectors_left], KERNEL_TOTAL_SECTORS
    mov word [current_lba], 5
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
    mov es, ax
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

    cli

    lgdt [gdt_descriptor]

    mov eax, cr0
    or eax, 0x1
    mov cr0, eax

    jmp CODE_SEG:protected_mode_start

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

msg_stage2 db "MBoot Stage 2: OK", 13, 10, 0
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
gdt_null:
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

    jmp 0x100000

times 2048 - ($ - $$) db 0