; Player movement physics

.importzp camera_x
.importzp hit_y
.importzp hit_y_position
.importzp hit_x
.importzp hit_x_position

; Movement reads directly from `buttons`, but we could decouple it.
.importzp buttons

.import apply_platform_collision
.import init_dash, update_dash, stop_dash, update_dash_support
.importzp dash_velocity
.exportzp grounded

.export init_move
.export update_move
.export get_next_world_x
.exportzp pos_x
.exportzp pos_y
.exportzp vel_x
.exportzp vel_y
.exportzp next_x
.exportzp next_y

; These variables define movement state, and could be passed as inputs.
.segment "ZEROPAGE"
    ; Both axes are screen-relative 8.8 (fraction, pixel).
    pos_x: .res 2
    pos_y: .res 2

    ; Fields are 8.8 pixels/frame (px/f), fractional byte first

    ; Player velocity
    vel_x: .res 2
    vel_y: .res 2

    ; Proposed position, corrected by collision before commit.
    next_x: .res 2
    next_y: .res 2

    ; Player acceleration
    ; 0.8 resolution (acc is never >= 1 px/f)
    acc_y: .res 1

    ; Set during jump, disables new jumps until landing.
    jump_latch: .res 1
    grounded: .res 1       ; support from the previous collision result

.ifndef WALK_SPEED
WALK_SPEED = $0200       ; 1.0 px/f in signed 8.8
.endif

; Jump parameters (positive is downward)
VEL_JUMP_LO = 128
VEL_JUMP_HI = <-4
; All acceleration is sub-pixel
G_UP = 60
G_PRESS = 15
G_DOWN = 60

; Scrolling frame parameters
X_FRAME_MIN = 96
X_FRAME_MAX = 160
WORLD_WIDTH = 512
MAX_PLAYER_X = WORLD_WIDTH - 8
MAX_CAMERA_X = WORLD_WIDTH - 256
MAX_SCREEN_X = 256 - 8

.setcpu "6502"
.segment "CODE"

init_move:
    ; Initialize kinematic state
    lda #0
    sta vel_x
    sta vel_x+1
    sta vel_y
    sta vel_y+1
    sta acc_y
    sta jump_latch
    sta grounded
    sta next_x
    sta next_x+1
    jmp init_dash


update_move:
    ; Get the dash state (as dash_velocity)
    jsr update_dash

    ; Update velocity
    jsr set_velocity_x
    jsr set_velocity_y

    ; Integrate motion
    jsr update_x
    jsr bound_world_x
    jsr update_y

    ; Apply contact forces
    jsr apply_move_collision

    ; Scroll only after collision. Both endpoints still use the old camera.
    jsr update_camera
    lda next_x
    sta pos_x
    lda next_x+1
    sta pos_x+1
    lda next_y
    sta pos_y
    lda next_y+1
    sta pos_y+1

    rts


set_velocity_x:
    ; Currently selects either dash or walk velocity.
    ; Eventually this might be a consolidation of effects.
    lda #0
    sta vel_x
    lda dash_velocity
    beq @walk
    sta vel_x+1
    rts
@walk:
    lda #0
    sta vel_x+1

@check_right:
    lda buttons
    and #%00000001  ; A = buttons && 01
    beq @check_left
    clc
    lda vel_x
    adc #<WALK_SPEED
    sta vel_x
    lda vel_x+1
    adc #>WALK_SPEED
    sta vel_x+1

@check_left:
    lda buttons
    and #%00000010  ; A = buttons && 10
    beq @done
    sec
    lda vel_x
    sbc #<WALK_SPEED
    sta vel_x
    lda vel_x+1
    sbc #>WALK_SPEED
    sta vel_x+1

    ; NOTE: vel_x is zero if both 01 and 10 are pressed
@done:
    rts

    ;; Jump kinematics

    ; We only start a new jump if the last jump has completed.
    ;
    ; The conditions for completion are
    ; 1. We have reached the ground (y <= GROUND)
    ;   (TODO: ground collision detection)
    ;   (DONE!)
    ; 2. The button has been released (buttons && $40 = 0)
    ;
    ; We then release the latch.
    ; So many conditions, lets just gather them:
    ;   - button (i.e. B is pressed)
    ;   - y > GROUND
    ;   - v > 0
    ;       - are we moving up or down?
    ;       - v = 0 is a concern: ground? top of parabola?
    ;   - latch is set

    ; Pseudocode
    ;
    ; v > 0:
    ;   button:
    ;     g = g_press
    ;   else:
    ;     g = g_up
    ; else (v <= 0):
    ;   g = g_down
    ;   if no latch and no button and y >= 160:
    ;     v = v0
    ;     latch = 1
    ;
    ; @apply_accel


set_velocity_y:
    ; Motion setup: select gravity and apply instantaneous velocity changes.
    ; Acceleration is integrated later by update_y, regardless of its source.
    lda dash_velocity
    beq @ordinary
    lda #0
    sta vel_y
    sta vel_y+1
    sta acc_y
    ; Suspended vertical speed must not permit a midair jump afterward.
    lda #1
    sta jump_latch
    rts
@ordinary:
    ; Is velocity upward?
    lda vel_y+1
    bpl @jump_down      ; minus is up!
;@jump_up
    lda buttons
    and #%10000000
    beq @vel_up_release
;@vel_up_press:
    ; NOTE: This can create weird "floaty" effects if pressed multiple times.
    ; You can shoot up to a state with zero velocity and low gravity, which
    ; can feel a bit unnatural.
    ; TODO: We want to "latch" this to only permit a single release.
    lda #G_PRESS
    sta acc_y
    jmp @jump_end
@vel_up_release:
    lda #G_UP
    sta acc_y
    jmp @jump_end

@jump_down:
    lda #G_DOWN
    sta acc_y

    ;; Acceleration is set, but now check for impulse force.

    ; Do not apply impulse if latch is set.
    lda jump_latch
    bne @jump_end

    ; Is the button pressed?
    lda buttons
    and #%10000000
    beq @jump_end

    ; Currently we do not jump if velocity is downward.
    ; But this could be changed here.
    lda vel_y+1
    bne @jump_set_latch

    ; Latch is unset, and button is pressed.  Apply impulse velocity and latch.

    ; If velocity is zero then we're on the ground and apply impulse
    lda #VEL_JUMP_LO
    sta vel_y
    lda #VEL_JUMP_HI
    sta vel_y+1
    ;jmp @jump_set_latch

@jump_set_latch:
    ; set the latch
    lda #1
    sta jump_latch

@jump_end:
    rts


; Movement integration (symplectic Euler)
;   v(f+1) = v(f) + a(f)
;   x(f+1) = x(f) + v(f+1)

update_x:
    ; Integrate signed 8.8 velocity; carry propagates fractional movement.
    clc
    lda pos_x
    adc vel_x
    sta next_x
    lda pos_x+1
    adc vel_x+1
    sta next_x+1
    rts


; Get x(world) = x(n+1) + x(camera) + 256*k where k indicates screen wrap.
;   k=+1: Rightward wrap, k=-1: Leftward wrap.
; Positions are unsigned; displacement is signed (-128..127 pixels).
; Return: X(upper).A(lower)
get_next_world_x:
    ldx camera_x+1          ; Camera page
    sec
    lda next_x+1
    sbc pos_x+1             ; A = x(n+1) - x(n)
    bmi @left               ; N=1: leftward
    bcs @add_camera         ; No borrow: next >= old, no wrap
    inx                     ; e.g. 248 -> 0 means +8
    ; Fall through: INX preserves C=0, so the BCC below skips DEX.
@left:
    bcc @add_camera         ; Borrow: next < old, normal leftward step
    dex                     ; e.g. 3 -> 251 means -8
@add_camera:
    clc
    lda next_x+1
    adc camera_x
    bcc :+
    inx                     ; Carry from adding the camera's low byte
:
    rts


bound_world_x:
    ; With steps of at most 8px, only 0 and 248..255 need a world check.
    lda next_x+1
    beq @check
    cmp #MAX_SCREEN_X
    bcc @done
@check:
    jsr get_next_world_x
    cpx #0
    bmi @left
    cpx #>MAX_PLAYER_X
    bcc @done
    bne @right
    cmp #<MAX_PLAYER_X
    bcc @done
    bne @right
    lda next_x
    beq @done
@right:
    lda #<MAX_PLAYER_X
    bne @clamp
@left:
    lda #0
@clamp:
    sec
    sbc camera_x
    sta next_x+1
    lda #0
    sta next_x
    sta vel_x
    sta vel_x+1
    jmp stop_dash
@done:
    rts


update_y:
    clc
    ; Subpixel
    lda vel_y
    adc acc_y
    sta vel_y
    ; Pixel (carry bit)
    bcc :+
    inc vel_y+1
:

    clc
    ; Subpixel
    lda pos_y
    adc vel_y
    sta next_y
    ; Pixel
    lda pos_y+1
    adc vel_y+1
    sta next_y+1
    rts


apply_move_collision:
    ; Gather floor/wall contacts for the proposed movement.
    jsr apply_platform_collision
    jsr update_support

    ; NOTE:
    ; If horizontal velocity is nonzero, then a floor-correcting collision
    ; could position the player past a joining wall.  This runs an extra
    ; collision test to account for such a displacement.
    ;
    ; Without correction
    ;
    ;     ● start
    ;      \
    ; ──────\──+     <-- platform
    ;        \ |
    ;         \|
    ;          x     <-- wall collision
    ;          |\
    ;          | ●   <-- non-collision endpoint
    ;
    ; With second correction
    ;
    ;     ● start
    ;      \
    ; ──────●──+  continue horizontally
    ;          |
    ;          |  wall is below the corrected body
    ;
    ; XXX: This should probably be fixed in apply_platform_collision.
    ; XXX: It took frame counting to even notice this issue.  Ignore?

    ; The following attempts to resolve this issue by replacing next_y with the
    ; first collision test result and repeating, but I had issues with its
    ; implementation so I'm leaving it turned off for now.  But we will come
    ; back to it.

    ;; Confirm a (1) floor hit, (2) horizontal displacement, (3) Y correction.
    ;lda hit_y
    ;beq @apply_wall
    ;lda vel_x
    ;beq @apply_wall
    ;lda hit_y_position
    ;cmp next_y+1
    ;beq @apply_wall

    ;; Now replace next_y with the contact point and repeat the collision test.
    ;sta next_y+1
    ;pha
    ;jsr apply_platform_collision
    ;pla
    ;sta hit_y_position
    ;lda #1
    ;sta hit_y

@apply_wall:
    lda hit_x
    beq @check_floor
    lda hit_x_position
    sta next_x+1
    lda #0
    sta next_x
    sta vel_x
    sta vel_x+1
    jsr stop_dash
@check_floor:
    ; Correct integer Y only; preserve the proposed fractional byte in next_y.
    lda hit_y
    beq @skip_ground

    lda hit_y_position
    sta next_y+1
    lda #0
    sta vel_y
    sta vel_y+1
    sta acc_y
    lda buttons
    and #%10000000
    bne @skip_ground
    lda #0
    sta jump_latch

@skip_ground:
    rts

update_support:
    lda hit_y
    ldx grounded
    jsr update_dash_support

    ; Remember this collision result for the next movement update.
    lda hit_y
    beq @store
    lda #1
@store:
    sta grounded
    rts


update_camera:
    ; Move the camera and screen X in opposite directions. Usually only
    ; one pixel is needed; a burst can push past either screen edge.
    lda next_x+1
    beq @edge
    cmp #MAX_SCREEN_X
    bcs @edge
    cmp #X_FRAME_MAX+1
    bcs @scroll_right

    cmp #X_FRAME_MIN
    bcc @scroll_left

    rts

@scroll_right:
    lda camera_x+1
    cmp #>MAX_CAMERA_X
    bcs @end_x
    dec next_x+1
    inc camera_x
    bne @end_x
    inc camera_x+1
    rts

@scroll_left:
    lda camera_x
    bne :+
    lda camera_x+1
    beq @end_x
    dec camera_x+1
:
    dec camera_x
    inc next_x+1
@end_x:
    rts

@edge:
    ; With steps of at most 8px, 248..255 or 0 can represent either
    ; edge. The old screen position tells us which side we're on.
    bit pos_x+1
    bmi @pin_right
    cmp #0
    beq @scroll_left        ; exactly zero, no underflow
    jsr get_next_world_x
    ldy #0
    beq @pin
@pin_right:
    cmp #MAX_SCREEN_X
    beq @scroll_right       ; exactly 248, still on screen
    jsr get_next_world_x
    sec
    sbc #MAX_SCREEN_X
    bcs :+
    dex
:
    ldy #MAX_SCREEN_X
@pin:
    sta camera_x
    stx camera_x+1
    sty next_x+1
    rts
