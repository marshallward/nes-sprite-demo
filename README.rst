Minimal NES ca65 sprite example
===============================

A basic example which draws a square in the middle of the screen, and is moved
around by the controller.  Very Atari 2600!

This is also an example of how to read the controller.

To build the ROM:

* Install the cc65 toolchain: https://cc65.github.io/

* Make the ROM::

    make

The default path of the ROM is ``build/jump.nes``.

Player artwork
--------------

Edit ``assets/player.txt`` as a 16 by 24 grid, facing right. Each character
is one pixel. A dot is transparent and ``#`` is shadow. The top 16 rows
use ``g`` for cloak green on both halves, with ``+`` for highlights on the
left and ``s`` for skin on the right. The bottom eight rows use ``b`` for
leather, with ``g`` for the trailing cloak on the left and ``t`` for tan
on the right. The compiler checks each 8 by 8 tile against
its three visible colours. Change NES colour codes in ``tools/player.py``.

Run ``make`` to build the ROM. With Pillow installed, ``make preview``
decodes the same tiles over a strip of ground into ``build/player.png``
and previews the breathing loop in ``build/idle.gif``.
Preview colours are approximate. The six sprites share an origin between
the boots, just below the last row. ``draw_player`` derives this point
from the existing collision coordinates.

In ``tools/player.py``, ``poses()`` derives the breathing motion from
the resting pose by lowering the upper body as a unit and shifting the
cape hem between breaths. Set ``IDLE_SPEED`` in ``tools/player.py`` and run
``make all preview`` to update the ROM and GIF. At 60 Hz, ``1.0`` gives
a three-second loop and ``1.5`` gives two seconds. ``IDLE_BASE`` pairs
pose numbers with unscaled durations in video frames.
The compiler stores each distinct tile once in CHR ROM and
generates the frame and timing tables in ``build/player_frame.inc``.

``assets/run.txt`` contains one block per leading foot. Read each block
left to right: contact, passing, flight. ``RUN_TICKS`` gives the duration
of each pose in video frames. ``make preview`` also writes ``build/run.gif``
with the ground scrolling at the default two pixels per frame.

``assets/jump.txt`` holds rise, apex and fall from left to right.
``update_animation`` uses signed vertical speed to select the pose while
airborne. The apex covers -1 to just under +1 pixel per frame.
``make preview`` writes the three poses to ``build/jump.png``.

``assets/dash.txt`` holds launch, glide and recovery. Both ground and
air bursts use the remaining dash timer (2/4/2 ticks). Two sprites
alternate the 16×8 ``assets/streak.txt`` frames behind the cape.
``make preview`` writes ``build/dash.png`` and ``build/dash.gif``;
the GIF slows the burst to one sixth speed for inspection.

Two-screen world
----------------

Walk right past the ledge. The floating platform at X=240..271 is drawn
across both nametables but is one collision record. Try crossing the seam
on the ground, jumping onto the platform, and returning to the left.

Player X is screen-relative 8.8 (fraction, pixel). The camera is a
16-bit world pixel coordinate limited to 0..256. Their sum is world X.
After collision, scrolling adds pixels to the camera and subtracts the
same number from player X. Rendering uses the screen pixel directly.

Collision uses the proposed world X to select one ROM bin::

    World X     Bin origin    Local player X
      0..207         0            0..207
    208..335       128           80..207
    336..504       256           80..248

Add ``camera_x - bin_origin`` to both screen endpoints once per update.
For example, with camera X=120, screen 135 -> 136 becomes 127 -> 128
in the middle bin. Subtract the same offset to return a wall correction
to screen X. The bins overlap so each can cover the body
and a full dash across its cut. Geometry within reach of both bins must
be included in both, like the upper step at X=328..359, Y=80.
These are resident ROM lists, not yet a streaming RAM pool.

Baseline physics tests
----------------------

With ``py65`` installed in your Python environment, rebuild the current
branch and run::

    make -B BUILD=build/baseline AS='ca65 -D WALK_SPEED=256'
    NES_TEST_BUILD=build/baseline python3 tools/test_baseline_physics.py

Those geometry fixtures use one-pixel walking. For the current playable speed
and dash controls, run::

    make
    python3 tools/test_dash_input.py
    python3 tools/test_dash_controls.py
    python3 tools/test_horizontal_fixed.py

The tests execute the assembled movement/collision routines using symbols
from ``build/jump.dbg``. Rebuilding avoids testing stale artifacts after a
branch switch. No PPU, NMI, or controller hardware is emulated.

These are characterization tests: they preserve the current landing,
platform-edge, jump-timing, and latch behavior, including existing quirks.
They do not specify improved physics or change the game's assembly.

Four tests are marked ``expectedFailure`` for deferred mixed floor/wall
resolution (the experimental rescan is disabled). Their assertions remain
intact; an unexpected success prompts review when that behavior is fixed.
One overflow-policy test is skipped because the floor overflow guards were
deliberately removed. Neither category means those issues are resolved.
