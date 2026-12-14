;Cambria Morgan & Ashton Tolman
;Fall 2026
;RCET3373
;MIDI Bass Master Universal 
;ADD GIT LINK 
;Linker code :  -Wl,-PresetVec=0h,-PintVec=4h

 

    PROCESSOR 16F1788
    #include <xc.inc>

; CONFIGURATION BITS
    CONFIG FOSC = INTOSC, WDTE = OFF, PWRTE = OFF, MCLRE = ON
    CONFIG CP = OFF, CPD = OFF, BOREN = OFF, CLKOUTEN = ON
    CONFIG IESO = OFF, FCMEN = ON
    CONFIG WRT = OFF, VCAPEN = OFF, PLLEN = ON, STVREN = ON
    CONFIG BORV = LO, LPBOR = OFF, LVP = OFF

;***************************************************************************
; Define Constants & GPR Addresses
;***************************************************************************
    MIDIChannel     EQU 0x70	;channel byte 
    rx_byte         EQU 0x71	;get state of recieved 
    rx_state        EQU 0x72	;is it C0 90 80 
    rx_command      EQU 0x73	;0=none 1=
    LastStatus      EQU 0x74    ;last note on/off status for running status (0 = none)
    RunFlag         EQU 0x75    ;b0 = note byte already received via running status
		    
    tx_data0        EQU 0x77
    tx_data1        EQU 0x78
    tx_data2        EQU 0x79
    tx_data3        EQU 0x7A
    tx_data4        EQU 0x7B
    tx_data5        EQU 0x7C

    W_TEMP          EQU 0x7D
    STATUS_TEMP     EQU 0x7E

    tx_length       EQU 0x28
    tx_count        EQU 0x29
    ADDRESS     equ 0x30
    I2CBYTE     equ 0x31
    I2CBYTE2    equ 0x32
    FLAG        equ 0x33

    BUFFER      equ 0x37
    TEMP        equ 0x38
    MIDIADD     equ 0x39
 
; Reset Vector at 0000h. Execution starts here after reset.
PSECT resetVect,class=CODE,delta=2
ResetVector:
    GOTO Setup

; Interrupt Vector at 0004h. Execution starts here after an interrupt.
PSECT isrVect,class=CODE,delta=2
InterruptVector:
    GOTO ISRHandler

; Main code section starts at 0008h. User code goes here.
PSECT code,class=CODE,delta=2

Setup:
;BANKSEL OSCSTAT
;BTFSC   OSCSTAT, 6      ; PLLR (bit 6) - WAIT FOR PLL TO BE UP AND RUNNING
;GOTO    $-1

BANKSEL OSCCON
MOVLW   0x70            ; 8 MHz HFINTOSC
MOVWF   OSCCON
BSF     OSCCON, 7       ; SPLLEN = 1 (Enable 4x PLL -> 32 MHz)

BANKSEL OSCSTAT
BTFSS   OSCSTAT, 0      ; Wait for HFIOFR (8 MHz ready)
GOTO    $-1
BTFSS   OSCSTAT, 6      ; Wait for PLLR (32 MHz PLL locked)
GOTO    $-1  

;*** SET OPTION_REG: ****
    BANKSEL OPTION_REG
    MOVLW   0xF4            ; INITIALIZE SET OF RBPU INTEDG T0SE
    MOVWF   OPTION_REG

;*** SET INTCON REG: ****
    BANKSEL INTCON
    MOVLW   0x00
    MOVWF   INTCON          ; INIT PEIE

;*** SET PIE1 REG: *****
    BANKSEL PIE1
    MOVLW   0x00            ; INIT PIE1 CLEAR
    MOVWF   PIE1

;***** SET PIE2 REG: *****
    BANKSEL PIE2
    MOVLW   0x00            ; INIT OSFIE CLEAR OTHERS
    MOVWF   PIE2

;*** SET CCP1CON REG: **
    BANKSEL CCP1CON
    MOVLW   0x00            ; DISABLE PWM & CCP
    MOVWF   CCP1CON
    BANKSEL CCP2CON
    CLRF    CCP2CON
    BANKSEL CM2CON1
    MOVLW   0x00
    MOVWF   CM2CON1

;*** TIMER 1 SETUP *****
    BANKSEL T1CON
    MOVLW   0x00
    MOVWF   T1CON           ; DISABLE TIMER 1

;*** TIMER 2 SETUP *****
    BANKSEL T2CON
    CLRF    T2CON           ; DISABLE TIMER 2, 1:1 POST SCALE, PRESCALER 1
    MOVLW   0x00            ; SET PR2 FOR FULL COUNT
    BANKSEL PR2
    MOVWF   PR2             ; PR2 SETS OUTPUT OF PWM HIGH WHEN = TMR2

;*** PORT A SETUP ****
    BANKSEL ADCON1
    BCF     ADCON1, 7
    BSF     ADCON1, 5
    BSF     ADCON1, 4
    BANKSEL PORTA
    CLRF    PORTA           ; CLEAR PORTA
    BANKSEL ANSELA
    MOVLW   0x00
    MOVWF   ANSELA
    BANKSEL TRISA
    MOVLW   0xFF            ; SET PORT A INPUT
    MOVWF   TRISA
    BANKSEL IOCAP
    CLRF    IOCAP           ; DISABLE ALL IOC FOR PORTA
    BANKSEL IOCAN
    CLRF    IOCAN
    BANKSEL INLVLA
    CLRF    INLVLA
    BANKSEL SLRCONA
    CLRF    SLRCONA

;*** PORT B SETUP **** PORT B RB0 IS USED AS EDGE TRIGGERED INPUT
    BANKSEL PORTB
    CLRF    PORTB           ; CLEAR PORTB
    BANKSEL TRISB
    MOVLW   0xFF            ; SET PORT B AS INPUT
    MOVWF   TRISB
    BANKSEL ANSELB
    MOVLW   0x00            ; DISABLE ADC INPUTS BANK B
    MOVWF   ANSELB
    BANKSEL WPUB            ; DISABLE ALL WEAK PULL UPS PORT B
    MOVLW   0x00
    MOVWF   WPUB
    BANKSEL ODCONB
    CLRF    ODCONB          ; DISABLE OPEN DRAIN DRIVE
    BANKSEL SLRCONB
    CLRF    SLRCONB         ; DISABLE SLEW RATE LIMITS
    BANKSEL IOCBP
    MOVLW   0x0F            ; IOC FOR LOWER NIBBLE
    MOVWF   IOCBP           ; ENABLE POSITIVE EDGE TRIGGERED IOC
    BANKSEL IOCBN
    CLRF    IOCBN           ; DISABLE NEGATIVE EDGE TRIGGER
    BANKSEL IOCBF
    CLRF    IOCBF           ; CLEAR FLAG REGISTER

;*** PORT C SETUP ****
    BANKSEL PORTC
    CLRF    PORTC           ; CLEAR PORTC
    BANKSEL ANSELC
    MOVLW   0x00
    MOVWF   ANSELC
    BANKSEL TRISC
    MOVLW   0xFE            ; SET RC0 AS OUTPUT, REST OF PORT C AS INPUT
    MOVWF   TRISC
    BANKSEL IOCCP           ; CLEAR PORTC IOC
    CLRF    IOCCP
    BANKSEL IOCCN
    CLRF    IOCCN

;*** PORT E SETUP ****
    BANKSEL IOCEP
    CLRF    IOCEP
    BANKSEL IOCEN
    CLRF    IOCEN           ; FIXED TYPO (WAS CLRF IOCEP)

; EUART SETUP HERE
    BANKSEL BAUD1CON
    CLRF    BAUD1CON        ; CLEAR BAUD RATE CTL FOR 8-BIT ASYNC
    BANKSEL SP1BRGL
    CLRF    SP1BRGL
    MOVLW   0x0F            ; SET BAUD FOR ASYNC 31.25K
    MOVWF   SP1BRGL
    BANKSEL SP1BRGH         ; FIXED REGISTER NAME (WAS SPBRGH)
    CLRF    SP1BRGH
    BANKSEL TX1STA
    CLRF    TX1STA          ; CLEAR TRANSMIT REGISTER
    BSF TX1STA, 5
    BANKSEL RC1REG
    CLRF    RC1REG
    BANKSEL RC1STA
    CLRF    RC1STA
    MOVLW   0xB0            ; SET FOR CONTINUOUS RECEIVE
    MOVWF   RC1STA
    BANKSEL PIE1
    BCF     PIE1, 5         ; RCIE (bit 5) - ENABLE RECEIVE INTERRUPT FOR UART

; PIN ASSIGNMENTS
    BANKSEL APFCON1
    CLRF    APFCON1         ; SET PINS
    BANKSEL APFCON2
    CLRF    APFCON2         ; SET PINS

; I2C SETUP HERE
   BANKSEL SSP1CON1
MOVLW   0x28            ; SSPEN = 1, I2C Master mode (FOSC / (4 * (SSP1ADD + 1)))
MOVWF   SSP1CON1
BANKSEL SSP1ADD
MOVLW   0x4F            ; 100 kHz I2C clock @ 32 MHz FOSC (matches slave SMP = 1)
MOVWF   SSP1ADD
BANKSEL SSP1CON2
CLRF    SSP1CON2
BANKSEL SSP1CON3
CLRF    SSP1CON3
   
; FINAL SETUP
    BANKSEL BUFFER
    CLRF    BUFFER
    CLRF    rx_state
    CLRF    LastStatus
    CLRF    RunFlag
   
; SET MIDI DEVICE CHANNEL
  BANKSEL PORTB
MOVF    PORTB, W        ; Read external switch
ANDLW   0x0F            ; only the low nibble is a channel number

BANKSEL MIDIADD
 
    ;MOVLW 0x00
    MOVWF   MIDIADD         ; SET MIDI DEVICE ADDRESS (0 = channel 1)
    BANKSEL PORTC
    BCF     PORTC, 0        ; RC0 - SET STATUS FLAG
    BANKSEL TRISC
    BCF TRISC,0
    ;BSF     INTCON, 7       ; GIE - ENABLE INTERRUPTS
    BSF     INTCON, 6       ; PEIE
   ; BSF     INTCON, 3       ; IOCIE - INTERRUPT ON CHANGE
    GOTO    MIDICheck

MIDICheck:
    BANKSEL RC1STA
    BTFSC   RC1STA,1	;OERR? receiver is dead until CREN is toggled
    GOTO    RxRecover
    BANKSEL PIR1
    BTFSS   PIR1,5	;midi waiting? 
    GOTO    MIDICheck	;no go back to wait 
    BANKSEL RC1REG	;here is where the uart should be 
    MOVF RC1REG,W	;grab incoming midi 
    MOVWF MIDIChannel	;just for first byte for channel 
    
CheckStatus:
    BTFSS MIDIChannel,7	;MIDI bit 7 will be the status byte with channel 
    GOTO    DataByte	    ;not status, maybe running status 
    
    MOVF MIDIChannel,W
    ANDLW 0xF8		;realtime messages (0xF8-0xFF) can appear anywhere
    XORLW 0xF8
    BTFSC STATUS,2
    GOTO MIDICheck	;realtime, ignore and keep running status
    CLRF LastStatus	;any other status byte ends running status
    
    MOVF MIDIChannel,W	    ;to filter data to not trigger chanel check 
    ANDLW 0xF0		;isolate upper 
    SUBLW 0xF0		;check if upper is 0x0F
    BTFSC STATUS,2	;if this is 1 then it is a status 
    GOTO MIDICheck	;if not then ignore and wait 
     
    GOTO Main		;if it is the status then we go back to check the status 

DataByte:
    MOVF    LastStatus,F
    BTFSC   STATUS,2
    GOTO    MIDICheck       ;no running status, stray data byte
    MOVF    MIDIChannel,W
    MOVWF   tx_data1        ;this data byte is the note
    MOVF    LastStatus,W
    MOVWF   MIDIChannel     ;reuse the last status
    BSF     RunFlag,0       ;note already received
    GOTO    Main

RxRecover:
    BANKSEL RC1STA
    BCF     RC1STA,4        ;CREN off
    BSF     RC1STA,4        ;CREN on, clears OERR
    CLRF    LastStatus      ;bytes were lost, running status no longer trusted
    CLRF    RunFlag
    GOTO    MIDICheck
    
Main:
    BSF PORTC,0
    MOVF    MIDIChannel, W  ; Load the incoming status byte into W
    ANDLW   0x0F            ;mask lower 
    BANKSEL MIDIADD
    XORWF   MIDIADD, W      ;compare with channel (Z=1 = match)
    BTFSS   STATUS, 2
    GOTO    MIDICheck       ;wrong channel, wait for next status byte
    GOTO    PacketCheck

PacketCheck:
    MOVF    MIDIChannel,W
    MOVWF   rx_byte
    MOVWF   tx_data0        ;first byte to send = status (note on/off + channel)

OnOffCheck:
    ANDLW   0xF0            ;only check the command nibble
    XORLW   0x90            ;note on?
    BTFSC   STATUS,2
    GOTO    NoteOn
    XORLW   0x10            ;(x^0x90)^0x10 = x^0x80, note off?
    BTFSC   STATUS,2
    GOTO    NoteOff
    CLRF    LastStatus      ;some other command, no running status for it
    GOTO    MIDICheck       ;some other command, ignore it
    
NoteOn:
    MOVF    tx_data0,W
    MOVWF   LastStatus      ;remember for running status
    MOVLW   1
    MOVWF   rx_state        ;next byte should be the note
    GOTO    NoteStart
NoteOff:
    MOVF    tx_data0,W
    MOVWF   LastStatus      ;remember for running status
    MOVLW   1
    MOVWF   rx_state        ;next byte should be the note
    GOTO    NoteStart

NoteStart:
    BTFSS   RunFlag,0       ;note byte already received (running status)?
    GOTO    Note
    BCF     RunFlag,0
    GOTO    Velocity
    
Note:
    BANKSEL RC1STA
    BTFSC   RC1STA,1        ;OERR?
    GOTO    RxRecover
    BANKSEL PIR1
    BTFSS   PIR1,5          ;wait for note byte
    GOTO    Note
    BANKSEL RC1REG
    MOVF    RC1REG,W
    MOVWF   tx_data1        ;second byte = note
    BTFSS   tx_data1,7      ;bit 7 set = a status byte, not data
    GOTO    NoteGood
    ANDLW   0xF8            ;W still = byte
    XORLW   0xF8
    BTFSC   STATUS,2
    GOTO    Note            ;realtime byte, ignore and keep waiting
    MOVF    tx_data1,W
    MOVWF   MIDIChannel     ;new status byte, restart the packet
    GOTO    CheckStatus
NoteGood:
    MOVLW   2
    MOVWF   rx_state
    
Velocity:
    BANKSEL RC1STA
    BTFSC   RC1STA,1        ;OERR?
    GOTO    RxRecover
    BANKSEL PIR1
    BTFSS   PIR1,5          ;wait for velocity byte
    GOTO    Velocity
    BANKSEL RC1REG
    MOVF    RC1REG,W
    MOVWF   tx_data2        ;third byte = velocity
    BTFSS   tx_data2,7      ;bit 7 set = a status byte, not data
    GOTO    VelGood
    ANDLW   0xF8            ;W still = byte
    XORLW   0xF8
    BTFSC   STATUS,2
    GOTO    Velocity        ;realtime byte, ignore and keep waiting
    MOVF    tx_data2,W
    MOVWF   MIDIChannel     ;new status byte, restart the packet
    GOTO    CheckStatus
VelGood:
    CLRF    rx_state

    CALL    I2CStart
    MOVLW   0x20            ;slave address 0x01 + write bit (change to your slave)
    CALL    I2CPut
    MOVF    tx_data0,W      ;byte 1: note on/off + channel
    CALL    I2CPut
    MOVF    tx_data1,W      ;byte 2: note
    CALL    I2CPut
    MOVF    tx_data2,W      ;byte 3: velocity
    CALL    I2CPut
    CALL    I2CStop
    BANKSEL LATC            ;toggle RC0 LED = valid message was sent
    MOVLW   0x01
    XORWF   LATC,F
    BANKSEL RC1STA          ;clear overrun if it happened while sending
    BTFSS   RC1STA,1
    GOTO    MIDICheck
    BCF     RC1STA,4
    BSF     RC1STA,4
    CLRF    LastStatus      ;bytes were lost, running status no longer trusted
    GOTO    MIDICheck

SendByte:
    BANKSEL PIR1
    BTFSS   PIR1,4          ;TXIF - wait until transmitter is free
    GOTO    SendByte
    BANKSEL TX1REG
    MOVWF   TX1REG          ;BANKSEL does not change W
    RETURN
I2CIdle:                    ;wait until the I2C module is idle
    BANKSEL SSP1CON2
    MOVF    SSP1CON2,W
    ANDLW   0x1F            ;SEN, RSEN, PEN, RCEN, ACKEN must be 0
    BTFSS   STATUS,2
    GOTO    I2CIdle
    BTFSC   SSP1STAT,2      ;R/W bit: transmit still in progress
    GOTO    I2CIdle
    RETURN

I2CStart:
    CALL    I2CIdle
    BANKSEL SSP1CON2
    BSF     SSP1CON2,0      ;SEN = start condition
    GOTO    I2CIdle         ;waits for it to finish, then returns

I2CPut:                     ;send the byte in W
    BANKSEL SSP1BUF
    MOVWF   SSP1BUF
    GOTO    I2CIdle         ;waits for 8 bits + ACK, then returns

I2CStop:
    CALL    I2CIdle
    BANKSEL SSP1CON2
    BSF     SSP1CON2,2      ;PEN = stop condition
    GOTO    I2CIdle
    
ISRHandler:
    RETFIE

    END 
