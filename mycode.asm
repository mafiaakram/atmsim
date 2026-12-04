; ============================================================
;  ATM SIMULATOR v3 - 8086 Assembly (EMU8086)
;  Features: PIN check (3 attempts), Check Balance, Withdraw,
;            Deposit, Exit, Transaction History
;  File handling: balance.dat (saved balance)
;                 history.txt (transaction log, appended)
;  Error handling: negative, zero, invalid, insufficient, overflow
;  Predefined PIN : 1234        Default balance : 5000
; ============================================================

.model small
.stack 100h

.data
    welcome     db 13,10,'==============================',13,10
                db '        WELCOME TO ATM        ',13,10
                db '==============================',13,10,'$'
    msg_pin     db 13,10,'Enter 4-digit PIN: $'
    msg_wrong   db 13,10,'Incorrect PIN. Try again.',13,10,'$'
    msg_denied  db 13,10,'Too many wrong attempts. Access denied.',13,10,'$'
    msg_ok      db 13,10,'PIN accepted.',13,10,'$'

    menu        db 13,10,'------------- MENU -------------',13,10
                db '1. Check Balance',13,10
                db '2. Withdraw Cash',13,10
                db '3. Deposit Cash',13,10
                db '4. Exit',13,10
                db '5. Transaction History',13,10
                db 'Choose an option (1-5): $'
    msg_invalid db 13,10,'Invalid option. Please try again.',13,10,'$'

    msg_bal     db 'Current balance: Rs. $'
    msg_wd      db 'Enter amount to withdraw: $'
    msg_dep     db 'Enter amount to deposit: $'

    ; ---- error messages ----
    msg_badamt  db 13,10,'Error: invalid input. Enter digits only (1 to 65535).',13,10,'$'
    msg_neg     db 13,10,'Error: negative amounts are not allowed.',13,10,'$'
    msg_zero    db 13,10,'Error: amount must be greater than zero.',13,10,'$'
    msg_nofunds db 13,10,'Error: insufficient balance.',13,10,'$'
    msg_ovf     db 13,10,'Error: deposit rejected, balance limit (65535) exceeded.',13,10,'$'

    msg_wdok    db 13,10,'Withdrawal successful.',13,10,'$'
    msg_depok   db 13,10,'Deposit successful.',13,10,'$'
    msg_bye     db 13,10,'Thank you for using the ATM. Goodbye!',13,10,'$'
    crlf        db 13,10,'$'

    ; ---- history display ----
    msg_histhdr db 13,10,'--- TRANSACTION HISTORY (W = Withdraw, D = Deposit) ---',13,10,'$'
    msg_nohist  db 'No transactions recorded yet.',13,10,'$'
    msg_histend db '-------------------------------------------------------',13,10,'$'

    ; ---- file handling ----
    filename    db 'balance.dat',0
    histfile    db 'history.txt',0
    msg_loaded  db 'Account data loaded from file.',13,10,'$'
    msg_newacc  db 'No saved data found. Using default balance.',13,10,'$'
    msg_savefail db 'Warning: could not save balance to file.',13,10,'$'
    file_buf    dw ?
    log_line    db 12 dup(?)
    log_len     dw ?
    hist_ch     db ?
    last_amt    dw ?

    correct_pin db '1245'
    pin_buf     db 4 dup(?)
    balance     dw 5000
    attempts    db 3

.code
main proc
    mov ax, @data
    mov ds, ax
    mov es, ax                  ; ES = DS (needed for CMPSB)

    lea dx, welcome
    call print_str

pin_loop:
    lea dx, msg_pin
    call print_str
    call read_pin
    call check_pin              ; ZF = 1 if PIN matches
    je pin_ok

    dec attempts
    jz denied
    lea dx, msg_wrong
    call print_str
    jmp pin_loop

denied:
    lea dx, msg_denied
    call print_str
    jmp exit_prog

pin_ok:
    lea dx, msg_ok
    call print_str
    call load_balance           ; read saved balance from file

menu_loop:
    lea dx, menu
    call print_str
    mov ah, 1
    int 21h
    push ax
    call print_nl
    pop ax

    cmp al, '1'
    je do_bal
    cmp al, '2'
    je do_wd
    cmp al, '3'
    je do_dep
    cmp al, '4'
    je do_exit
    cmp al, '5'
    je do_hist

    lea dx, msg_invalid
    call print_str
    jmp menu_loop

do_bal:
    call check_balance
    jmp menu_loop
do_wd:
    call withdraw
    jmp menu_loop
do_dep:
    call deposit
    jmp menu_loop
do_hist:
    call view_history
    jmp menu_loop

do_exit:
    lea dx, msg_bye
    call print_str

exit_prog:
    mov ax, 4C00h
    int 21h
main endp

; ------------------------------------------------------------
; PIN procedures
; ------------------------------------------------------------
read_pin proc
    push ax
    push cx
    push dx
    push si
    mov cx, 4
    xor si, si
rp_loop:
    mov ah, 8
    int 21h
    mov pin_buf[si], al
    mov dl, '*'
    mov ah, 2
    int 21h
    inc si
    loop rp_loop
    call print_nl
    pop si
    pop dx
    pop cx
    pop ax
    ret
read_pin endp

check_pin proc                  ; ZF = 1 if equal
    lea si, pin_buf
    lea di, correct_pin
    mov cx, 4
    cld
    repe cmpsb
    ret
check_pin endp

; ------------------------------------------------------------
; Banking operations
; ------------------------------------------------------------
check_balance proc
    lea dx, msg_bal
    call print_str
    mov ax, balance
    call print_number
    call print_nl
    ret
check_balance endp

withdraw proc
    lea dx, msg_wd
    call print_str
    call read_number            ; AX = value, DX = 0 ok / 1 invalid / 2 negative
    cmp dx, 0
    jne wd_err
    cmp ax, 0
    jne wd_nonzero
    mov dx, 3                   ; code 3 = zero amount
    jmp wd_err
wd_nonzero:
    cmp ax, balance
    ja wd_nofunds
    mov last_amt, ax
    sub balance, ax
    call save_balance
    mov ax, last_amt
    mov bl, 'W'
    call log_transaction
    lea dx, msg_wdok
    call print_str
    call check_balance
    ret
wd_err:
    call amount_error
    ret
wd_nofunds:
    lea dx, msg_nofunds
    call print_str
    ret
withdraw endp

deposit proc
    lea dx, msg_dep
    call print_str
    call read_number
    cmp dx, 0
    jne dp_err
    cmp ax, 0
    jne dp_nonzero
    mov dx, 3
    jmp dp_err
dp_nonzero:
    mov last_amt, ax
    add ax, balance
    jc dp_ovf
    mov balance, ax
    call save_balance
    mov ax, last_amt
    mov bl, 'D'
    call log_transaction
    lea dx, msg_depok
    call print_str
    call check_balance
    ret
dp_err:
    call amount_error
    ret
dp_ovf:
    lea dx, msg_ovf
    call print_str
    ret
deposit endp

; ------------------------------------------------------------
; Error handling: DX = error code (1 invalid, 2 negative, 3 zero)
; ------------------------------------------------------------
amount_error proc
    cmp dx, 2
    je ae_neg
    cmp dx, 3
    je ae_zero
    lea dx, msg_badamt
    jmp ae_show
ae_neg:
    lea dx, msg_neg
    jmp ae_show
ae_zero:
    lea dx, msg_zero
ae_show:
    call print_str
    ret
amount_error endp

; ------------------------------------------------------------
; File handling: balance.dat (2 bytes)
; ------------------------------------------------------------
load_balance proc
    push ax
    push bx
    push cx
    push dx
    mov ax, 3D00h               ; open file, read-only
    lea dx, filename
    int 21h
    jc lb_none
    mov bx, ax
    mov ah, 3Fh                 ; read 2 bytes
    mov cx, 2
    lea dx, file_buf
    int 21h
    pushf
    push ax
    mov ah, 3Eh                 ; close file
    int 21h
    pop ax
    popf
    jc lb_none
    cmp ax, 2
    jne lb_none
    mov ax, file_buf
    mov balance, ax
    lea dx, msg_loaded
    call print_str
    jmp lb_exit
lb_none:
    lea dx, msg_newacc
    call print_str
lb_exit:
    pop dx
    pop cx
    pop bx
    pop ax
    ret
load_balance endp

save_balance proc
    push ax
    push bx
    push cx
    push dx
    mov ah, 3Ch                 ; create / overwrite file
    xor cx, cx
    lea dx, filename
    int 21h
    jc sb_fail
    mov bx, ax
    mov ah, 40h                 ; write 2 bytes
    mov cx, 2
    lea dx, balance
    int 21h
    jc sb_close_fail
    mov ah, 3Eh
    int 21h
    jmp sb_exit
sb_close_fail:
    mov ah, 3Eh
    int 21h
sb_fail:
    lea dx, msg_savefail
    call print_str
sb_exit:
    pop dx
    pop cx
    pop bx
    pop ax
    ret
save_balance endp

; ------------------------------------------------------------
; File handling: history.txt (text log, one line per transaction)
; ------------------------------------------------------------
log_transaction proc            ; in: BL = 'W' or 'D', AX = amount
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    ; --- build the line "W 500",13,10 in log_line ---
    mov log_line[0], bl
    mov log_line[1], ' '
    mov di, 2
    xor cx, cx
    mov bx, 10
lt_div:
    xor dx, dx
    div bx
    push dx
    inc cx
    test ax, ax
    jnz lt_div
lt_digits:
    pop dx
    add dl, '0'
    mov log_line[di], dl
    inc di
    loop lt_digits
    mov log_line[di], 13
    inc di
    mov log_line[di], 10
    inc di
    mov log_len, di

    ; --- open for writing, or create if it does not exist ---
    mov ax, 3D01h
    lea dx, histfile
    int 21h
    jnc lt_open
    mov ah, 3Ch
    xor cx, cx
    lea dx, histfile
    int 21h
    jc lt_exit                  ; cannot create: skip logging
lt_open:
    mov bx, ax
    mov ax, 4202h               ; move file pointer to end (append)
    xor cx, cx
    xor dx, dx
    int 21h
    mov ah, 40h                 ; write the line
    mov cx, log_len
    lea dx, log_line
    int 21h
    mov ah, 3Eh                 ; close
    int 21h
lt_exit:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
log_transaction endp

view_history proc
    push ax
    push bx
    push cx
    push dx
    lea dx, msg_histhdr
    call print_str
    mov ax, 3D00h               ; open read-only
    lea dx, histfile
    int 21h
    jc vh_none
    mov bx, ax
vh_read:
    mov ah, 3Fh                 ; read one byte
    mov cx, 1
    lea dx, hist_ch
    int 21h
    jc vh_close
    cmp ax, 0                   ; 0 bytes read = end of file
    je vh_close
    mov dl, hist_ch
    mov ah, 2
    int 21h
    jmp vh_read
vh_close:
    mov ah, 3Eh
    int 21h
    lea dx, msg_histend
    call print_str
    jmp vh_exit
vh_none:
    lea dx, msg_nohist
    call print_str
vh_exit:
    pop dx
    pop cx
    pop bx
    pop ax
    ret
view_history endp

; ------------------------------------------------------------
; Helper procedures
; ------------------------------------------------------------
print_str proc
    push ax
    mov ah, 9
    int 21h
    pop ax
    ret
print_str endp

print_nl proc
    push ax
    push dx
    lea dx, crlf
    mov ah, 9
    int 21h
    pop dx
    pop ax
    ret
print_nl endp

read_number proc                ; out: AX = number
    push bx                     ;      DX = 0 valid, 1 invalid, 2 negative
    push cx
    push si
    xor bx, bx
    xor cx, cx
rn_loop:
    mov ah, 1
    int 21h
    cmp al, 13
    je rn_done
    cmp al, '-'
    je rn_neg
    cmp al, '0'
    jb rn_bad
    cmp al, '9'
    ja rn_bad
    sub al, '0'
    xor ah, ah
    mov si, ax
    mov ax, bx
    mov dx, 10
    mul dx
    jc rn_bad
    add ax, si
    jc rn_bad
    mov bx, ax
    inc cx
    jmp rn_loop
rn_neg:
    call flush_line
    mov dx, 2
    jmp rn_exit
rn_bad:
    call flush_line
    mov dx, 1
    jmp rn_exit
rn_done:
    cmp cx, 0
    je rn_empty
    mov ax, bx
    xor dx, dx
    jmp rn_exit
rn_empty:
    mov dx, 1
rn_exit:
    pop si
    pop cx
    pop bx
    ret
read_number endp

flush_line proc                 ; discard characters until Enter
    push ax
fl_loop:
    mov ah, 1
    int 21h
    cmp al, 13
    jne fl_loop
    pop ax
    ret
flush_line endp

print_number proc
    push ax
    push bx
    push cx
    push dx
    xor cx, cx
    mov bx, 10
pn_div:
    xor dx, dx
    div bx
    push dx
    inc cx
    test ax, ax
    jnz pn_div
pn_out:
    pop dx
    add dl, '0'
    mov ah, 2
    int 21h
    loop pn_out
    pop dx
    pop cx
    pop bx
    pop ax
    ret
print_number endp

end main


