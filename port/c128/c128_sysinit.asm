;****************************************************************
;* Filename: C128_SYSINIT.ASM					*
;* Rev Date: 07 May 96						*
;* Version : 1.0							*
;****************************************************************
;* Commodore 128 System Initialization for LSDOS 6.3.1L Port	*
;****************************************************************
;*								*
;* Replaces SYSINIT4/ASM. Handles C128-specific hardware		*
;* initialization: VDC setup, CIA initialization, MMU setup,	*
;* SID initialization, and boot-time device detection.		*
;*								*
;****************************************************************
	SUBTTL	'<C128 System Initialization>'
	PAGE


;==============================================================================
; Cursor positions for C128 80-column display
;==============================================================================
DATEROW	EQU	21		;Row for DATE prompt
DATECOL	EQU	27		;Column for DATE prompt
TIMEROW	EQU	22		;Row for TIME prompt
TIMECOL	EQU	27
SYSGROW	EQU	21
DINIROW	EQU	21
PACKROW	EQU	2
PACKCOL	EQU	30
VERROW	EQU	2
VERCOL	EQU	40

;==============================================================================
; VDC Initialization Table - 80x25 text mode
;==============================================================================
VDC_INIT_TABLE
	DB	VDC_HTOTAL,	126	;Horizontal total
	DB	VDC_HDISP,	80	;Horizontal displayed (80 cols)
	DB	VDC_HSYNC,	98	;Horizontal sync position
	DB	VDC_VTOTAL,	33	;Vertical total
	DB	VDC_VADJ,	18	;Vertical total adjust
	DB	VDC_VDISP,	25	;Vertical displayed (25 rows)
	DB	VDC_VSYNC,	34	;Vertical sync position
	DB	VDC_ILACE,	0	;Interlace mode
	DB	8,		162	;Character row total
	DB	VDC_ROWSCAN,	7	;Max scan line (8x8 chars)
	DB	VDC_CURSTART,	6	;Cursor start scan line
	DB	VDC_CUREND,	7	;Cursor end scan line
	DB	VDC_SAHIGH,	0	;Display start high
	DB	VDC_SALOW,	0	;Display start low
	DB	VDC_CURHIGH,	0	;Cursor pos high
	DB	VDC_CURLOW,	0	;Cursor pos low
	DB	VDC_VSYNCPOS,	5	;VSYNC position
	DB	28,		0	;Attribute memory address high
	DB	29,		0	;Attribute memory address low
	DB	VDC_CHRCOUNT,	80	;Character count per row
	DB	VDC_MEMREFR,	19	;Memory refresh
	DB	32,		0	;Block source high
	DB	33,		0	;Block source low
	DB	34,		0	;Block destination high
	DB	35,		0	;Block destination low
	DB	VDC_BLINK,	0	;Blink rate
	DB	36,		0	;Attribute register
	DB	37,		0	;Reserved
VDC_INIT_END

;==============================================================================
; Main Initialization Entry Point
;==============================================================================
	ORG	1E00H+START$

	DI
	LD	HL,@RSTNMI	;Reset NMI vector
	LD	(@NMI+1),HL

;==============================================================================
; Display Pack Name and Version
;==============================================================================
	; (The VDC RAM is not memory-mapped: the pack name and date are written
	;  through the VDC routines after the VDC has been initialized, below.)

;==============================================================================
; Initialize Hardware
;==============================================================================
	XOR	A
	LD	HL,STACK$+1
CLRLOOP	DEC	L
	LD	(HL),A
	JR	NZ,CLRLOOP

	IM	1		;Interrupt mode 1
	LD	SP,STACK$
	XOR	A
	LD	(LBANK$),A

;==============================================================================
; Initialize CIA #1 (keyboard, TOD, NMI)
;==============================================================================
	; Set all CIA #1 ports to input initially
	XOR	A
	LD	BC,CIA1_DDRA
	OUT	(C),A		;Port A = input
	LD	BC,CIA1_DDRB
	OUT	(C),A		;Port B = input

	; Set up CIA #1 for TOD clock
	LD	A,0FFH		;Set TOD to 60 Hz mode
	LD	BC,CIA1_CRA
	OUT	(C),A
	XOR	A
	LD	BC,CIA1_TOD10
	OUT	(C),A		;Reset TOD
	LD	BC,CIA1_TODSEC
	OUT	(C),A
	LD	BC,CIA1_TODMIN
	OUT	(C),A
	LD	BC,CIA1_TODHR
	OUT	(C),A

	; Enable TOD interrupt
	LD	A,CIA_IRQ_TOD!CIA_IRQ_NMI
	LD	BC,CIA1_ICR
	OUT	(C),A

	; Set port A direction for keyboard scanning
	LD	A,0FFH		;Port A = output (row select)
	LD	BC,CIA1_DDRA
	OUT	(C),A
	XOR	A		;Port B = input (column read)
	LD	BC,CIA1_DDRB
	OUT	(C),A

;==============================================================================
; Initialize CIA #2 (IEC serial bus)
;==============================================================================
	; Initialize IEC bus (all lines released)
	LD	A,0FFH
	LD	BC,CIA2_DDRA
	OUT	(C),A
	LD	BC,CIA2_DDRB
	OUT	(C),A
	LD	BC,CIA2_PRA
	OUT	(C),A
	LD	BC,CIA2_PRB
	OUT	(C),A

;==============================================================================
; Initialize VDC (8563) for 80x25 text
;==============================================================================
	; Initialize the VDC registers from table
	LD	HL,VDC_INIT_TABLE
	LD	B,(VDC_INIT_END - VDC_INIT_TABLE) / 2
$?VDCINIT
	LD	A,(HL)		;Register number
	INC	HL
	LD	C,(HL)		;Register value
	INC	HL
	PUSH	BC
	PUSH	HL
	CALL	VDC_WRITE
	POP	HL
	POP	BC
	DJNZ	$?VDCINIT

	; Clear VDC video RAM: spaces in the character plane, normal attributes
	LD	HL,0
	LD	BC,VDC_CRTSIZE
	LD	A,' '
	CALL	VDC_FILL
	LD	HL,VDC_ATTR_BASE
	LD	BC,VDC_CRTSIZE
	LD	A,VDC_ATTR_NORMAL
	CALL	VDC_FILL

	; Display pack name and date (8 characters each, date follows the name)
	LD	HL,PAKNAM$
	LD	DE,PACKROW*80+PACKCOL
	LD	BC,8
	CALL	VDC_WRBUF
	LD	HL,PAKNAM$+8
	LD	DE,PACKROW*80+PACKCOL+10
	LD	BC,8
	CALL	VDC_WRBUF

	; Enable display
	VDC_SEL	VDC_ATTR
	LD	A,20H		;Cursor enable
	LD	BC,VDC_DATA
	OUT	(C),A

;==============================================================================
; Initialize MMU for memory banking
;==============================================================================
	; Set up MMU: all RAM from block 0
	XOR	A
	LD	(MMU_RAM0),A	;0000-3FFF = block 0
	LD	(MMU_RAM1),A	;4000-7FFF = block 0
	LD	(MMU_RAM2),A	;8000-BFFF = block 0
	LD	(MMU_RAM3),A	;C000-FFFF = block 0
	LD	A,MMU_CFG_0
	LD	(MMU_LOAD),A

;==============================================================================
; Initialize SID (sound) - silence all voices
;==============================================================================
	XOR	A
	LD	BC,SID_V1_CTRL
	OUT	(C),A		;Voice 1 off
	LD	BC,SID_V2_CTRL
	OUT	(C),A		;Voice 2 off
	LD	BC,SID_V3_CTRL
	OUT	(C),A		;Voice 3 off
	LD	BC,SID_FILT_MODE
	OUT	(C),A		;Volume = 0

;==============================================================================
; Memory Detection
;==============================================================================
	LD	A,(OPREG$)
	LD	B,A
	LD	A,0A7H
	LD	C,@OPREG
	OUT	(C),B		;Bring up regular RAM
	LD	HL,-1
	LD	(HIGH$),HL
	LD	(PHIGH$),HL

	; Check if C128 has 128K (bank 1 available)
	LD	D,(HL)
	LD	(HL),55H
	; Try to access bank 1
	LD	A,MMU_CFG_3
	LD	(MMU_CR),A
	LD	A,1
	LD	(MMU_RAM2),A	;8000-BFFF = block 1
	LD	(MMU_RAM3),A	;C000-FFFF = block 1
	LD	A,MMU_CFG_0
	LD	(MMU_LOAD),A

	LD	E,(HL)
	LD	(HL),0AAH
	; Restore bank 0
	XOR	A
	LD	(MMU_RAM2),A
	LD	(MMU_RAM3),A
	LD	(MMU_LOAD),A

	CP	(HL)		;55H still there?
	LD	(HL),D		;Restore original
	LD	A,0FEH		;BAR$ for 64K
	JR	NZ,$?MEMOK
	; Bank 1 is available - 128K system
	; Restore bank 1
	LD	A,1
	LD	(MMU_RAM2),A
	LD	(MMU_RAM3),A
	LD	(MMU_LOAD),A
	LD	(HL),E		;Restore byte
	XOR	A
	LD	(MMU_RAM2),A
	LD	(MMU_RAM3),A
	LD	(MMU_LOAD),A
	LD	A,0F8H		;BAR$ for 128K

$?MEMOK
	LD	(BAR$),A
	LD	(BUR$),A
	LD	A,(FEMSK$)
	OUT	(0FEH),A

;==============================================================================
; Initialize DCTs for SYSTEM drive
;==============================================================================
	LD	A,(BOOTST$)
	AND	3
	LD	B,A
	LD	HL,DCT$+3
	LD	A,(HL)
	AND	0FCH
	OR	B
	LD	(HL),A
	IN	A,(TRKREG)	;Compatibility reference
	LD	(DCT$+5),A

	LD	DE,KIDCB$
	LD	A,3
	CALL	@CTL
	EI

;==============================================================================
; Get CONFIG/SYS status
;==============================================================================
	LD	HL,ZERO$
	LD	A,(HL)
	LD	(HL),0
	PUSH	AF

;==============================================================================
; Date/Time prompting
;==============================================================================
	LD	A,(DTPMT$)
	OR	A
	LD	HL,DATE$
	LD	C,(HL)
	LD	(HL),0
	INC	HL
	LD	B,(HL)
	LD	(HL),0
	INC	HL
	LD	A,(HL)
	LD	(HL),0
	JP	NZ,TIMIN
	LD	L,CFGFCB$+31&0FFH
	LD	(HL),A		;Month
	DEC	HL
	LD	(HL),B		;Day
	DEC	HL
	LD	(HL),C		;Year
	EX	DE,HL
	DEC	A
	CP	12
	JR	C,DATIN1

DATIN	LD	HL,DATEROW<8!DATECOL
	LD	DE,DATEPR
	LD	BC,8<+8!'0'
	CALL	GETPARM
	JR	NC,DATIN
DATIN1	LD	A,(DE)
	CP	50H		;Past 1980?
	JR	NC,DATIN2
	ADD	A,100
	LD	(DE),A
DATIN2	LD	C,A
	SUB	80
	CP	64H		;Up to 2079
	JR	NC,DATIN
	AND	3
	LD	A,28
	JR	NZ,NOTLEAP
	LD	HL,DATE$+3+1
	SET	7,(HL)
	INC	A
NOTLEAP	LD	HL,MAXDAY$+2
	LD	(HL),A
	INC	DE
	INC	DE
	LD	A,(DE)
	LD	B,A
	DEC	A
	CP	12
	JR	NC,DATIN
	DEC	HL
	ADD	A,L
	LD	L,A
	DEC	DE
	LD	A,(DE)
	DEC	A
	CP	(HL)
	JR	NC,DATIN

	LD	HL,DATE$+2
	INC	A
	LD	(HL),B
	DEC	L
	LD	(HL),A
	DEC	L
	LD	(HL),C

	LD	A,C
	PUSH	AF
	AND	3
	LD	HL,MAXDAY$+2
	LD	(HL),28
	JR	NZ,$+3
	INC	(HL)
	LD	A,(DATE$+2)
	LD	B,A
	LD	A,(DATE$+1)

	LD	L,A
	LD	H,0
	LD	DE,MAXDAY$
DAYLP	LD	A,(DE)
	ADD	A,L
	LD	L,A
	ADC	A,H
	SUB	L
	LD	H,A
	INC	DE
	DJNZ	DAYLP
	EX	DE,HL
	LD	HL,DATE$+3
	LD	(HL),E
	INC	HL
	LD	A,D
	OR	(HL)
	LD	(HL),A
	EX	DE,HL
	POP	AF
	SUB	80
	LD	E,A
	ADD	A,3
	RRCA
	RRCA
	AND	3FH
	ADD	A,E
	LD	E,A
	LD	D,0
	ADD	HL,DE
	INC	HL
	LD	A,7
	CALL	@DIV16
	INC	A
	LD	B,A
	RLCA
	LD	C,A
	LD	HL,DATE$+3+1
	LD	A,(HL)
	AND	0F1H
	OR	C
	LD	(HL),A
	PUSH	BC
	LD	HL,DATEROW<8!DATECOL
	LD	B,3
	CALL	@VDCTL
	POP	BC
	LD	HL,DAYTBL$
	CALL	DSPMDY
	LD	A,','
	CALL	@DSP
	LD	A,' '
	CALL	@DSP
	LD	A,(DATE$+2)
	LD	B,A
	LD	L,MONTBL$&0FFH
	CALL	DSPMON
	LD	A,' '
	CALL	@DSP
	LD	A,(DATE$+1)
	DEC	B
DIV10	INC	B
	SUB	10
	JR	NC,DIV10
	PUSH	AF
	LD	A,B
	ADD	A,'0'
	CP	'0'
	CALL	NZ,@DSP
	POP	AF
	ADD	A,'0'+10
	CALL	@DSP
	LD	A,(DATE$)
	LD	HL,1900
	ADD	A,L
	LD	L,A
	ADC	A,H
	SUB	L
	LD	H,A
	LD	DE,PARTYR+1
	CALL	@HEXDEC
	LD	HL,PARTYR
	CALL	@DSPLY

TIMIN	LD	A,(TMPMT$)
	OR	A
	JR	NZ,M1FEA
TIMIN0	LD	B,3
	LD	HL,00FFH
M1FB8	LD	(HL),0
	DEC	HL
	DJNZ	M1FB8
	LD	A,0FFH
	LD	(M20EE+1),A
	LD	HL,TIMEROW<8!TIMECOL
	LD	DE,TIMEPR
	LD	BC,8<+8!'0'
	CALL	GETPARM
	JR	NC,TIMIN0
	LD	HL,CFGFCB$+31
	LD	A,23
	CP	(HL)
	JR	C,TIMIN0
	DEC	HL
	LD	A,59
	CP	(HL)
	JR	C,TIMIN0
	DEC	HL
	CP	(HL)
	JR	C,TIMIN0
	LD	DE,TIME$
	LD	BC,3
	LDIR

M1FEA	LD	B,80H
	CALL	@PAUSE

;==============================================================================
; Check for AUTO command or CONFIG/SYS
;==============================================================================
SELDCT	LD	HL,INBUF$
	LD	A,(HL)
	CP	'*'
	JR	NZ,CKDCR
	INC	HL
	LD	A,0E6H
	LD	(STUB1+1),A
	JR	AUTO?

CKDCR	; On C128, check for special boot keys via CIA
	; (no direct keyboard memory mapping)
	CALL	ENADIS_DO_RAM
	; Read keyboard row for 'D' key test
	LD	A,0EFH		;Row 4 (PA4=0)
	LD	BC,CIA1_PRA
	OUT	(C),A
	NOP
	LD	BC,CIA1_PRB
	IN	A,(C)
	PUSH	HL
	LD	HL,@ABORT
	EX	(SP),HL
	JP	NZ,@DEBUG
	POP	DE
	CPL
	AND	1
	JR	Z,NOAUT1

AUTO?	LD	A,(HL)
	CP	CR
NOAUT1	POP	DE
	LD	A,D
	LD	DE,@EXIT
	LD	BC,0
	JR	Z,NOAUT
	PUSH	HL
	LD	HL,CURSET
	INC	(HL)
	POP	HL
	LD	DE,@CMNDI
	PUSH	DE
	LD	B,H
	LD	C,L
	LD	DE,@DSPLY
NOAUT	PUSH	DE
	PUSH	BC
	LD	HL,STUB
	LD	DE,MOD3BUF+80
	LD	BC,STUBLEN
	PUSH	DE
	LDIR
	; On C128, check for CONFIG/SYS
	; We use a simpler method: just try to load it
	XOR	A
	OR	A
	RET	NZ
	LD	HL,SYSGROW<8
	LD	B,3
	CALL	@VDCTL
	LD	HL,CONFIG$
	CALL	@DSPLY
	LD	DE,CFGFCB$
	JP	@LOAD

CONFIG$	DB	'** SYSGEN **',03

;==============================================================================
; Final initialization code (STUB moved to high memory)
;==============================================================================
STUB	LD	HL,SFLAG$
STUB1	RES	4,(HL)
	JR	NZ,NOTSG
	LD	HL,MODOUT$
	LD	A,(HL)
	OUT	(0ECH),A	;C128: no-op or bus config
	EXX
	LDIR
	CALL	@ICNFG
NOTSG
	LD	C,7
SETCYL0	CALL	@GTDCT
	BIT	3,(IY+3)
	JR	NZ,NOFF
	LD	(IY+5),0FFH
	LD	A,(RSTOR$)
	OR	A
	CALL	Z,@RSTOR
NOFF	DEC	C
	JR	NZ,SETCYL0
	LD	HL,DINIROW<8
CURSET	EQU	$-1
	LD	B,3
	CALL	@VDCTL
	; C128 model detection - always model 128 (value TBD)
	LD	A,128
	LD	(TFLAG$),A
	LD	HL,@RST38
	LD	(HL),0C3H
	POP	HL
	RET

	DC	12,0
STUBEND	EQU	$
STUBLEN	EQU	STUBEND-STUB

;==============================================================================
; Date/Time parsing routines
;==============================================================================
GETPARM	PUSH	BC
	PUSH	DE
	LD	B,3
	CALL	@VDCTL
	POP	HL
	CALL	@DSPLY
	LD	HL,OVERLAY
	POP	BC
	PUSH	BC
	CALL	@KEYIN
	XOR	A
	OR	B
	POP	BC
	JR	NZ,M20F4
M20EE	LD	A,0
	OR	A
	RET	Z
M20F2	SCF
	RET

M20F4	PUSH	BC
	LD	B,40H
	CALL	@PAUSE
	POP	BC

PARSDAT	LD	DE,CFGFCB$+31
	LD	B,3
PRSD1	PUSH	DE
	CALL	PRSD3
	JR	NC,PRSD2
	LD	E,A
	RLCA
	RLCA
	ADD	A,E
	RLCA
	LD	E,A
	CALL	PRSD3
	JR	NC,PRSD2
	ADD	A,E
	LD	E,A
	SCF
	LD	A,E
PRSD2	POP	DE
	RET	NC
	LD	(DE),A
	DEC	B
	SCF
	RET	Z
	DEC	DE
	LD	A,(HL)
	INC	HL
	CP	':'
	JR	Z,PRSD1
	CP	C
	JR	NC,PRSD4
	CP	0DH
	JR	NZ,PRSD1
	LD	A,B
	DEC	A
	JR	NZ,PRSD1
	LD	A,(M20EE+1)
	OR	A
	JR	Z,PRSD1
	SCF
	RET

PRSD3	LD	A,(HL)
	INC	HL
	SUB	30H
PRSD4	CP	10
	RET

;==============================================================================
; Display routines
;==============================================================================
DSPMDY	PUSH	HL
	LD	HL,SPACE4$
	CALL	@DSPLY
	POP	HL
DSPMON	DEC	B
	LD	A,L
	ADD	A,B
	ADD	A,B
	ADD	A,B
	LD	L,A
	LD	B,3
DSPM1	LD	A,(HL)
	INC	HL
	CALL	@DSP
	DJNZ	DSPM1
	RET

PARTYR	DB	', 198 ',30,3

DATEPR	DB	30,'Date MM/DD/YY ? ',3
TIMEPR	DB	30,'Time HH:MM:SS ? ',3
SPACE4$	DB	'   ',3,3

M2185	DC	21,0
M2XXX	DC	32,0

	END
