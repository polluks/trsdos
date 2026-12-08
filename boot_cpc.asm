; CPC TRSDOS Boot Sector
; Loaded by CPC firmware from T0S0 to $0000, max 512 bytes
; vasm oldstyle syntax

;==============================================================================
; CPC Hardware I/O
;==============================================================================
FDC_STATUS  EQU 0FB7EH     ; uPD765 main status register (read)
FDC_DATA    EQU 0FB7FH     ; uPD765 data register (read/write)
FDC_CTRL    EQU 0FA7EH     ; motor control (bit 0 = motor on)

;==============================================================================
; CPC Firmware Jumpblock
;==============================================================================
TXT_OUTPUT  EQU 0BB5AH
TXT_SET_COL EQU 0BB60H

;==============================================================================
; Boot sector loaded here
;==============================================================================
SYSRES_SIZE EQU 59B0H    ; 22960 bytes (moved by relocator)

    ORG 0

START:
    DI
    LD  SP,0BFFFH

    ; Copy relocator to safe high RAM
    LD  HL,RELOCATOR
    LD  DE,0BE00H
    LD  BC,RELOC_END - RELOCATOR
    LDIR

    ; Display boot message via firmware
    LD  HL,BOOTMSG
msg_l:
    LD  A,(HL)
    OR  A
    JR  Z,msg_d
    PUSH HL
    CALL TXT_OUTPUT
    POP  HL
    INC  HL
    JR  msg_l
msg_d:

    ; Init FDC
    CALL FDC_INIT

    ; Load SYSRES to temp buffer at $6000
    ; 45 sectors x 512 bytes = 23040 bytes
    LD  HL,6000H       ; destination buffer
    LD  D,0            ; track
    LD  E,1            ; sector (1-based)
    LD  B,45           ; sector count
load_l:
    PUSH BC
    PUSH DE
    PUSH HL
    CALL FDC_READ
    JR  NZ,ERR
    POP  HL
    POP  DE
    POP  BC
    ; HL += 512
    LD  A,H
    ADD A,2
    LD  H,A
    ; Advance sector
    INC E
    LD  A,E
    CP  10
    JR  C,load_n
    LD  E,1
    INC D
load_n:
    DJNZ load_l

    ; Jump to relocator at high RAM
    JP  0BE00H

ERR:
    LD  HL,ERRMSG
err_l:
    LD  A,(HL)
    OR  A
    JR  Z,err_h
    PUSH HL
    CALL TXT_OUTPUT
    POP  HL
    INC  HL
    JR  err_l
err_h:
    JR  err_h

;==============================================================================
; Relocator - runs from $BE00 (safe high RAM)
; Copies SYSRES from $6000 buffer to $0000, then jumps to init
;==============================================================================
RELOCATOR:
    LD  HL,6000H
    LD  DE,0
    LD  BC,SYSRES_SIZE
    LDIR
    JP  1E38H
RELOC_END:

;==============================================================================
; FDC: Initialize drive
;==============================================================================
FDC_INIT:
    ; Turn on motor, select drive A, side 0
    LD  BC,FDC_CTRL
    LD  A,00000001B     ; motor on (bit 0; the CPC has no other bits here)
    OUT (C),A
    ; Delay for motor spin-up (~0.5s)
    LD  HL,0
dly:
    DEC HL
    LD  A,H
    OR  L
    JR  NZ,dly
    RET

;==============================================================================
; FDC: Wait for ready to send (RQM=1, DIO=0)
;==============================================================================
FDC_WAIT_SEND:
    LD  BC,FDC_STATUS
ws_l:
    IN  A,(C)
    AND 0C0H
    CP  80H
    JR  NZ,ws_l
    RET

;==============================================================================
; FDC: Wait for ready to receive (RQM=1, DIO=1)
;==============================================================================
FDC_WAIT_RECV:
    LD  BC,FDC_STATUS
wr_l:
    IN  A,(C)
    AND 0C0H
    CP  0C0H
    JR  NZ,wr_l
    RET

;==============================================================================
; FDC: Send byte in A
;==============================================================================
FDC_SEND:
    PUSH BC
    CALL FDC_WAIT_SEND
    LD  BC,FDC_DATA
    OUT (C),A
    POP  BC
    RET

;==============================================================================
; FDC: Receive byte in A
;==============================================================================
FDC_RECV:
    PUSH BC            ; callers use B as DJNZ counter (rd1/rd2)
    CALL FDC_WAIT_RECV
    LD  BC,FDC_DATA
    IN  A,(C)
    POP  BC
    RET

;==============================================================================
; FDC: Sense interrupt status (clears pending interrupt from SEEK)
;==============================================================================
FDC_SENSE:
    LD  A,08H          ; SENSE INTERRUPT STATUS
    CALL FDC_SEND
    CALL FDC_RECV      ; ST0
    CALL FDC_RECV      ; PCN
    RET

;==============================================================================
; FDC: SEEK to track D
;==============================================================================
FDC_SEEK:
    LD  A,0FH          ; SEEK command
    CALL FDC_SEND
    LD  A,0            ; head 0, drive 0
    CALL FDC_SEND
    LD  A,D            ; track
    CALL FDC_SEND
    ; Wait for seek completion
    LD  HL,0
sk_dly:
    DEC HL
    LD  A,H
    OR  L
    JR  NZ,sk_dly
    ; Clear interrupt status
    CALL FDC_SENSE
    RET

;==============================================================================
; FDC_READ: Read one 512-byte sector
; D = track, E = sector (1-based), HL = destination buffer
; Returns: Z = success, NZ = error
;==============================================================================
FDC_READ:
    PUSH HL

    ; SEEK to track
    LD  A,0FH          ; SEEK command
    CALL FDC_SEND
    LD  A,0            ; head 0, drive 0
    CALL FDC_SEND
    LD  A,D            ; track
    CALL FDC_SEND
    ; Wait for seek (simple delay)
    LD  HL,0
sk2_dly:
    DEC HL
    LD  A,H
    OR  L
    JR  NZ,sk2_dly
    ; Sense interrupt
    CALL FDC_SENSE

    POP  HL            ; restore destination

    ; Read Data command (MFM)
    LD  A,46H          ; Read Data, MFM
    CALL FDC_SEND
    XOR  A             ; HD/US: head 0, drive 0 (parameter byte 1 of 8)
    CALL FDC_SEND
    LD  A,D            ; track (C)
    CALL FDC_SEND
    XOR  A             ; head 0 (H)
    CALL FDC_SEND
    LD  A,E            ; sector (R)
    CALL FDC_SEND
    LD  A,2            ; N=2 (512 bytes/sector)
    CALL FDC_SEND
    LD  A,9            ; EOT (9 sectors/track)
    CALL FDC_SEND
    LD  A,02AH         ; GPL (gap)
    CALL FDC_SEND
    LD  A,0FFH         ; DTL (unused when N!=0)
    CALL FDC_SEND

    ; Read 512 data bytes
    LD  B,0            ; 256 iterations
rd1:
    CALL FDC_RECV
    LD  (HL),A
    INC  HL
    DJNZ rd1
    LD  B,0
rd2:
    CALL FDC_RECV
    LD  (HL),A
    INC  HL
    DJNZ rd2

    ; Read 7 result bytes and fold the error bits into E.
    ; The CPC has no TC line, so a successful single-sector read normally
    ; ends with ST0 IC=01 and ST1 EN=1 (end of cylinder) - those are NOT
    ; errors and are masked out.
    CALL FDC_RECV      ; ST0
    AND  098H          ; IC=10/11, EC, NR
    LD   E,A
    CALL FDC_RECV      ; ST1
    AND  037H          ; DE, OR, ND, NW, MA  (EN=80H is expected)
    OR   E
    LD   E,A
    CALL FDC_RECV      ; ST2
    AND  033H          ; DD, WC, BC, MD
    OR   E
    LD   E,A
    CALL FDC_RECV      ; C (track)
    CALL FDC_RECV      ; H (head)
    CALL FDC_RECV      ; R (sector)
    CALL FDC_RECV      ; N (size)

    LD   A,E
    OR   A             ; Z = success, NZ = error
    RET

;==============================================================================
; Data
;==============================================================================
BOOTMSG:
    DB  'Loading TRSDOS...',0

ERRMSG:
    DB  13,'Error loading disk!',0
