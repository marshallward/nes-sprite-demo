.include "ppu.inc"
.include "boot.inc"

.import read_joypad1
.import init_move
.import update_move
.import init_platforms
.import init_bg

.importzp pos_x
.importzp pos_y
.importzp buttons
.importzp grounded, vel_x, vel_y
.importzp dash_velocity, dash_timer

; Camera state used by movement and rendering.
.exportzp camera_x

.exportzp arg0
.exportzp arg1
.exportzp arg2

.segment "ZEROPAGE"
    frame: .res 1
    player_flip: .res 1
    animation_step: .res 1
    animation_elapsed: .res 1
    pose_ptr: .res 2
    foot_x: .res 1
    foot_y: .res 1

    ; Camera/world x coordinate shown at screen x=0.
    ; The low byte is written to PPUSCROLL during NMI.
    camera_x: .res 2

    ; Function arguments
    arg0: .res 1
    arg1: .res 1
    arg2: .res 1


.segment "RODATA"
.include "player_frame.inc"

.setcpu "6502"
.segment "CODE"

reset:
    INITIALIZE_NES

    ;; Render background
    jsr init_bg

    SET_PPUADDR SPRITE_PALETTE
    ldx #0
@palette:
    lda player_palettes,x
    sta PPUDATA
    inx
    cpx #player_palettes_end-player_palettes
    bne @palette

    ; Hide unused OAM entries.
    lda #$ff
    ldx #0
@hide:
    sta $0200,x
    inx
    bne @hide

    lda #0
    sta player_flip
    sta animation_step
    sta animation_elapsed
    sta pos_y
    sta pos_x
    lda #160
    sta pos_y+1
    lda #124
    sta pos_x+1
    jsr draw_player

    ; Trigger DMA (direct memory addressing) to OAM (object attribute memory)
    lda #$00
    sta OAMADDR
    lda #$02
    sta OAMDMA


    ;; System setup

    lda #0
    sta camera_x
    sta camera_x+1

    ; Re-enable NMI, use nametable 0
    lda #%10000000
    sta PPUCTRL

    ; The NMI now runs when bit7 of PPUSTATUS is set.

    ; Now that NMI is enabled, do not check PPUSTATUS, and do not use
    ; WAIT_FOR_VBLANK.  It will unset bit7 and cause the NMI skipping.

    ; Set PPU scroll to zero
    ; (Maybe not so important now that the NMI handles this?)
    lda #0
    sta PPUSCROLL   ; xscroll = 0
    sta PPUSCROLL   ; yscroll = 0

    ; enable background and sprites
    SET_PPUMASK #%00011000

    ;; Game setup

    ; Initialize frame flag
    lda #0
    sta frame

    ; Initialize movement state
    jsr init_move

    ; Initialize active platform data
    jsr init_platforms

main:
    ; Wait for vblank NMI to complete (defined below)
@wait:
    lda frame
    beq @wait

    ; Unset the frame draw flag
    lda #0
    sta frame

    ; Read controller
    jsr read_joypad1

    ; Update position
    jsr update_move

    jsr update_animation
    jsr draw_player
    jmp main

update_animation:
    ; Velocity remains valid on the final tick and clears on collision.
    lda dash_velocity
    beq @normal
    and #$80
    lsr a
    sta player_flip
    lda dash_timer
    ldx #DASH_LAUNCH
    cmp #6
    bcs @enter
    ldx #DASH_GLIDE
    cmp #2
    bcs @enter
    ldx #DASH_RECOVER
    bne @enter
@normal:
    lda buttons
    and #3
    beq @select
    cmp #3
    beq @select
    cmp #2
    lda #0
    bcc @face
    lda #$40
@face:
    sta player_flip
@select:
    lda grounded
    beq @air
    ldx animation_step
    lda vel_x
    ora vel_x+1
    bne @run
    cpx #RUN_START
    bcs @idle_start
    lda animation_elapsed
    cmp animation_ticks,x
    bcc @tick
    inx
    cpx #RUN_START
    bcc @enter
@idle_start:
    ldx #0
    beq @enter
@run:
    cpx #RISE
    bcs @run_start
    cpx #RUN_START
    bcc @run_start
    lda animation_elapsed
    cmp animation_ticks,x
    bcc @tick
    inx
    cpx #RISE
    bcc @enter
@run_start:
    ldx #RUN_START
@enter:
    stx animation_step
    lda #0
    sta animation_elapsed
@tick:
    inc animation_elapsed
    rts
@air:
    ; Signed 8.8 velocity: hold the tuck from -1 to just under +1 px/tick.
    ldx #APEX
    lda vel_y+1
    beq @enter
    cmp #$ff
    beq @enter
    ldx #RISE
    lda vel_y+1
    bmi @enter
    ldx #FALL
    bne @enter

draw_player:
    ; Convert the original physics coordinates to a centre between the
    ; boots. Clamp at screen edges so the far column cannot wrap around.
    lda pos_x+1
    cmp #4
    bcs :+
    lda #4
:
    cmp #245
    bcc :+
    lda #244
:
    clc
    adc #4
    sta foot_x
    lda pos_y+1
    clc
    adc #8
    sta foot_y

    ldx animation_step
    lda frame_lo,x
    sta pose_ptr
    lda frame_hi,x
    sta pose_ptr+1
    ldy #0
    ldx #0
@tile:
    lda (pose_ptr),y
    clc
    adc foot_y
    sta $0200,x
    iny
    lda (pose_ptr),y
    sta $0201,x
    iny
    lda (pose_ptr),y
    ora player_flip
    sta $0202,x
    iny
    lda (pose_ptr),y
    bit player_flip
    bvc :+
    eor #$f8                ; swap the two columns (-8 and 0)
:
    clc
    adc foot_x
    sta $0203,x
    iny
    txa
    clc
    adc #4
    tax
    cpx #PLAYER_BYTES
    bne @tile

    ; Two streak sprites, nearest first. Clip each at the screen edge.
    ; Use the selected pose here: reset draws before dash state is initialized.
    lda animation_step
    cmp #DASH_LAUNCH
    bcc @hide_both
    lda foot_x
    bit player_flip
    bvs @left
    sec
    sbc #16
    bcc @hide_both
    bcs @trail
@left:
    clc
    adc #8
    bcs @hide_both
@trail:
    sta $0203,x
    lda player_flip
    sta $0202,x
    lda dash_timer
    and #1
    asl a
    clc
    adc #STREAK_TILE+1
    sta $0201,x
    lda foot_y
    sec
    sbc #17
    sta $0200,x
    lda $0203,x
    bit player_flip
    bvs @far_left
    sec
    sbc #8
    bcc @hide_far
    bcs @far
@far_left:
    clc
    adc #8
    bcs @hide_far
@far:
    sta $0207,x
    lda player_flip
    sta $0206,x
    lda $0201,x
    sec
    sbc #1
    sta $0205,x
    lda $0200,x
    sta $0204,x
    rts
@hide_both:
    lda #$ff
    sta $0200,x
@hide_far:
    lda #$ff
    sta $0204,x
    rts


; Interrupts (return to program)

nmi:
    ; Update sprite position with DMA
    lda #$00
    sta OAMADDR
    lda #$02
    sta OAMDMA

    ; Update hardware scroll from camera position
    lda camera_x
    sta PPUSCROLL
    lda #0
    sta PPUSCROLL

    ; Set the frame drawn flag
    lda #1
    sta frame

    ; The two horizontal nametables alternate with world page parity.
    lda camera_x+1
    and #1
    ora #%10000000
    sta PPUCTRL

    rti

irq:
    rti


; Vector interrupt table
.segment "VECTORS"
    .word nmi
    .word reset
    .word irq
