;****************************************************************
;* Filename: C128_DODVR.ASM                                     *
;* Rev Date: 07 May 96                                          *
;* Version : 1.1                                                *
;****************************************************************
;* Commodore 128 VDC Video Driver for LSDOS 6.3.1L Port         *
;****************************************************************
;*                                                              *
;* Replaces DODVR/ASM. Uses the 8563 VDC for 80-column display. *
;* The VDC is NOT memory-mapped; all access goes through the    *
;* address/status register at $D600 and the data register at    *
;* $D601 (use IN/OUT, and poll status bit 7 before every access).*
;*                                                              *
;* VRAM layout (KERNAL default):                                *
;*   $0000-$07CF  80x25 character codes                         *
;*   $0800-$0FCF  attribute bytes, same offsets as the chars:   *
;*                bits 0-3 RGBI, 4 blink, 5 underline,          *
;*                6 reverse, 7 alternate character set          *
;*   $2000/$3000  standard / alternate character sets           *
;*                                                              *
;* Cursor: hardware cursor (R10 mode bits, R14/R15 position).   *
;* Block scroll: VDC block copy (R24 bit 7, R32/R33, R18/R19,   *
;* R30).  R36 is the DRAM refresh register and is never used.   *
;*                                                              *
;* The clock/heartbeat code must NOT touch the VDC (the select  *
;* register cannot be read back). It formats the time into      *
;* CLKBUF and sets CLKPEND; CLKFLUSH below copies it to the     *
;* screen at the end of the next display call.                  *
;****************************************************************
	SUBTTL	'<C128
	PAGE

;==============================================================================
; Driver Data Area
;==============================================================================
DODVR	JR	DOBGN	;Branch around linkage
	DW	DOEND	;Last memory location used
	DB	3,'$DO'
	DW	DODCB$	;DCB used
	DW	0	;Reserved

DODATA$	EQU	$
DO_MASK	EQU	$-DODATA$
	DB	0	;Scroll protect (bits 0-2), tabs(3), ctl(4)

CURSOR	DW	0	;Cursor row,col (row=H, col=L)
CRSAVE	DB	20H	;Character under cursor (space default)
CRSCHAR	DB	'_'	;Cursor character (unused: hardware cursor)
INVIDEO	DB	0	;Inverse video mask (0=normal, 80h=inverse)
CURSTATE	DB	0	;Cursor on/off state
ALTFONT	EQU	$-DODATA$	;Non-zero: use downloaded font (alt charset)
	DB	0	;Alt charset enable flag
ALTFLAG	EQU	DODATA$+ALTFONT	;Absolute address of the flag

CSRSHAD	DB	VDC_CSR_ON+6	;Shadow of R10 (cursor mode + start line)
R24SHAD	DB	20H	;Shadow of R24 (bit 7 = copy mode, kept 0)

;==============================================================================
; Low level VDC access (every routine polls the ready bit itself)
;==============================================================================

; Wait until the VDC is ready. Needs BC = VDC_ADDR. Destroys A.
VDC_RDY	IN	A,(C)
	ADD	A,A	;Status bit 7 -> carry
	JR	NC,VDC_RDY
	RET

; Select register A. Preserves BC, DE, HL; destroys AF.
VDC_SELREG
	PUSH	BC
	PUSH	AF
	LD	BC,VDC_ADDR
	CALL	VDC_RDY
	POP	AF
	OUT	(C),A	;Select register
	CALL	VDC_RDY
	POP	BC
	RET

; Write C to VDC register A. Preserves BC, DE, HL.
VDC_WRITE
	PUSH	BC
	CALL	VDC_SELREG
	LD	A,C
	LD	BC,VDC_DATA
	OUT	(C),A
	POP	BC
	RET

; Read VDC register A into A. Preserves BC, DE, HL.
VDC_READ
	PUSH	BC
	CALL	VDC_SELREG
	LD	BC,VDC_DATA
	IN	A,(C)
	POP	BC
	RET

; Set the VRAM update address to HL. Preserves BC, DE, HL; destroys AF.
VDC_SETUA
	PUSH	BC
	LD	A,VDC_UAHIGH
	CALL	VDC_SELREG
	LD	BC,VDC_DATA
	OUT	(C),H
	LD	A,VDC_UALOW
	CALL	VDC_SELREG
	LD	BC,VDC_DATA
	OUT	(C),L
	POP	BC
	RET

; Select the VRAM data register (R31). Preserves BC, DE, HL; destroys AF.
VDC_SELDAT
	LD	A,VDC_UDATA
	JP	VDC_SELREG

; Write A to VRAM at the update address (R31 must be selected); the update
; address auto-increments. Preserves BC and A.
VDC_PUT	PUSH	BC
	PUSH	AF
	LD	BC,VDC_ADDR
	CALL	VDC_RDY
	POP	AF
	LD	BC,VDC_DATA
	OUT	(C),A
	POP	BC
	RET

; Read VRAM at the update address into A (R31 must be selected).
VDC_GET	PUSH	BC
	LD	BC,VDC_ADDR
	CALL	VDC_RDY
	LD	BC,VDC_DATA
	IN	A,(C)
	POP	BC
	RET

; Fill BC bytes (>0) of VRAM starting at HL with A. Preserves HL, DE, BC.
VDC_FILL
	PUSH	HL
	PUSH	DE
	PUSH	BC
	LD	D,A
	CALL	VDC_SETUA
	CALL	VDC_SELDAT
VDC_FIL1	LD	A,D
	CALL	VDC_PUT
	DEC	BC
	LD	A,B
	OR	C
	JR	NZ,VDC_FIL1
	POP	BC
	POP	DE
	POP	HL
	RET

; Write BC bytes (>0) from (HL) to VRAM at DE. Preserves HL, DE, BC.
VDC_WRBUF
	PUSH	HL
	PUSH	DE
	PUSH	BC
	EX	DE,HL
	CALL	VDC_SETUA	;HL = VRAM address
	EX	DE,HL
	CALL	VDC_SELDAT
VDC_WRB1	LD	A,(HL)
	CALL	VDC_PUT
	INC	HL
	DEC	BC
	LD	A,B
	OR	C
	JR	NZ,VDC_WRB1
	POP	BC
	POP	DE
	POP	HL
	RET

; Read BC bytes (>0) from VRAM at DE into (HL). Preserves HL, DE, BC.
VDC_RDBUF
	PUSH	HL
	PUSH	DE
	PUSH	BC
	EX	DE,HL
	CALL	VDC_SETUA	;HL = VRAM address
	EX	DE,HL
	CALL	VDC_SELDAT
VDC_RDB1	CALL	VDC_GET
	LD	(HL),A
	INC	HL
	DEC	BC
	LD	A,B
	OR	C
	JR	NZ,VDC_RDB1
	POP	BC
	POP	DE
	POP	HL
	RET

; VDC block copy within VRAM: B bytes (1-255) from DE to HL.
; Preserves all registers.
VDC_COPY
	PUSH	AF
	PUSH	BC
	PUSH	DE
	PUSH	HL
	LD	A,(R24SHAD)
	OR	80H	;Copy mode
	LD	C,A
	LD	A,VDC_VSCROLL
	CALL	VDC_WRITE
	EX	DE,HL	;HL = source
	LD	A,VDC_BLKHIGH
	LD	C,H
	CALL	VDC_WRITE
	LD	A,VDC_BLKLOW
	LD	C,L
	CALL	VDC_WRITE
	EX	DE,HL	;HL = destination
	CALL	VDC_SETUA
	LD	A,VDC_CHRCOUNT
	LD	C,B	;Byte count - starts the copy
	CALL	VDC_WRITE
	PUSH	BC
	LD	BC,VDC_ADDR
	CALL	VDC_RDY	;Wait until the copy has finished
	POP	BC
	LD	A,(R24SHAD)	;Back to fill mode (bit 7 = 0)
	LD	C,A
	LD	A,VDC_VSCROLL
	CALL	VDC_WRITE
	POP	HL
	POP	DE
	POP	BC
	POP	AF
	RET

; Set the hardware cursor to (CURSOR). Preserves all registers.
VDC_SETCURSOR
	PUSH	AF
	PUSH	BC
	PUSH	HL
	LD	HL,(CURSOR)
	CALL	GET_VDC_OFFSET
	LD	A,VDC_CURHIGH
	LD	C,H
	CALL	VDC_WRITE
	LD	A,VDC_CURLOW
	LD	C,L
	CALL	VDC_WRITE
	POP	HL
	POP	BC
	POP	AF
	RET

; Attribute byte for the current video mode -> A (no IX needed).
CURATTR	LD	A,(INVIDEO)
	AND	80H
	LD	A,VDC_ATTR_NORMAL
	JR	Z,CURATT1
	OR	VDC_ATTR_REV
CURATT1	PUSH	AF
	LD	A,(ALTFLAG)
	OR	A
	JR	Z,CURATT2
	POP	AF
	OR	VDC_ATTR_ALT
	RET
CURATT2	POP	AF
	RET

; Store character C with attribute B in the cell at VRAM offset HL.
; Preserves all registers except AF.
PUTCELL	PUSH	HL
	PUSH	DE
	CALL	VDC_SETUA
	CALL	VDC_SELDAT
	LD	A,C
	CALL	VDC_PUT
	LD	DE,VDC_ATTR_BASE
	ADD	HL,DE
	CALL	VDC_SETUA
	CALL	VDC_SELDAT
	LD	A,B
	CALL	VDC_PUT
	POP	DE
	POP	HL
	RET

; Advance HL and DE by one row (80 cells). Destroys A.
ADV80	LD	A,L
	ADD	A,VDC_COLS
	LD	L,A
	JR	NC,ADV801
	INC	H
ADV801	LD	A,E
	ADD	A,VDC_COLS
	LD	E,A
	RET	NC
	INC	D
	RET

; Flush the clock text prepared by the heartbeat to the screen.
; Preserves all registers.
CLKFLUSH
	PUSH	AF
	LD	A,(CLKPEND)
	OR	A
	JR	Z,CLKFL1
	PUSH	BC
	PUSH	DE
	PUSH	HL
	XOR	A
	LD	(CLKPEND),A	;Clear first: a new tick sets it again
	LD	HL,CLKBUF
	LD	DE,CLKVRAM
	LD	BC,8
	CALL	VDC_WRBUF
	POP	HL
	POP	DE
	POP	BC
CLKFL1	POP	AF
	RET

;==============================================================================
; Video Driver Entry Points
;==============================================================================

; Entry from SVC 15, @VDCTL
@VDCTL	JP	@_VDCTL

; Main driver entry
DOBGN	LD	IX,DODATA$
	JP	C,DO_GETCH	;Go on 'GET' request
	PUSH	BC
	LD	A,C	;Get char to display
	BIT	4,(IX+DO_MASK)	;Display controls set?
	JR	NZ,DO_1A	;Go if so
	OR	A	;Char a 0?
	JP	Z,TGGLCTL	;Switch control display if so
	CP	20H	;Video control character?
	JP	C,DO_CONTROL	;Go if control char
DO_1A	CP	0C0H	;Tab or special?
	JR	C,DONORM	;Go on normal characters
	BIT	3,(IX+DO_MASK)	;Tabs or special chars?
	JR	Z,DO_TABS	;Go if video tabs

DONORM	CALL	DO_DSPCHAR	;Display the char
	RES	4,(IX+DO_MASK)	;Turn off CTL bit
DO_RET	POP	BC	;Get orig char
	CALL	VDC_SETCURSOR	;Hardware cursor follows (CURSOR)
	CALL	CLKFLUSH	;Show a pending clock update
	CP	A	;Clear status
	RET

; Tab expansion (C0-FF)
DO_TABS	SUB	0C0H	;Compute spaces
	JR	Z,DO_RET	;Forget if 0
	LD	B,A	;Display requested number
DO_TAB1	LD	C,' '
	CALL	DO_DSPCHAR
	DJNZ	DO_TAB1
	JR	DO_RET

;==============================================================================
; Control Character Processing
;==============================================================================
DO_CONTROL
	LD	HL,DO_RET
	PUSH	HL
	CP	08H	;Backspace?
	JR	Z,BACKSPA
	CP	0AH	;Linefeed?
	JR	Z,LINFEED
	SUB	0DH	;Carriage return?
	JP	Z,DOCON1
	DEC	A	;Cursor on (0EH)?
	JR	Z,CRSON
	DEC	A	;Cursor off (0FH)?
	JR	Z,CRSOFF
	DEC	A	;Reverse video on (10H)?
	JR	Z,DO_INVERT_ENA
	DEC	A	;Reverse video off (11H)?
	JR	Z,DO_INVERT_OFF
	SUB	4	;Swap tab/alternate (12H)?
	JR	Z,TGGLTAB
	DEC	A	;Special/alternate (13H)?
	JR	Z,TGGLALT
	DEC	A	;40 char mode (14H)?
	JR	Z,SET40
	DEC	A	;Cursor backspace (15H)?
	JR	Z,CRSBKSP
	DEC	A	;Cursor forward (16H)?
	JR	Z,CRSFRWD
	DEC	A	;Cursor down (17H)?
	JR	Z,CRSDOWN
	DEC	A	;Cursor up (18H)?
	JR	Z,CRSUP
	DEC	A	;Cursor home (19H)?
	JP	Z,CRSHOME
	DEC	A	;Cursor BOL (1AH)?
	JP	Z,CRSBOL
	DEC	A	;Clear to EOL (1BH)?
	JP	Z,CLREOL
	DEC	A	;Clear to EOS (1CH)?
	JP	Z,CLREOF
	XOR	A
	RET

; Set cursor to BOL (Beginning of Line)
CRSBOL	LD	HL,(CURSOR)
	LD	L,0	;Col = 0
	LD	(CURSOR),HL
	CALL	VDC_SETCURSOR
	RET

; Cursor on/off: hardware cursor mode in R10 bits 6-5. R10 is kept in a
; shadow byte so it never has to be read back.
CRSON	LD	A,VDC_CSR_ON
	JR	CSR_SET
CRSOFF	LD	A,VDC_CSR_OFF
CSR_SET	PUSH	BC
	LD	B,A
	LD	A,(CSRSHAD)
	AND	1FH	;Keep the start scan line
	OR	B
	LD	(CSRSHAD),A
	LD	C,A
	LD	A,VDC_CURSTART
	CALL	VDC_WRITE
	POP	BC
	RET

; Home cursor
CRSHOME	LD	HL,0
	LD	(CURSOR),HL
	CALL	VDC_SETCURSOR
    ; Reset to normal video
	XOR	A
	LD	(INVIDEO),A
	RET

; Backspace and erase cursor
BACKSPA	CALL	CRSBKSP
	RET	Z
	LD	C,' '
	JP	PUT_@

; Backspace cursor (returns Z if already at column 0, NZ if it moved)
CRSBKSP	LD	HL,(CURSOR)
	LD	A,L
	OR	A
	RET	Z	;Already at col 0
	DEC	L
	LD	(CURSOR),HL
	CALL	VDC_SETCURSOR
	OR	1	;NZ = moved
	RET

; Cursor forward
CRSFRWD	LD	HL,(CURSOR)
	LD	A,L
	CP	VDC_COLS-1
	RET	NC	;At edge
	INC	L
	LD	(CURSOR),HL
	CALL	VDC_SETCURSOR
	RET

; Cursor up
CRSUP	LD	HL,(CURSOR)
	LD	A,H
	OR	A
	RET	Z	;At top
	DEC	H
	LD	(CURSOR),HL
	CALL	VDC_SETCURSOR
	RET

; Cursor down
CRSDOWN	LD	HL,(CURSOR)
	LD	A,H
	CP	VDC_ROWS-1
	JR	Z,DO_SCROLL	;Scroll if at bottom
	INC	H
	LD	(CURSOR),HL
	CALL	VDC_SETCURSOR
	RET

; Linefeed
DOCON1
LINFEED	CALL	CRSBOL	;Move to BOL
	LD	HL,(CURSOR)
	LD	A,H
	CP	VDC_ROWS-1
	JR	Z,DO_SCROLL	;Scroll if at bottom
	INC	H	;Move down
	LD	(CURSOR),HL
	CALL	VDC_SETCURSOR
	RET

; Scroll the screen up one line (rows below the scroll-protected top rows).
; Character and attribute planes are moved with the VDC block copy.
DO_SCROLL
	PUSH	AF
	PUSH	BC
	PUSH	DE
	PUSH	HL
	LD	A,(DODATA$)
	AND	7	;Protected top rows
	LD	C,VDC_ROWS-1
	LD	HL,0	;Destination = row 0
	LD	DE,VDC_COLS	;Source = row 1
	OR	A
	JR	Z,DO_SC1
	LD	B,A
DO_SC0	CALL	ADV80	;Skip a protected row
	DEC	C
	DJNZ	DO_SC0
DO_SC1	LD	B,VDC_COLS
	CALL	VDC_COPY	;Character plane
	PUSH	HL
	PUSH	DE
	LD	A,H
	ADD	A,VDC_ATTR_BASE/256
	LD	H,A
	LD	A,D
	ADD	A,VDC_ATTR_BASE/256
	LD	D,A
	CALL	VDC_COPY	;Attribute plane
	POP	DE
	POP	HL
	CALL	ADV80
	DEC	C
	JR	NZ,DO_SC1
    ; Clear the last row (characters and attributes)
	LD	HL,VDC_COLS*(VDC_ROWS-1)
	LD	BC,VDC_COLS
	LD	A,' '
	CALL	VDC_FILL
	LD	HL,VDC_ATTR_BASE+VDC_COLS*(VDC_ROWS-1)
	LD	A,VDC_ATTR_NORMAL
	CALL	VDC_FILL
	POP	HL
	POP	DE
	POP	BC
	POP	AF
	RET

; Clear to end of line
CLREOL	PUSH	AF
	PUSH	BC
	PUSH	DE
	PUSH	HL
	LD	HL,(CURSOR)
	CALL	GET_VDC_OFFSET	;HL = offset in VRAM
	LD	A,(CURSOR)	;Column
	LD	C,A
	LD	A,VDC_COLS
	SUB	C
	LD	C,A
	LD	B,0	;BC = cells left on the line
	LD	A,' '
	CALL	VDC_FILL
	LD	DE,VDC_ATTR_BASE
	ADD	HL,DE
	LD	A,VDC_ATTR_NORMAL
	CALL	VDC_FILL
	POP	HL
	POP	DE
	POP	BC
	POP	AF
	RET

; Clear to end of screen
CLREOF	PUSH	AF
	PUSH	BC
	PUSH	DE
	PUSH	HL
	LD	HL,(CURSOR)
	CALL	GET_VDC_OFFSET	;HL = offset in VRAM
	LD	D,H
	LD	E,L	;DE = offset
	LD	HL,VDC_CRTSIZE
	OR	A
	SBC	HL,DE	;HL = cells left on the screen
	LD	B,H
	LD	C,L
	EX	DE,HL	;HL = offset
	LD	A,B
	OR	C
	JR	Z,CLREOF1
	LD	A,' '
	CALL	VDC_FILL
	LD	DE,VDC_ATTR_BASE
	ADD	HL,DE
	LD	A,VDC_ATTR_NORMAL
	CALL	VDC_FILL
CLREOF1	POP	HL
	POP	DE
	POP	BC
	POP	AF
	RET

; Reverse video enable/disable
DO_INVERT_ENA
	LD	A,80H
	LD	(INVIDEO),A
	RET
DO_INVERT_OFF
	XOR	A
	LD	(INVIDEO),A
	RET

; Toggle control character display
TGGLCTL	LD	A,10H
	XOR	(IX+DO_MASK)
	LD	(IX+DO_MASK),A
	RET

; Toggle tab/alternate mode
TGGLTAB	LD	A,8
	XOR	(IX+DO_MASK)
	LD	(IX+DO_MASK),A
	RET

; Toggle alternate character set (attribute bit 7 of the cells written next)
TGGLALT	LD	A,(IX+ALTFONT)
	XOR	1
	LD	(IX+ALTFONT),A
	RET

; Set 40 column mode (VDC always 80 cols, so ignore the request)
SET40	RET

;==============================================================================
; GET request at cursor position
;==============================================================================
DO_GETCH
	LD	HL,(CURSOR)
	CALL	GET_VDC_OFFSET
	CALL	VDC_SETUA	;Read address = cell at the cursor
	CALL	VDC_SELDAT
	CALL	VDC_GET	;Read character
	LD	C,A
	CP	A	;Set Z flag
	RET

;==============================================================================
; Display a character (C) at the cursor position and advance the cursor
;==============================================================================
DO_DSPCHAR
	PUSH	BC
	CALL	PUT_@
	POP	BC
	LD	HL,(CURSOR)
	INC	L
	LD	A,L
	CP	VDC_COLS
	JR	C,DO_DSP1
    ; Wrap to next line
	LD	L,0
	INC	H
	LD	A,H
	CP	VDC_ROWS
	JR	C,DO_DSP1
	DEC	H	;Stay on last row and scroll
	CALL	DO_SCROLL
DO_DSP1	LD	(CURSOR),HL
	RET

; Put character C (with the current attributes) at the cursor, no advance.
PUT_@	PUSH	HL
	PUSH	BC
	LD	HL,(CURSOR)
	CALL	GET_VDC_OFFSET
	CALL	CURATTR
	LD	B,A
	CALL	PUTCELL
	POP	BC
	POP	HL
	RET

;==============================================================================
; Calculate VDC VRAM offset from (row, col)
; Input: H = row, L = col
; Output: HL = offset into VDC VRAM (row*80 + col)
;==============================================================================
GET_VDC_OFFSET
	PUSH	BC
	PUSH	DE
	LD	E,L	;E = col
	LD	L,H
	LD	H,0	;HL = row
	LD	B,H
	LD	C,L	;BC = row
	ADD	HL,HL	;*2
	ADD	HL,HL	;*4
	ADD	HL,BC	;*5
	ADD	HL,HL	;*10
	ADD	HL,HL	;*20
	ADD	HL,HL	;*40
	ADD	HL,HL	;*80
	LD	D,0
	ADD	HL,DE	;+ col
	POP	DE
	POP	BC
	RET

;==============================================================================
; @VDCTL SVC Handler (video control functions)
;==============================================================================
@_VDCTL
	LD	A,9	;Check for VIDLINE (function 9)
	CP	B
	JR	Z,VIDLIN
	LD	A,43	;Prepare for error
	DEC	B
	JR	Z,GET_@_ROWCOL	;Function 1: Get char at row,col
	DEC	B
	JR	Z,PUT_@_ROWCOL	;Function 2: Put char at row,col
	DEC	B
	JR	Z,@VDCTL3	;Function 3: Set cursor to H,L
	DEC	B
	JR	Z,ADDR_2_ROWCOL	;Function 4: Get cursor row,col
	DEC	B
	JR	Z,VIDMOV1	;Function 5: User RAM to video
	DEC	B
	JR	Z,VIDMOVE	;Function 6: Video to user RAM
	DEC	B
	JP	Z,SET_SCROLL	;Function 7: Set scroll protect
	DEC	B
	RET	NZ	;Function 8: Set cursor char
	PUSH	HL
	LD	HL,CRSCHAR
	LD	A,(HL)
	LD	(HL),C
	POP	HL
	RET

; Set cursor position from (H,L)
@VDCTL3	LD	(CURSOR),HL
	CALL	VDC_SETCURSOR
	RET

; Put character at row,col (H=row, L=col, C=char); the cursor does not move
PUT_@_ROWCOL
	PUSH	HL
	PUSH	BC
	CALL	GET_VDC_OFFSET	;HL = VDC offset
	CALL	CURATTR
	LD	B,A
	CALL	PUTCELL	;C = char, B = attribute
	POP	BC
	POP	HL
	XOR	A
	RET

; Get character at row,col (H=row, L=col)
GET_@_ROWCOL
	PUSH	HL
	CALL	GET_VDC_OFFSET
	CALL	VDC_SETUA
	CALL	VDC_SELDAT
	CALL	VDC_GET	;Read character
	LD	C,A
	POP	HL
	CP	A	;Set Z flag
	RET

; Get cursor position as row,col
ADDR_2_ROWCOL
	LD	HL,(CURSOR)
	RET

; VIDLIN: Move one screen line between video and a user buffer.
; H = row, DE = user buffer, C = 0: video -> user, else user -> video.
VIDLIN	LD	A,H
	CP	VDC_ROWS
	JR	NC,PERR
	LD	L,0	;Always start at col 0
	PUSH	DE	;Save user buffer
	CALL	GET_VDC_OFFSET	;HL = VRAM offset of the row start
	POP	DE	;DE = user buffer
	EX	DE,HL	;HL = user buffer, DE = VRAM offset
	LD	A,C
	OR	A
	LD	BC,VDC_COLS
	JR	Z,VIDLIN1	;Video to user
	CALL	VDC_WRBUF	;User to video
	EX	DE,HL
	LD	DE,VDC_ATTR_BASE	;Reset the row's attributes
	ADD	HL,DE
	LD	A,VDC_ATTR_NORMAL
	CALL	VDC_FILL
	XOR	A
	RET
VIDLIN1	CALL	VDC_RDBUF
	XOR	A
	RET

; Video RAM to/from user buffer (HL = user buffer, video starts at offset 0).
VIDMOVE	LD	A,H	;Check user buffer is valid
	ADD	A,8
	CP	24H+8
	JR	C,PERR
	LD	DE,0
	LD	BC,VDC_CRTSIZE
	CALL	VDC_RDBUF	;Video to user
	CP	A
	RET
VIDMOV1	LD	DE,0
	LD	BC,VDC_CRTSIZE
	CALL	VDC_WRBUF	;User to video
	LD	HL,VDC_ATTR_BASE	;Normal attributes everywhere
	LD	A,VDC_ATTR_NORMAL
	CALL	VDC_FILL
	CP	A
	RET

; Set scroll protect
SET_SCROLL
	LD	A,C
	AND	7
	LD	C,A
	LD	A,(DODATA$)
	AND	0F8H
	OR	C
	LD	(DODATA$),A
	XOR	A
	RET

; Error - parameter error
PERR	LD	A,43
	OR	A
	RET

DOEND	EQU	$-1
