;Cambria Morgan & Ashton Tolman
;Fall 2026
;RCET3373
;MIDI Bass Fret Slave (polyphonic: notes held until their own note-off)
;Linker code :  -Wl,-PresetVec=0h,-PintVec=4h
 ; PIC16F1788 - I2C MIDI -> bass fret solenoids
    PROCESSOR 16F1788
#include <xc.inc>

    CONFIG FOSC = INTOSC, WDTE = OFF, PWRTE = ON, MCLRE = ON
    CONFIG CP = OFF, CPD = OFF, BOREN = ON, CLKOUTEN = ON
    CONFIG IESO = OFF, FCMEN = ON
    CONFIG WRT = OFF, VCAPEN = OFF, PLLEN = OFF, STVREN = ON
    CONFIG BORV = LO, LPBOR = OFF, LVP = OFF

;*****************************************************************
; USER CONSTANTS
;*****************************************************************
SLAVE_ADDR  EQU 0x10        ; 7-bit address (master sends 0x20 = 0x10 << 1 | W)
ADDR_MASK   EQU 0x7F        ; 7-bit mask, 1 = must match, 0x00 = ACK every address
PULSE_MS    EQU 10          ; DelayMs unit count (1..255), ~1 ms per count
IDLE_LEVEL  EQU 0xFF        ; outputs idle HIGH, pulse = LOW

NUM_NOTES   EQU 28          ; E1..G3
NUM_FRETS   EQU 13          ; 0 (open) .. 12
ACTIVE_BASE EQU 0xA0        ; bank 1: ActiveFret[NUM_NOTES]  (0xFF = not held)
COUNT_BASE  EQU 0xC0        ; bank 1: FretCount[NUM_FRETS]   (notes using each fret)

;*****************************************************************
; VARIABLES - common RAM 0x70-0x7F (full)
;*****************************************************************
RxByte       EQU 0x70
RxCount      EQU 0x71       ; index of next byte in the 3-byte packet (0..2)
DeviceStatus EQU 0x72       ; b0 = SSPOV, b1 = WCOL
MatchedAddr  EQU 0x73
PlayFlag     EQU 0x74       ; b0 = note-on waiting, b1 = note-off waiting
StatusByte   EQU 0x75
NoteByte     EQU 0x76
VelByte      EQU 0x77
MsCount      EQU 0x78
DelayOuter   EQU 0x79
DelayCount   EQU 0x7A
LookupIndex  EQU 0x7B       ; also used as scratch
LookupE      EQU 0x7C       ; fret on E string (0xFF = unplayable)
LookupA      EQU 0x7D
LookupD      EQU 0x7E
LookupG      EQU 0x7F

; VARIABLES - bank 0 (BANKSEL before use)
PrevVal      EQU 0x20       ; fret chosen for the previous note
BestVal      EQU 0x21       ; fret chosen for the current note
MinDiff      EQU 0x22
TempVal      EQU 0x23
FretNum      EQU 0x24       ; fret being locked/released

;*****************************************************************
; MACROS
;*****************************************************************
; One row of the note table: fret on E, A, D, G (0xFF = not playable)
ROW MACRO e, a, d, g
    RETLW   e
    RETLW   a
    RETLW   d
    RETLW   g
    ENDM

; Pulse a solenoid output LOW then release it
FRET_PULSE MACRO reg, pin
    BANKSEL reg
    BCF     reg, pin        ; pulse LOW
    CALL    DelayMs
    CALL    DelayMs
    BSF     reg, pin        ; back HIGH so the solenoid never holds
    ENDM

;*****************************************************************
; VECTORS
;*****************************************************************
PSECT resetVect,class=CODE,delta=2
ResetVector:
    GOTO    SETUP

PSECT isrVect,class=CODE,delta=2
InterruptVector:
    RETFIE                  ; interrupts unused, everything is polled

PSECT code,class=CODE,delta=2

;*****************************************************************
; SETUP
;*****************************************************************
SETUP:
    BANKSEL OSCCON
    MOVLW   0x7A            ; 16 MHz HFINTOSC
    MOVWF   OSCCON

    BANKSEL INTCON
    CLRF    INTCON
    BANKSEL PIE1
    CLRF    PIE1
    BANKSEL PIE2
    CLRF    PIE2
    BANKSEL CCP1CON
    CLRF    CCP1CON
    BANKSEL CCP2CON
    CLRF    CCP2CON
    BANKSEL T1CON
    CLRF    T1CON
    BANKSEL T2CON
    CLRF    T2CON

;*** PORTA: all outputs, idle level
    BANKSEL LATA
    MOVLW   IDLE_LEVEL
    MOVWF   LATA
    BANKSEL ANSELA
    CLRF    ANSELA
    BANKSEL TRISA
    CLRF    TRISA

;*** PORTB: all outputs, idle level
    BANKSEL LATB
    MOVLW   IDLE_LEVEL
    MOVWF   LATB
    BANKSEL ANSELB
    CLRF    ANSELB
    BANKSEL WPUB
    CLRF    WPUB
    BANKSEL TRISB
    CLRF    TRISB

;*** PORTC: RC1 = Powered LED, RC2 = Status LED, RC3/RC4 = I2C
    BANKSEL LATC
    MOVLW   ((IDLE_LEVEL & 0xE1) | 0x02)
    MOVWF   LATC
    BANKSEL ANSELC
    CLRF    ANSELC
    BANKSEL TRISC
    MOVLW   0x18
    MOVWF   TRISC

;*** MSSP1: 7-bit I2C slave
    BANKSEL SSP1CON1
    CLRF    SSP1CON1
    BANKSEL SSP1STAT
    MOVLW   0x80            ; SMP = 1 (100 kHz)
    MOVWF   SSP1STAT
    BANKSEL SSP1ADD
    MOVLW   ((SLAVE_ADDR << 1) & 0xFF)
    MOVWF   SSP1ADD
    MOVLW   (((ADDR_MASK << 1) | 0x01) & 0xFF)
    MOVWF   SSP1MSK
    CLRF    SSP1CON2
    BSF     SSP1CON2,0      ; SEN: clock stretching
    CLRF    SSP1CON3
    BSF     SSP1CON3,4      ; BOEN
    BSF     SSP1CON3,1      ; AHEN
    BSF     SSP1CON3,0      ; DHEN
    MOVLW   0x36            ; SSPEN, CKP, SSPM = 0110 (7-bit slave)
    MOVWF   SSP1CON1

;*** Variables
    CLRF    RxByte
    CLRF    RxCount
    CLRF    DeviceStatus
    CLRF    PlayFlag
    CLRF    StatusByte
    CLRF    NoteByte
    CLRF    VelByte
    BANKSEL PrevVal
    CLRF    PrevVal         ; start on open string

;*** ActiveFret[0..27] = 0xFF (no note held); bank 1 RAM is undefined at power-up
    MOVLW   ACTIVE_BASE
    MOVWF   FSR0L
    CLRF    FSR0H
    MOVLW   NUM_NOTES
    MOVWF   LookupIndex     ; loop counter
InitActive:
    MOVLW   0xFF
    MOVWF   INDF0
    INCF    FSR0L,F
    DECFSZ  LookupIndex,F
    GOTO    InitActive

;*** FretCount[0..12] = 0
    MOVLW   COUNT_BASE
    MOVWF   FSR0L
    MOVLW   NUM_FRETS
    MOVWF   LookupIndex
InitCount:
    CLRF    INDF0
    INCF    FSR0L,F
    DECFSZ  LookupIndex,F
    GOTO    InitCount

    BANKSEL PIR1
    BCF     PIR1,3          ; clear SSP1IF

;*****************************************************************
; MAIN LOOP - nothing blocks, so any number of notes can be held
;*****************************************************************
Main:
    BANKSEL PIR1
    BTFSC   PIR1,3          ; SSP1IF
    CALL    ServiceI2C
    BTFSC   PlayFlag,0      ; note-on waiting?
    CALL    PlayNote
    BTFSC   PlayFlag,1      ; note-off waiting?
    CALL    ReleaseNote
    GOTO    Main

;*****************************************************************
; I2C
;*****************************************************************
ServiceI2C:
    BANKSEL SSP1CON1
    BTFSC   SSP1CON1,6      ; SSPOV
    BSF     DeviceStatus,0
    BTFSC   SSP1CON1,7      ; WCOL
    BSF     DeviceStatus,1
    BCF     SSP1CON1,6
    BCF     SSP1CON1,7

    BANKSEL SSP1STAT
    BTFSS   SSP1STAT,5      ; D/A = 0 -> address byte
    GOTO    AddressEvent
    BTFSS   SSP1STAT,0      ; BF = 0 -> nothing to read
    GOTO    SlaveFinish

    ; data byte from master
    BANKSEL SSP1BUF
    MOVF    SSP1BUF,W       ; read clears BF
    MOVWF   RxByte
    CALL    MIDIReceiveData ; CALL, so we always come back to SlaveFinish
    GOTO    SlaveFinish

AddressEvent:
    BANKSEL SSP1BUF
    MOVF    SSP1BUF,W       ; read address (clears BF)
    MOVWF   MatchedAddr
    CLRF    RxCount         ; new transaction -> new packet
    BANKSEL LATC
    MOVLW   0x04
    XORWF   LATC,F          ; toggle Status LED (RC2) on every address match
    GOTO    SlaveFinish

SlaveFinish:
    BANKSEL PIR1
    BCF     PIR1,3          ; clear SSP1IF
    BANKSEL SSP1CON2
    BCF     SSP1CON2,5      ; ACKDT = 0 -> ACK
    BANKSEL SSP1CON1
    BSF     SSP1CON1,4      ; CKP = 1, release SCL
    RETURN

;*****************************************************************
; MIDI PACKET PARSER (status, note, velocity)
;*****************************************************************
MIDIReceiveData:
    BTFSC   RxByte,7        ; a status byte always restarts the packet
    CLRF    RxCount

    MOVF    RxCount,F
    BTFSC   STATUS,2
    GOTO    GotStatus       ; count = 0
    DECF    RxCount,W
    BTFSC   STATUS,2
    GOTO    GotNote         ; count = 1

GotVelocity:                ; count = 2 -> packet complete
    MOVF    RxByte,W
    MOVWF   VelByte
    CLRF    RxCount

    MOVF    StatusByte,W
    ANDLW   0xF0            ; ignore channel nibble
    XORLW   0x80
    BTFSC   STATUS,2
    GOTO    GotNoteOff      ; 0x80 note-off
    XORLW   0x10            ; (x ^ 0x80) ^ 0x10 = x ^ 0x90
    BTFSS   STATUS,2
    RETURN                  ; neither note-on nor note-off -> ignore
    MOVF    VelByte,F
    BTFSC   STATUS,2
    GOTO    GotNoteOff      ; note-on with velocity 0 = note-off
    BSF     PlayFlag,0      ; valid note-on
    RETURN

GotNoteOff:
    BSF     PlayFlag,1
    RETURN

GotStatus:
    MOVF    RxByte,W
    MOVWF   StatusByte
    INCF    RxCount,F
    RETURN

GotNote:
    MOVF    RxByte,W
    MOVWF   NoteByte
    INCF    RxCount,F
    RETURN

;*****************************************************************
; NOTE ON: choose fret, remember it for this note, lock the solenoid
;*****************************************************************
PlayNote:
    BCF     PlayFlag,0

    MOVF    NoteByte,W
    CALL    TableNote       ; W = row 0..27, or 0xFF if out of range
    MOVWF   LookupIndex
    INCF    LookupIndex,W   ; Z set if it was 0xFF
    BTFSC   STATUS,2
    RETURN                  ; note outside E1..G3 -> ignore

    ; FSR0 -> ActiveFret[row]
    MOVLW   ACTIVE_BASE
    ADDWF   LookupIndex,W
    MOVWF   FSR0L
    CLRF    FSR0H
    INCF    INDF0,W         ; Z set if entry is 0xFF (not held)
    BTFSS   STATUS,2
    RETURN                  ; this note is already held -> ignore retrigger

    MOVF    LookupIndex,W
    CALL    GetRowValues    ; fills LookupE/A/D/G (FSR0 untouched)
    CALL    FretDetermination
    BANKSEL BestVal
    MOVF    BestVal,W
    MOVWF   PrevVal         ; remember for the next note
    MOVWF   INDF0           ; ActiveFret[row] = fret (W still = BestVal)
    GOTO    LockFret        ; W = fret; returns to Main

;*****************************************************************
; NOTE OFF: find the fret this note used, release it
;*****************************************************************
ReleaseNote:
    BCF     PlayFlag,1

    MOVF    NoteByte,W
    CALL    TableNote
    MOVWF   LookupIndex
    INCF    LookupIndex,W
    BTFSC   STATUS,2
    RETURN                  ; out of range -> ignore

    MOVLW   ACTIVE_BASE
    ADDWF   LookupIndex,W
    MOVWF   FSR0L
    CLRF    FSR0H
    INCF    INDF0,W
    BTFSC   STATUS,2
    RETURN                  ; this note was never held -> ignore

    MOVF    INDF0,W         ; fret this note was using
    MOVWF   LookupIndex     ; park it (LookupIndex is free now)
    MOVLW   0xFF
    MOVWF   INDF0           ; mark note as not held
    MOVF    LookupIndex,W
    GOTO    UnlockFret      ; W = fret; returns to Main

;*****************************************************************
; FRET REFERENCE COUNTING
; Two held notes can land on the same fret. The solenoid is pulsed
; (toggled) only when the first note takes it and when the last
; note lets go, so one note-off never frees a fret another note
; still needs.
;*****************************************************************
; In: W = fret 0..12
LockFret:
    BANKSEL FretNum
    MOVWF   FretNum
    MOVF    FretNum,F
    BTFSC   STATUS,2
    RETURN                  ; open string: no solenoid
    MOVLW   COUNT_BASE
    ADDWF   FretNum,W
    MOVWF   FSR0L
    CLRF    FSR0H
    INCF    INDF0,F         ; count++
    DECF    INDF0,W         ; Z if count was 0 -> first note on this fret
    BTFSS   STATUS,2
    RETURN                  ; already locked by another note
    MOVF    FretNum,W
    GOTO    FretPulse

; In: W = fret 0..12
UnlockFret:
    BANKSEL FretNum
    MOVWF   FretNum
    MOVF    FretNum,F
    BTFSC   STATUS,2
    RETURN                  ; open string
    MOVLW   COUNT_BASE
    ADDWF   FretNum,W
    MOVWF   FSR0L
    CLRF    FSR0H
    MOVF    INDF0,F
    BTFSC   STATUS,2
    RETURN                  ; count already 0 (shouldn't happen)
    DECFSZ  INDF0,F         ; count--, skip next if it reached 0
    RETURN                  ; another note still holds this fret
    MOVF    FretNum,W
    GOTO    FretPulse

;*****************************************************************
; NOTE TABLE
;*****************************************************************
TableNote:
    ADDLW   (-0x1C) & 0xFF  ; W = note - 0x1C
    BTFSS   STATUS,0        ; carry clear -> below E1
    RETLW   0xFF

    SUBLW   27              ; W = 27 - W
    BTFSS   STATUS,0        ; carry clear -> above G3
    RETLW   0xFF

    SUBLW   27              ; 27 - (27 - W) = W again
    RETURN

NoteLookupTable:
    BRW
    ;   E     A     D     G
    ROW 0x00, 0xFF, 0xFF, 0xFF  ; 0x1C E1
    ROW 0x01, 0xFF, 0xFF, 0xFF  ; 0x1D F1
    ROW 0x02, 0xFF, 0xFF, 0xFF  ; 0x1E Gb1
    ROW 0x03, 0xFF, 0xFF, 0xFF  ; 0x1F G1
    ROW 0x04, 0xFF, 0xFF, 0xFF  ; 0x20 Ab1
    ROW 0x05, 0x00, 0xFF, 0xFF  ; 0x21 A1
    ROW 0x06, 0x01, 0xFF, 0xFF  ; 0x22 Bb1
    ROW 0x07, 0x02, 0xFF, 0xFF  ; 0x23 B1
    ROW 0x08, 0x03, 0xFF, 0xFF  ; 0x24 C2
    ROW 0x09, 0x04, 0xFF, 0xFF  ; 0x25 Db2
    ROW 0x0A, 0x05, 0x00, 0xFF  ; 0x26 D2
    ROW 0x0B, 0x06, 0x01, 0xFF  ; 0x27 Eb2
    ROW 0x0C, 0x07, 0x02, 0xFF  ; 0x28 E2
    ROW 0xFF, 0x08, 0x03, 0xFF  ; 0x29 F2
    ROW 0xFF, 0x09, 0x04, 0xFF  ; 0x2A Gb2
    ROW 0xFF, 0x0A, 0x05, 0x00  ; 0x2B G2
    ROW 0xFF, 0x0B, 0x06, 0x01  ; 0x2C Ab2
    ROW 0xFF, 0x0C, 0x07, 0x02  ; 0x2D A2
    ROW 0xFF, 0xFF, 0x08, 0x03  ; 0x2E Bb2
    ROW 0xFF, 0xFF, 0x09, 0x04  ; 0x2F B2
    ROW 0xFF, 0xFF, 0x0A, 0x05  ; 0x30 C3
    ROW 0xFF, 0xFF, 0x0B, 0x06  ; 0x31 Db3
    ROW 0xFF, 0xFF, 0x0C, 0x07  ; 0x32 D3
    ROW 0xFF, 0xFF, 0xFF, 0x08  ; 0x33 Eb3
    ROW 0xFF, 0xFF, 0xFF, 0x09  ; 0x34 E3
    ROW 0xFF, 0xFF, 0xFF, 0x0A  ; 0x35 F3
    ROW 0xFF, 0xFF, 0xFF, 0x0B  ; 0x36 Gb3
    ROW 0xFF, 0xFF, 0xFF, 0x0C  ; 0x37 G3

GetRowValues:
    MOVWF   LookupIndex
    LSLF    LookupIndex,F   ; * 2
    LSLF    LookupIndex,F   ; * 4 (4 bytes per row)

    MOVF    LookupIndex,W   ; E string (+0)
    CALL    NoteLookupTable
    MOVWF   LookupE

    INCF    LookupIndex,F   ; A string (+1)
    MOVF    LookupIndex,W
    CALL    NoteLookupTable
    MOVWF   LookupA

    INCF    LookupIndex,F   ; D string (+2)
    MOVF    LookupIndex,W
    CALL    NoteLookupTable
    MOVWF   LookupD

    INCF    LookupIndex,F   ; G string (+3)
    MOVF    LookupIndex,W
    CALL    NoteLookupTable
    MOVWF   LookupG
    RETURN

;*****************************************************************
; FRET CHOICE: pick the string whose fret is closest to the last one
;*****************************************************************
FretDetermination:
    BANKSEL BestVal
    MOVF    LookupE,W
    MOVWF   BestVal         ; assume E string is best initially
    CALL    CalcAbsDiff     ; W = |E - PrevVal|
    MOVWF   MinDiff

    MOVF    LookupA,W
    CALL    CheckCandidate
    MOVF    LookupD,W
    CALL    CheckCandidate
    MOVF    LookupG,W
    CALL    CheckCandidate
    RETURN                  ; BestVal = closest fret

; CheckCandidate: tests candidate in W against MinDiff
CheckCandidate:
    MOVWF   TempVal
    CALL    CalcAbsDiff     ; W = |TempVal - PrevVal|
    SUBWF   MinDiff,W       ; W = MinDiff - NewDiff
    BTFSS   STATUS,0        ; carry clear -> NewDiff > MinDiff
    RETURN                  ; keep current BestVal

    MOVF    TempVal,W       ; NewDiff <= MinDiff -> update
    MOVWF   BestVal
    CALL    CalcAbsDiff
    MOVWF   MinDiff
    RETURN

; CalcAbsDiff: In W = candidate, Out W = |candidate - PrevVal|
CalcAbsDiff:
    SUBWF   PrevVal,W       ; W = PrevVal - candidate
    BTFSS   STATUS,0        ; carry clear -> candidate > PrevVal
    SUBLW   0x00            ; negate
    RETURN

;*****************************************************************
; FRET PULSE - In: W = fret 0..12. One pulse = lock OR release.
;*****************************************************************
FretPulse:
    BRW
    RETURN                  ; 0 = open string
    GOTO    Pulse1
    GOTO    Pulse2
    GOTO    Pulse3
    GOTO    Pulse4
    GOTO    Pulse5
    GOTO    Pulse6
    GOTO    Pulse7
    GOTO    Pulse8
    GOTO    Pulse9
    GOTO    Pulse10
    GOTO    Pulse11
    GOTO    Pulse12

Pulse1:
    FRET_PULSE LATB,0
    RETURN
Pulse2:
    FRET_PULSE LATC,7
    RETURN
Pulse3:
    FRET_PULSE LATC,6
    RETURN
Pulse4:
    FRET_PULSE LATC,5
    RETURN
Pulse5:
    FRET_PULSE LATB,4
    RETURN
Pulse6:
    FRET_PULSE LATB,3
    RETURN
Pulse7:
    FRET_PULSE LATB,2
    RETURN
Pulse8:
    FRET_PULSE LATB,1
    RETURN
Pulse9:
    FRET_PULSE LATA,3
    RETURN
Pulse10:
    FRET_PULSE LATA,2
    RETURN
Pulse11:
    FRET_PULSE LATA,1
    RETURN
Pulse12:
    FRET_PULSE LATA,0
    RETURN

;*****************************************************************
; DELAY - ~1 ms per MsCount at 16 MHz (Tcy = 250 ns), approximate
;*****************************************************************
DelayMs:
    MOVLW   PULSE_MS
    MOVWF   MsCount
DelayMsLoop:
    MOVLW   5
    MOVWF   DelayOuter
Delay1:
    CLRF    DelayCount
Delay2:
    DECFSZ  DelayCount,F
    GOTO    Delay2
    DECFSZ  DelayOuter,F
    GOTO    Delay1
    DECFSZ  MsCount,F
    GOTO    DelayMsLoop
    RETURN

    END