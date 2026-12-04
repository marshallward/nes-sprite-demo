; Dash input: two distinct presses of the same horizontal direction.
.importzp buttons, buttons_prev
.importzp grounded
.export init_dash, read_dash
.export update_dash, stop_dash
.export update_dash_support
.exportzp dash_timer, dash_velocity, dash_used

DASH_TAP_WINDOW = 12
DASH_SPEED = 8
DASH_FRAMES = 8

.segment "ZEROPAGE"
    dash_tap_direction: .res 1
        ; first tap: Right=1, Left=2
    dash_tap_timer: .res 1
        ; remaining updates for the second press
    dash_timer: .res 1       ; burst updates remaining after this update
    dash_velocity: .res 1   ; this update's signed burst speed, or zero
    dash_used: .res 1       ; one air burst until floor contact
    facing: .res 1          ; signed direction, retained with neither/both held

.setcpu "6502"
.segment "CODE"

init_dash:
    lda #0
    sta dash_timer
    sta dash_velocity
    sta dash_tap_direction
    sta dash_tap_timer
    sta dash_used
    lda #1
    sta facing
    rts

; Publish this update's burst speed and age the timer here. Keep the speed on
; the final update even when the countdown reaches zero.
update_dash:
    lda buttons
    and #3
    cmp #1
    beq @face_right
    cmp #2
    bne @input
    lda #$FF
    bne @face
@face_right:
    lda #1
@face:
    sta facing
@input:
    lda dash_timer
    bne @active
    lda #0
    sta dash_velocity
    lda grounded
    beq @air
    jsr read_dash
    beq @inactive
    jmp @direction
@air:
    ; Directional taps only count while supported. A must be newly pressed;
    ; holding the jump button through takeoff cannot trigger a burst.
    lda #0
    sta dash_tap_direction
    sta dash_tap_timer
    lda dash_used
    bne @inactive
    lda buttons_prev
    eor #$FF
    and buttons
    and #$80
    beq @inactive
    lda #1
    sta dash_used
    lda facing
@direction:
    bmi @left
    lda #DASH_SPEED
    bne @start
@left:
    lda #<-DASH_SPEED
@start:
    sta dash_velocity
    lda #DASH_FRAMES
    sta dash_timer
@active:
    lda #0
    sta dash_tap_direction
    sta dash_tap_timer
    dec dash_timer
@inactive:
    rts

; A = new floor contact (zero/nonzero), X = previous grounded state.
; React to support transitions without changing movement's grounded state.
update_dash_support:
    cmp #0
    beq @air
    lda #0
    sta dash_used
    cpx #0
    bne @done
    ; Landing ends an air burst; continued support preserves ground bursts.
    jmp stop_dash
@air:
    cpx #0
    beq @done
    lda dash_velocity
    beq @done
    ; Leaving support during a burst consumes the air allowance, including
    ; the final burst frame, whose timer has already reached zero.
    lda #1
    sta dash_used
@done:
    rts

stop_dash:
    lda #0
    sta dash_timer
    sta dash_velocity
    rts

read_dash:
    ; Return A = $01 (right double-tap)
    ;            $FF (left double-tap)
    ;            $00 (no double-tap)
    lda buttons_prev
    eor #$FF                ; 1 if button was unpressed last frame
    and buttons             ; 1 if button was pressed on this frame
    and #%00000011          ; Restrict to left-right
    tax                     ; Store newly pressed buttons to X

    ; Cancel a double-tap read if both buttons are pressed
    lda buttons
    and #%00000011
    cmp #%00000011
    beq @clear_double_tap

    ; Check for a double-tap

    txa
    ; If no tap, then exit
    beq @no_new_tap

    ; If the direction changed, renew the tap
    cmp dash_tap_direction
    bne @set_first_tap

    ; If the timer expired, renew the tap
    lda dash_tap_timer
    beq @set_first_tap

    lda #0
    sta dash_tap_timer
    sta dash_tap_direction

    ; Double tap achieved: return the direction
    txa
    cmp #%00000010
    beq @return_left
;return_right:
    lda #1
    rts
@return_left:
    lda #$FF
    rts

@set_first_tap:
    ; Store direction and reset timer
    stx dash_tap_direction
    lda #DASH_TAP_WINDOW
    sta dash_tap_timer
    jmp @no_double_tap

@no_new_tap:
    ; Skip the countdown if already empty
    lda dash_tap_timer
    beq @no_double_tap

    ; Countdown timer
    dec dash_tap_timer
    jmp @no_double_tap

@clear_double_tap:
    ; Forget the first tap and its remaining window.
    lda #0
    sta dash_tap_timer
    sta dash_tap_direction
@no_double_tap:
    lda #0
    rts
