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
