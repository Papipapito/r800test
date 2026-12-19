; R800TEST.COM 1.2b - que hacen de verdad las instrucciones dudosas del R800
; MSX-DOS 1 / 2 / Nextor.  Ensamblar:  pasmo r800test.asm R800TEST.COM
; Variante para el banco de simulacion (sin BIOS ni fichero): pasmo --equ SIM=1 ...
; Variante SOLO para verificar el clasificador en openMSX (el R800 de openMSX
; se porta casi como el Z80): pasmo --equ FALSO=1 ...  (no es para entregar)
;
; Parte 1: 26 pruebas (como la 1.1). En cada una: A=77h F=01h BC=1122h DE=3344h
; IX=IY=4080h, HL segun la tabla, (4085h)=21h, (4100h)=EEEEh, (4200h)=1234h,
; (4241h)=9876h. El resto de 1000h-87FFh lleva un patron; despues se busca en
; esa zona cualquier byte cambiado ("EXTRA"). Fuera de ella no se vigila nada.
;
; Parte 2 (barrido): para pp = DD y FD, los 256 valores de op en "pp CB 05 op",
; primero con el Z80 (se guardan los resultados) y luego con el R800 (que se
; clasifican contra los del Z80). Entradas: A=77 F=01 BC=1122 DE=3344 HL=5566
; IX=IY=4080; M=(4085h) segun el grupo de op: 00-7F=21h, 80-BF (RES)=FFh,
; C0-FF (SET)=00h, para que el Z80 cambie siempre algo (si no, "AMBIGUA op").
; Detras de la instruccion hay NOP. Registro comparado: M F A BC DE HL IX IY SP.
; Solo la instruccion de prueba (runone) corre con la CPU a probar: el BDOS y
; el resto del programa, con la CPU original. Cada fila del barrido R800 se
; vuelca al fichero al terminarla.
;
; Mapa de memoria:
;   0100h-0FFFh  programa y variables (debe acabar antes de 1000h)
;   1000h-87FFh  zona vigilada (patron)
;   8800h-A5FFh  resultados del Z80   (512 x 15 bytes)
;   A600h-C3FFh  resultados del R800  (512 x 15 bytes)
;   C400h-C5FFh  clase de cada op (512 bytes)
;   C600h-C8FFh  lista de EXTRA del barrido (48 x 16 bytes)
;   C900h-...    buffer de texto (se vuelca al fichero por trozos)
;   tope-512     pila: (0007h)*256-512 hasta (0007h)*256

BDOS    equ 0005h
RDSLT   equ 000Ch
CALSLT  equ 001Ch
CHGCPU  equ 0180h
GETCPU  equ 0183h
EXPTBL  equ 0FCC1h
LO      equ 10h             ; paginas vigiladas: 1000h-8FFFh
HI      equ 88h
PAT     equ 0B7h            ; patron = byte alto xor byte bajo xor PAT
NTEXTRA equ 4
REC     equ 15              ; bytes de un registro (rrec)
ZT      equ 8800h           ; tabla del Z80
RT      equ 0A600h          ; tabla del R800
CMAP    equ 0C400h          ; clases
XL      equ 0C600h          ; lista de EXTRA
XLEND   equ 0C900h
OBUF    equ 0C900h          ; texto de salida
MINTOP  equ OBUF/256+4+2    ; (0007h) minimo: buffer de 4 paginas + 2 de pila

        org 100h

start:  ld a,(0007h)
        cp MINTOP
        jp c,nomem
        sub 2               ; deja 512 bytes a la pila
        ld (obtop),a
        ld hl,OBUF
        ld (outp),hl
        xor a
        ld (nlines),a
 if defined SIM
runcpu  equ runone
        ld de,m_title
        call puts
        ld de,m_sim
        call puts
        call fillall
        call pass
        jp 0000h
 else
        ld a,(0F3B0h)       ; LINLEN: ancho de pantalla
        cp 40
        jr nc,wok
        ld de,m_width
        ld c,9
        call BDOS
wok:    ld de,m_save        ; se pregunta al principio: el resultado queda en disco por trozos
        ld c,9
        call BDOS
        ld c,1
        call BDOS
        push af
        ld de,m_crlf
        ld c,9
        call BDOS
        pop af
        and 0DFh
        cp 'S'
        jr nz,nosave
        ld (want),a
        call mkfile
nosave: ld de,m_title
        call puts
        ld a,(EXPTBL)
        ld hl,002Dh
        call RDSLT
        ei
        ld (msxver),a
        ld de,m_ver
        call puts
        ld a,(msxver)
        call puthex
        call crlf
        ld a,(msxver)
        cp 3
        jr nc,turbor
        ld de,m_notr
        call puts
        call fillall
        call pass
        jr done
turbor: ld ix,GETCPU
        call bios
        ld (origcpu),a
        call dosabort       ; DOS 2: si se aborta, vuelve a la CPU original
        ld de,m_z80
        call puts
        ld a,80h
        ld (cpuw),a         ; solo runone corre con la CPU a probar
        call fillall
        call pass
        call flush
        ld a,0
        call sweep          ; Z80: se guardan los resultados
        call ambchk
        ld de,m_r800
        call puts
        ld a,81h
        ld (cpuw),a
        call fillall
        call pass
        call flush
        ld a,1
        call sweep          ; R800: se clasifican
        xor a
        ld (cpuw),a
        call prtsw
done:   call flush
        ld a,(want)
        or a
        jr z,exit
        ld de,m_saved
        ld a,(ferr)
        or a
        jr z,done1
        ld de,m_err
done1:  ld c,9
        call BDOS
exit:   ld a,(abtset)       ; sale normalmente: se quita la rutina de aborto
        or a
        jr z,exit1
        ld de,0
        ld c,63h
        call BDOS
exit1:  ld c,0
        jp BDOS

setcpu: ld ix,CHGCPU
bios:   ld iy,(EXPTBL-1)
        call CALSLT
        ei
        ret

; ejecuta runone con la CPU de (cpuw) (80h Z80, 81h R800 ROM; 0 = la actual) y
; vuelve a la original antes de seguir (el BDOS siempre con la CPU original)
runcpu: ld a,(cpuw)
        or a
        jp z,runone
        ld b,a
        ld a,(origcpu)
        or 80h
        cp b
        jp z,runone
        ld a,b
        call setcpu
        call runone
        ld a,(origcpu)
        or 80h
        jp setcpu

; MSX-DOS 2 (funcion 6Fh: B>=2): DEFAB (63h) con una rutina que restaura la CPU.
; En DOS 1 no hay DEFAB: no se hace nada
dosabort: ld bc,006Fh
        ld de,0
        call BDOS
        or a
        ret nz
        ld a,b
        cp 2
        ret c
        ld de,abortr
        ld c,63h
        call BDOS
        ld a,1
        ld (abtset),a
        ret
; entra con A=codigo de error, B=secundario; al hacer RET los conserva
abortr: push af
        push bc
        push de
        push hl
        push ix
        push iy
        ld a,(origcpu)
        or 80h
        call setcpu
        pop iy
        pop ix
        pop hl
        pop de
        pop bc
        pop af
        ret
 endif

; crea R800TEST.TXT vacio; despues cada flush lo abre, anade y lo cierra
mkfile: ld hl,fcbt
        ld de,fcb
        ld bc,37
        ldir
        ld de,fcb
        ld c,16h
        call BDOS
        or a
        jr nz,mkerr
        ld de,fcb
        ld c,10h
        call BDOS
        ld a,1
        ld (saving),a
        ret
mkerr:  xor a
        ld (want),a         ; no se creo: al final no dice "Guardado."
        ld de,m_nocre
        ld c,9
        jp BDOS

; vuelca el buffer al final del fichero (funciones FCB: valen en DOS 1 y 2)
flush:  ld a,(saving)
        or a
        ret z
        ld hl,(outp)
        ld de,OBUF
        or a
        sbc hl,de
        ld a,h
        or l
        ret z
        ld (outlen),hl
        ld hl,fcbt
        ld de,fcb
        ld bc,37
        ldir
        ld de,fcb
        ld c,0Fh
        call BDOS
        or a
        jr nz,fler
        ld hl,1
        ld (fcb+14),hl
        ld hl,(fpos)
        ld (fcb+33),hl
        ld hl,(fpos+2)
        ld (fcb+35),hl
        ld de,OBUF
        ld c,1Ah
        call BDOS
        ld hl,(outlen)
        ld de,fcb
        ld c,26h
        call BDOS
        or a
        jr nz,fler
        ld de,fcb
        ld c,10h
        call BDOS
        or a
        jr nz,fler
        ld hl,(fpos)
        ld de,(outlen)
        add hl,de
        ld (fpos),hl
        jr nc,fl2
        ld hl,(fpos+2)
        inc hl
        ld (fpos+2),hl
fl2:    ld hl,OBUF
        ld (outp),hl
        ret
fler:   xor a
        ld (saving),a
        inc a
        ld (ferr),a
        ret

nomem:  ld de,m_nomem
        ld c,9
        call BDOS
        ld a,MINTOP
        call puthex
        ld de,m_nomem2
        ld c,9
        call BDOS
        jp 0000h

; ---------------------------------------------------------------- una pasada
pass:   ld hl,cells
        ld (cellp),hl
        ld hl,tests
passlp: ld a,(hl)
        cp 0FFh
        ret z
        ld de,slot          ; los 4 bytes de la instruccion
        ld bc,4
        ldir
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld (hlin),de
        ld e,(hl)           ; direccion de la palabra T
        inc hl
        ld d,(hl)
        inc hl
        ld (taddr),de
        push hl
        call name
        call specall
        call runcpu
        call collect
        call report
        pop hl
        jr passlp

; pone el patron en toda la zona vigilada (una vez por CPU: collect lo repone)
fillall: ld hl,LO*256
fill1:  ld a,h
        xor l
        xor PAT
        ld (hl),a
        inc hl
        ld a,h
        cp HI
        jr nz,fill1
        ret

specall: ld hl,0EEEEh
        ld (4100h),hl
        ld hl,1234h
        ld (4200h),hl
        ld hl,9876h
        ld (4241h),hl
spec1:  ld a,21h
        ld (4085h),a
        ret

; ejecuta la instruccion; no usa la pila entre la carga y la captura
runone: di
        ld (spin),sp
        ld hl,7701h
        push hl
        pop af
        ld bc,1122h
        ld de,3344h
        ld ix,4080h
        ld iy,4080h
        ld hl,(hlin)
slot:   db 0,0,0,0
        nop
        nop
        nop
        nop
        ld (r_hl),hl
        ld (r_sp),sp
        ld sp,(spin)
        push af
        pop hl
        ld (r_af),hl
        ld (r_bc),bc
        ld (r_de),de
        ld (r_ix),ix
        ld (r_iy),iy
        ei
        ret

; lee las celdas con valor propio, les repone el patron y busca cambios
collect:
        ld a,(4085h)
        ld (r_m),a
        ld hl,(taddr)
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (r_t),de
        ld hl,(cellp)
coll1:  ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld a,d
        or e
        jr z,scan
        ld a,d
        xor e
        xor PAT
        ld (de),a
        jr coll1
scan:   ld hl,0
        ld (nextra),hl
        ld ix,extras
        ld hl,LO*256
scan1:  ld a,h
        xor PAT
        ld c,a              ; C = byte alto xor PAT
scan2:  ld a,l
        xor c
        cp (hl)
        jr nz,scanx
scan3:  inc l
        jr nz,scan2
        inc h
        ld a,h
        cp HI
        jr nz,scan1
        ret
scanx:  ld b,a              ; B = lo que debia haber
        ld de,(nextra)
        ld a,d
        or a
        jr nz,scan4
        ld a,e
        cp NTEXTRA
        jr nc,scan4
        ld (ix+0),l
        ld (ix+1),h
        ld a,(hl)
        ld (ix+2),a
        inc ix
        inc ix
        inc ix
scan4:  inc de
        ld (nextra),de
        ld (hl),b
        jr scan3

name:   ld hl,slot
        ld b,4
name1:  ld a,(hl)
        inc hl
        push hl
        push bc
        call puthex
        ld a,' '
        call putc
        pop bc
        pop hl
        djnz name1
        ret

report: ld de,t_m
        call puts
        ld a,(r_m)
        call puthex
        ld de,t_a
        call puts
        ld a,(r_af+1)
        call puthex
        ld de,t_f
        call puts
        ld a,(r_af)
        call puthex
        call crlf
        ld de,t_bc
        call puts
        ld hl,(r_bc)
        call putw
        ld de,t_de
        call puts
        ld hl,(r_de)
        call putw
        ld de,t_hl
        call puts
        ld hl,(r_hl)
        call putw
        call crlf
        ld de,t_ix
        call puts
        ld hl,(r_ix)
        call putw
        ld de,t_iy
        call puts
        ld hl,(r_iy)
        call putw
        ld de,t_t
        call puts
        ld hl,(r_t)
        call putw
        ld de,t_sp
        call puts
        ld hl,(r_sp)
        ld de,(spin)
        or a
        sbc hl,de
        call putw
        call crlf
        ld hl,(nextra)
        ld a,h
        or l
        ret z
        ld de,t_ext
        call puts
        ld hl,(nextra)
        call putw
        ld a,':'
        call putc
        ld hl,(nextra)
        ld a,h
        or a
        ld b,NTEXTRA
        jr nz,rep1
        ld a,l
        cp NTEXTRA
        jr nc,rep1
        ld b,l
rep1:   ld ix,extras
rep2:   push bc
        ld a,' '
        call putc
        ld l,(ix+0)
        ld h,(ix+1)
        call putw
        ld a,'='
        call putc
        ld a,(ix+2)
        call puthex
        inc ix
        inc ix
        inc ix
        pop bc
        djnz rep2
        jp crlf

; ---------------------------------------------------------------- barrido
; A = 0: Z80 (guarda los resultados en ZT); A = 1: R800 (los clasifica)
sweep:  ld (cpumode),a
        ld hl,5566h
        ld (hlin),hl
        ld hl,cellsw
        ld (cellp),hl
        ld hl,4100h
        ld (taddr),hl
        ld hl,0
        ld (swidx),hl
        ld hl,ZT
        ld (zrp),hl
        ld (recp),hl
        ld a,(cpumode)
        or a
        jr z,sw0
        ld hl,RT
        ld (recp),hl
sw0:    ld hl,CMAP
        ld (cmpp),hl
        ld a,(cpumode)
        or a
        jr z,sw00
        ld de,m_prog
        call fputs
sw00:
        ld hl,XL
        ld (xlp),hl
        xor a
        ld (xover),a
swlp:   ld a,(swidx)
        or a
        call z,swlab
        ld a,(swidx)
        and 0Fh
        jr nz,sw2
        ld a,(swidx)
        rrca
        rrca
        rrca
        rrca
        call scrnib         ; avance: la fila que se esta haciendo
sw2:    ld a,(swidx)
        ld (slot+3),a
        ld a,(swidx+1)
        or a
        ld a,0DDh
        jr z,sw3
        ld a,0FDh
sw3:    ld (slot),a
        ld a,0CBh
        ld (slot+1),a
        ld a,5
        ld (slot+2),a
 if defined FALSO
        ld a,(cpumode)
        or a
        call nz,falso
 endif
        call spec2
        call runcpu
        call spdelta
        ld a,(cpumode)
        or a
        jr nz,sw4
        ld a,(4085h)        ; Z80: solo escribe en (IX+5)
        ld (r_m),a
        call savrec
        ld hl,rrec          ; el Z80 debe cambiar el registro: si no, la op es AMBIGUA
        ld de,inrec
        ld c,0FFh
        call cmprec
        ld a,0
        jr nz,sw40
        inc a
sw40:   ld hl,(cmpp)
        ld (hl),a
        inc hl
        ld (cmpp),hl
        jr sw5
sw4:    call collect
        call savrec
        call classify
sw5:    ld a,(swidx)
        cp 0FFh
        jr nz,sw6
        ld de,m_perase
        ld c,9
        call BDOS
sw6:    ld hl,(swidx)
        inc hl
        ld (swidx),hl
        ld a,l
        and 0Fh
        call z,rowdone      ; fila terminada: al fichero antes de seguir
        ld a,(swidx+1)
        cp 2
        jp nz,swlp
        ret

; solo R800: vuelca al fichero la linea de clases de la fila recien terminada
rowdone: ld a,(cpumode)
        or a
        ret z
        ld de,m_rowh
        call fputs
        ld hl,(swidx)
        dec hl
        ld a,h
        or a
        ld e,'D'
        jr z,rd1
        ld e,'F'
rd1:    call fput
        ld e,'D'
        call fput
        ld e,' '
        call fput
        ld hl,(swidx)
        dec hl
        ld a,l
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        add a,'0'
        cp '9'+1
        jr c,rd2
        add a,7
rd2:    ld e,a
        call fput
        ld e,':'
        call fput
        ld e,' '
        call fput
        ld hl,(cmpp)
        ld bc,-16
        add hl,bc
        ld b,16
rd3:    ld e,(hl)
        inc hl
        push hl
        push bc
        call fput
        pop bc
        pop hl
        djnz rd3
        ld e,13
        call fput
        ld e,10
        call fput
        jp flush

; entrada M segun el grupo de op: 00-7F=21h, 80-BF (RES)=FFh, C0-FF (SET)=00h
spec2:  ld a,(swidx)
        ld b,21h
        cp 80h
        jr c,sp21
        ld b,0FFh
        cp 0C0h
        jr c,sp21
        ld b,0
sp21:   ld a,b
        ld (4085h),a
        ld (inrec),a
        ret

spdelta: ld hl,(r_sp)
        ld de,(spin)
        or a
        sbc hl,de
        ld (r_spd),hl
        ret

; tras el barrido Z80: avisa de las op en que el Z80 no cambia el registro
ambchk: ld hl,0
        ld (ambn),hl
        ld (swidx),hl
        ld de,m_minp
        call puts
amb1:   ld hl,(swidx)
        ld de,CMAP
        add hl,de
        ld a,(hl)
        or a
        jr z,amb2
        ld de,m_amb
        call puts
        ld a,(swidx+1)
        or a
        ld a,0DDh
        jr z,amb3
        ld a,0FDh
amb3:   call puthex
        ld de,t_cb
        call puts
        ld a,(swidx)
        call puthex
        call crlf
        ld hl,(ambn)
        inc hl
        ld (ambn),hl
amb2:   ld hl,(swidx)
        inc hl
        ld (swidx),hl
        ld a,h
        cp 2
        jr nz,amb1
        ld hl,(ambn)
        ld a,h
        or l
        ld de,m_ambok
        jp z,puts
        ld de,m_ambn
        jp puts

swlab:  ld de,m_pz
        ld a,(cpumode)
        or a
        jr z,swl1
        ld de,m_pr
swl1:   ld c,9
        call BDOS
        ld a,(swidx+1)
        or a
        ld a,0DDh
        jr z,swl2
        ld a,0FDh
swl2:   call scrhex
        ld de,m_pc
        ld c,9
        jp BDOS

savrec: ld hl,rrec
        ld de,(recp)
        ld bc,REC
        ldir
        ld (recp),de
        ret

; texto solo en pantalla (el indicador de avance no va al fichero)
scrhex: push af
        rrca
        rrca
        rrca
        rrca
        call scrnib
        pop af
scrnib: and 0Fh
        add a,'0'
        cp '9'+1
        jr c,scr
        add a,7
scr:    push af
        push bc
        push de
        push hl
        push ix
        ld e,a
        ld c,2
        call BDOS
        pop ix
        pop hl
        pop de
        pop bc
        pop af
        ret

; clasifica el resultado del R800 (rrec) y lo anota en el mapa
; '!' EXTRA, 'Z' igual al Z80, 'z' igual salvo F.3/F.5, '.' sin cambios, '?' otro
classify:
        ld hl,(nextra)
        ld a,h
        or l
        jr z,cl1
        call savex
        ld a,'!'
        jr clput
cl1:    ld hl,rrec
        ld de,(zrp)
        ld c,0FFh
        call cmprec
        ld a,'Z'
        jr z,clput
        ld hl,rrec
        ld de,(zrp)
        ld c,0D7h
        call cmprec
        ld a,'z'
        jr z,clput
        ld hl,rrec
        ld de,inrec
        ld c,0FFh
        call cmprec
        ld a,'.'
        jr z,clput
        ld a,'?'
clput:  ld hl,(cmpp)
        ld (hl),a
        inc hl
        ld (cmpp),hl
        ld hl,(zrp)
        ld de,REC
        add hl,de
        ld (zrp),hl
        ret

; compara REC bytes (HL) con (DE); C = mascara de F (FFh exacto, D7h sin bits 3 y 5); Z = iguales
cmprec: ld a,(de)
        cp (hl)
        ret nz
        inc hl
        inc de
        ld a,(de)
        xor (hl)
        and c
        ret nz
        inc hl
        inc de
        ld b,REC-2
cmpr1:  ld a,(de)
        cp (hl)
        ret nz
        inc hl
        inc de
        djnz cmpr1
        xor a
        ret

; anota en la lista los EXTRA de esta op: indice, cuantos, y hasta NTEXTRA de addr+valor
savex:  ld hl,(xlp)
        ld de,XLEND
        or a
        sbc hl,de
        jr c,savx1
        ld a,1
        ld (xover),a
        ret
savx1:  ld hl,(xlp)
        ld de,(swidx)
        ld (hl),e
        inc hl
        ld (hl),d
        inc hl
        ld de,(nextra)
        ld (hl),e
        inc hl
        ld (hl),d
        inc hl
        ex de,hl
        ld hl,extras
        ld bc,NTEXTRA*3
        ldir
        ld (xlp),de
        ret

 if defined FALSO
; solo para verificar el clasificador (R800 de openMSX): odd -> NOP; 12h -> EXTRA;
; 24h -> cambia DE; 0C6h -> SET 0 y luego CALL que pone F.3 ('z')
falso:  xor a
        ld (slot+4),a
        ld (slot+5),a
        ld (slot+6),a
        ld a,(slot+3)
        ld b,a
        and 1
        jr z,fa0
        xor a
        ld (slot),a
        ld (slot+1),a
        ld (slot+2),a
        ld (slot+3),a
        ret
fa0:    ld a,b
        cp 0C6h
        jr nz,fa1
        ld a,0CDh           ; SET 0 real y luego CALL fzf: solo cambia F.3 respecto al Z80
        ld (slot+4),a
        ld hl,fzf
        ld (slot+5),hl
        ret
fa1:    ld hl,fltab
fa2:    ld a,(hl)
        cp 0FFh
        ret z
        cp b
        jr z,fa3
        ld de,4
        add hl,de
        jr fa2
fa3:    inc hl
        ld de,slot+4
        ld bc,3
        ldir
        ret
fzf:    push af             ; pone F.3 sin tocar nada mas
        ex (sp),hl
        set 3,l
        ex (sp),hl
        pop af
        ret
fltab:  db 12h,32h,85h,21h  ; ld (2185h),a
        db 24h,13h,00h,00h  ; inc de
        db 0FFh
 endif

; ---------------------------------------------------------------- mapas
prtsw:  ld de,m_swh
        call puts
        ld de,m_minp
        call puts
        ld hl,CMAP
        ld (pcp),hl
        ld hl,RT
        ld (prp),hl
        ld hl,XL
        ld (pxp),hl
        ld a,0DDh
        call prtpf
        ld a,0FDh
        call prtpf
        ld a,(xover)
        or a
        ret z
        ld de,m_xover
        jp puts

prtpf:  ld (ppfx),a
        call puthex
        ld de,m_mapt
        call puts
        ld hl,(pcp)
        ld c,0
prow:   ld a,c
        call putnib
        ld a,' '
        call putc
        ld b,16
pcol:   ld a,(hl)
        inc hl
        call putc
        djnz pcol
        call crlf
        inc c
        ld a,c
        cp 16
        jr nz,prow
        ; cuentas por clase
        ld hl,cnt
        ld b,10
pc0:    ld (hl),0
        inc hl
        djnz pc0
        ld hl,(pcp)
        ld b,0
pcn:    push bc
        push hl
        ld a,(hl)
        ld hl,clsch
        ld bc,5
        cpir
        ld a,4
        sub c
        add a,a
        ld e,a
        ld d,0
        ld hl,cnt
        add hl,de
        inc (hl)
        jr nz,pcn1
        inc hl
        inc (hl)
pcn1:   pop hl
        inc hl
        pop bc
        djnz pcn
        ld a,(ppfx)
        call puthex
        ld hl,cnt
        ld de,clsch
        ld b,5
pcl:    ld a,' '
        call putc
        ld a,(de)
        inc de
        call putc
        ld a,'='
        call putc
        push de
        push bc
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        push hl
        ex de,hl
        call putd3
        pop hl
        pop bc
        pop de
        djnz pcl
        call crlf
        ; una linea (dos de <=39 columnas) por cada z ? !
        xor a
        ld (popn),a
pdl:    ld hl,(pcp)
        ld a,(hl)
        inc hl
        ld (pcp),hl
        cp 'z'
        jr z,pdd
        cp '?'
        jr z,pdd
        cp '!'
        jr nz,pdn
pdd:    call pdet
pdn:    ld hl,(prp)
        ld bc,REC
        add hl,bc
        ld (prp),hl
        ld a,(popn)
        inc a
        ld (popn),a
        jr nz,pdl
        ret

; A = clase; registro en (prp)
pdet:   ld (pcls),a
        call putc
        ld a,' '
        call putc
        ld a,(ppfx)
        call puthex
        ld de,t_cb
        call puts
        ld a,(popn)
        call puthex
        ld a,' '
        call putc
        ld de,t_m
        call puts
        ld hl,(prp)
        ld a,(hl)
        call puthex         ; M
        ld de,t_a
        call puts
        ld hl,(prp)
        inc hl
        inc hl
        ld a,(hl)
        call puthex         ; A
        ld de,t_f
        call puts
        ld hl,(prp)
        inc hl
        ld a,(hl)
        call puthex         ; F
        ld de,t_bc
        call puts
        ld hl,(prp)
        ld de,3
        add hl,de
        call prw            ; BC
        call crlf
        ld de,t_de
        call puts
        call prw            ; DE
        ld de,t_hl
        call puts
        call prw            ; HL
        ld de,t_ix
        call puts
        call prw            ; IX
        ld de,t_iy
        call puts
        call prw            ; IY
        ld de,t_sp
        call puts
        call prw            ; SP (cambio)
        call crlf
        ld a,(pcls)
        cp '!'
        ret nz
        ; busca la entrada de EXTRA de esta op
        ld hl,(pxp)
        ld de,(xlp)
        or a
        sbc hl,de
        ret nc              ; no hay (lista llena)
        ld hl,(pxp)
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld a,(popn)
        ld c,a
        ld a,(ppfx)
        cp 0FDh
        ld b,0
        jr nz,px1
        inc b
px1:    ld h,b              ; HL = indice actual
        ld l,c
        or a
        sbc hl,de
        ret nz
        ld hl,(pxp)
        push hl
        ld de,16
        add hl,de
        ld (pxp),hl
        pop hl
        inc hl
        inc hl
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld (pxe),hl
        push de
        ld de,t_ext
        call puts
        pop hl
        push hl
        call putw
        ld a,':'
        call putc
        pop hl
        ld a,h
        or a
        ld b,NTEXTRA
        jr nz,px2
        ld a,l
        cp NTEXTRA
        jr nc,px2
        ld b,l
px2:    ld hl,(pxe)
        ld c,0
px3:    ld a,c
        cp 2
        jr nz,px4
        call crlf           ; 3a y 4a direccion en otra linea
        ld a,' '
        call putc
px4:    ld a,' '
        call putc
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld a,(hl)
        inc hl
        push hl
        push bc
        push af
        ex de,hl
        call putw
        ld a,'='
        call putc
        pop af
        call puthex
        pop bc
        pop hl
        inc c
        ld a,c
        cp b
        jr nz,px3
        jp crlf

; imprime la palabra apuntada por HL (HL queda detras)
prw:    ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        push hl
        ex de,hl
        call putw
        pop hl
        ret

; HL (<= 999) en 3 cifras
putd3:  ld bc,-100
        call putdg
        ld bc,-10
        call putdg
        ld a,l
        add a,'0'
        jp putc
putdg:  ld a,'0'-1
putdg1: inc a
        add hl,bc
        jr c,putdg1
        sbc hl,bc
        jp putc

; ---------------------------------------------------------------- texto
putw:   push hl
        ld a,h
        call puthex
        pop hl
        ld a,l
puthex: push af
        rrca
        rrca
        rrca
        rrca
        call putnib
        pop af
putnib: and 0Fh
        add a,'0'
        cp '9'+1
        jr c,putc
        add a,7
putc:   push af
        push bc
        push de
        push hl
        push ix
        ld e,a
        call fput
        ld c,2
        call BDOS
        pop ix
        pop hl
        pop de
        pop bc
        pop af
        ret

; E = byte solo al buffer del fichero (sin pantalla)
fput:   ld a,(saving)
        or a
        ret z
        ld hl,(outp)
        ld a,(obtop)
        cp h
        jr nz,fput0
        push de
        call flush          ; buffer lleno: al fichero
        pop de
        ld a,(saving)
        or a
        ret z
        ld hl,(outp)
fput0:  ld (hl),e
        inc hl
        ld (outp),hl
        ret

; DE = cadena terminada en '$', solo al fichero (sin pantalla ni crlf)
fputs:  ld a,(de)
        inc de
        cp '$'
        ret z
        push de
        ld e,a
        call fput
        pop de
        jr fputs

puts:   ld a,(de)
        inc de
        cp '$'
        ret z
        cp 10
        jr nz,puts1
        call crlf
        jr puts
puts1:  call putc
        jr puts

crlf:   ld a,13
        call putc
        ld a,10
        call putc
 if not defined SIM
        ld a,(nlines)       ; pausa cada 20 lineas
        inc a
        cp 20
        jr c,crlf1
        push bc
        push de
        push hl
        push ix
        ld de,m_more
        ld c,9
        call BDOS
        ld c,8
        call BDOS
        ld de,m_nomore
        ld c,9
        call BDOS
        pop ix
        pop hl
        pop de
        pop bc
        xor a
crlf1:  ld (nlines),a
 endif
        ret

; ---------------------------------------------------------------- datos
; 4 bytes de instruccion, HL de entrada, direccion de la palabra T
tests:
        db 0DDh,0CBh,5,06h
        dw 5566h,4100h
        db 0DDh,0CBh,5,00h
        dw 5566h,4100h
        db 0DDh,0CBh,5,04h
        dw 5566h,4100h
        db 0DDh,0CBh,5,05h
        dw 5566h,4100h
        db 0DDh,0CBh,5,0Ch
        dw 5566h,4100h
        db 0DDh,0CBh,5,0Dh
        dw 5566h,4100h
        db 0DDh,0CBh,5,14h
        dw 5566h,4100h
        db 0DDh,0CBh,5,15h
        dw 5566h,4100h
        db 0DDh,0CBh,5,3Ch
        dw 5566h,4100h
        db 0DDh,0CBh,5,84h
        dw 5566h,4100h
        db 0DDh,0CBh,5,85h
        dw 5566h,4100h
        db 0DDh,0CBh,5,0C4h
        dw 5566h,4100h
        db 0DDh,0CBh,5,0C5h
        dw 5566h,4100h
        db 0DDh,0CBh,5,34h
        dw 5566h,4100h
        db 0DDh,0CBh,5,35h
        dw 5566h,4100h
        db 0FDh,0CBh,5,04h
        dw 5566h,4100h
        db 0FDh,0CBh,5,05h
        dw 5566h,4100h
        db 0EDh,63h,00h,41h
        dw 0A55Ah,4100h
        db 0EDh,63h,00h,41h
        dw 3CC3h,4100h
        db 0EDh,63h,41h,42h
        dw 817Eh,4241h
        db 0EDh,6Bh,00h,42h
        dw 5566h,4200h
        db 0EDh,6Bh,41h,42h
        dw 5566h,4241h
        db 0EDh,43h,00h,41h
        dw 5566h,4100h
        db 0EDh,53h,00h,41h
        dw 5566h,4100h
        db 0EDh,73h,00h,41h
        dw 5566h,4100h
        db 0EDh,4Bh,00h,42h
        dw 5566h,4200h
        db 0FFh

cells:  dw 4085h,4100h,4101h,4200h,4201h,4241h,4242h,0
cellsw: dw 4085h,0

; resultado de "no hacer nada": M F A BC DE HL IX IY con las entradas del barrido
; (el primer byte, M, lo pone spec2 segun el grupo de op; el ultimo, SP, sin cambio)
inrec:  db 21h,01h,77h
        dw 1122h,3344h,5566h,4080h,4080h,0

clsch:  db 'Zz.!?'

m_title: db 'R800TEST 1.2b',10,'$'
m_sim:   db 'banco de simulacion',10,'$'
m_ver:   db 'MSX version (002Dh) = $'
m_notr:  db 'No es turbo R: solo esta CPU',10,'$'
m_z80:   db '=== Z80',10,'$'
m_r800:  db '=== R800 (modo ROM)',10,'$'
m_save:  db 'Guardar R800TEST.TXT (S/N)? $'
m_crlf:  db 13,10,'$'
m_saved: db 'Guardado.',13,10,'$'
m_err:   db 'ERROR al guardar.',13,10,'$'
m_nocre: db 'No se puede crear R800TEST.TXT: no se guarda.',13,10,'$'
m_more:  db '-- tecla --$'
m_nomore: db 13,'           ',13,'$'
m_nomem: db 'Falta memoria (TPA): (0007h) debe ser >= $'
m_nomem2: db 'h',13,10,'$'
m_swh:   db '=== Barrido R800: pp CB 05 op',10
         db 'Z=igual al Z80  z=igual salvo F.3/5',10
         db '.=no cambia nada  !=EXTRA  ?=otro',10
         db 'fila=nibble alto, columna=bajo',10,'$'
m_minp:  db 'M entrada 00-7F=21 80-BF=FF C0-FF=00',10,'$'
m_amb:   db 'AMBIGUA op $'
m_ambok: db 'Z80: las 512 op cambian el registro',10,'$'
m_ambn:  db 'Z80: hay op AMBIGUAS (ver arriba)',10,'$'
m_prog:  db 'Avance barrido R800 (clase por fila):',13,10,'$'
m_rowh:  db 'R800 $'
m_width: db 'Aviso: ancho<40, usa MODE 40',13,10,'$'
m_mapt:  db ' CB 05 op',10,'  0123456789ABCDEF',10,'$'
m_xover: db '(lista de EXTRA llena: faltan !)',10,'$'
m_pz:    db 'Z80 $'
m_pr:    db 'R800 $'
m_pc:    db ': $'
m_perase: db 13,'                                      ',13,'$'
t_cb:    db ' CB 05 $'
t_m:     db 'M=$'
t_a:     db ' A=$'
t_f:     db ' F=$'
t_bc:    db ' BC=$'
t_de:    db ' DE=$'
t_hl:    db ' HL=$'
t_ix:    db ' IX=$'
t_iy:    db ' IY=$'
t_t:     db ' T=$'
t_sp:    db ' S$'
t_ext:   db ' EXTRA $'

fcbt:    db 0,'R800TESTTXT'
         ds 25,0
fcb:     ds 37,0

outp:    dw 0
outlen:  dw 0
fpos:    dw 0,0
nlines:  db 0
msxver:  db 0
origcpu: db 0
saving:  db 0
want:    db 0
ferr:    db 0
hlin:    dw 0
taddr:   dw 0
cellp:   dw 0
spin:    dw 0
obtop:   db 0
r_sp:    dw 0
r_t:     dw 0
nextra:  dw 0
extras:  ds NTEXTRA*3,0
; registro de un resultado (REC=15 bytes, en este orden): M, F, A, BC, DE, HL, IX, IY, SP
rrec:
r_m:     db 0
r_af:    dw 0
r_bc:    dw 0
r_de:    dw 0
r_hl:    dw 0
r_ix:    dw 0
r_iy:    dw 0
r_spd:   dw 0            ; cambio de SP respecto a la entrada
cpumode: db 0
cpuw:    db 0
abtset:  db 0
ambn:    dw 0
swidx:   dw 0
recp:    dw 0
zrp:     dw 0
cmpp:    dw 0
xlp:     dw 0
xover:   db 0
pcp:     dw 0
prp:     dw 0
pxp:     dw 0
pxe:     dw 0
ppfx:    db 0
popn:    db 0
pcls:    db 0
cnt:     ds 10,0
progend:
