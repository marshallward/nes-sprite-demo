"""Compile player poses into shared CHR tiles and ca65 frame data."""
from pathlib import Path
import sys
from itertools import chain


SOURCE = Path(__file__).resolve().parents[1] / "assets/player.txt"
COLORS = {"#": 0x0C, "g": 0x1A, "+": 0x2B, "s": 0x37, "b": 0x17, "t": 0x27}
PALETTES = (".#g+", ".#gs", ".#bt", ".#gb")
LAYOUT = (0, 1, 0, 1, 3, 2)
FIRST_TILE = 9
RUN_TICKS = (2, 2, 3) * 2  # contact, passing, flight for each foot
IDLE_SPEED = 1.5  # 1.0 = three seconds per loop at 60 Hz
IDLE_BASE = ((0, 72), (1, 18), (2, 72), (1, 18))  # pose, NTSC ticks
if IDLE_SPEED <= 0:
    raise ValueError("IDLE_SPEED must be positive")
IDLE = tuple((pose, round(ticks / IDLE_SPEED)) for pose, ticks in IDLE_BASE)
if any(not 1 <= ticks <= 255 for _, ticks in IDLE):
    raise ValueError("IDLE_SPEED must keep each pose within 1–255 ticks")


def poses(source=SOURCE):
    rows = source.read_text().splitlines()
    if len(rows) != 24 or any(len(row) != 16 for row in rows):
        raise ValueError(f"{source}: expected 24 rows of 16 pixels")
    yield rows
    # Move the hem between breaths. Keep the hood and shoulders together.
    hem = rows.copy()
    for y in (19, 20):
        hem[y] = rows[y][1:4] + "." + rows[y][4:]
    yield hem
    lowered = hem.copy()
    lowered[:16] = ["." * 16] + rows[:15]
    yield lowered


def sheet(name, count):
    source = SOURCE.with_name(name)
    frames = []
    for block in source.read_text().strip().split("\n\n"):
        rows = [line.split() for line in block.splitlines()]
        if len(rows) != 24 or any(len(row) != 3 or any(len(s) != 16 for s in row) for row in rows):
            raise ValueError(f"{source}: expected three 16x24 poses per block")
        frames.extend(zip(*rows))
    if len(frames) != count:
        raise ValueError(f"{source}: expected {count} poses")
    return frames


def streaks():
    rows = [line.split() for line in SOURCE.with_name("streak.txt").read_text().splitlines()]
    if len(rows) != 8 or any(len(row) != 2 or any(len(s) != 16 for s in row) for row in rows):
        raise ValueError("Expected two 16x8 dash streak frames")
    return list(zip(*rows))


def tiles(rows, layout=LAYOUT):
    data = bytearray()
    for i, palette in enumerate(layout):
        x, y = i % 2 * 8, i // 2 * 8
        for plane in (0, 1):
            for line, row in enumerate(rows[y:y+8], y+1):
                byte = 0
                for pixel in row[x:x+8]:
                    index = PALETTES[palette].find(pixel)
                    if index < 0:
                        raise ValueError(f"Row {line}: {pixel!r} outside palette {palette}")
                    byte = byte * 2 + ((index >> plane) & 1)
                data.append(byte)
    return data


def compile_frames():
    unique = {}
    frames = []
    for rows in chain(poses(), sheet("run.txt", len(RUN_TICKS)),
                      sheet("jump.txt", 3), sheet("dash.txt", 3)):
        data = bytes(tiles(rows))
        frames.append([unique.setdefault(data[i:i+16], FIRST_TILE + len(unique))
                       for i in range(0, len(data), 16)])
    trail = b"".join(tiles(rows, (0, 0)) for rows in streaks())
    if FIRST_TILE + len(unique) + len(trail)//16 > 256:
        raise ValueError("Player tiles exceed the first pattern table")
    return b"".join(unique) + trail, frames


def assembly():
    graphics, frames = compile_frames()
    print(f"STREAK_TILE = {FIRST_TILE + len(graphics) // 16 - 4}")
    print("player_palettes:")
    for palette in PALETTES:
        # The PPU mirrors each transparent entry into the background palette.
        print("    .byte $0f", *(f", ${COLORS[c]:02x}" for c in palette[1:]), sep="")
    print("player_palettes_end:")
    jump_start = len(frames) - 6
    run_start = jump_start - len(RUN_TICKS)
    steps = IDLE + tuple(enumerate(RUN_TICKS, run_start))
    print("animation_ticks: .byte " + ", ".join(str(t) for _, t in steps))
    print(f"RUN_START = {len(IDLE)}")
    print(f"RISE = {len(steps)}")
    print("APEX = RISE + 1")
    print("FALL = RISE + 2")
    print("DASH_LAUNCH = FALL + 1")
    print("DASH_GLIDE = FALL + 2")
    print("DASH_RECOVER = FALL + 3")
    print(f"PLAYER_BYTES = {4 * len(LAYOUT)}")
    order = [p for p, _ in steps] + list(range(jump_start, len(frames)))
    for label, op in (("lo", "<"), ("hi", ">")):
        print(f"frame_{label}: .byte " + ", ".join(f"{op}pose_{p}" for p in order))
    for index, frame in enumerate(frames):
        print(f"pose_{index}:")
        for i, palette in enumerate(LAYOUT):
            # OAM order, relative to the contact plane between the boots.
            dy = i // 2 * 8 - 25
            dx = i % 2 * 8 - 8
            print(f"    .byte {dy & 255}, {frame[i]}, {palette}, {dx & 255}")


def render(rows, streak=None, margin=0):
    from PIL import Image

    # Approximate RGB values; decode the same bitplanes the PPU sees.
    rgb = {0x0C: "#00404d", 0x1A: "#0c9300", 0x2B: "#38cc6c",
           0x37: "#fcd8a8", 0x17: "#994e00", 0x27: "#ea9e22",
           0x1B: "#008a55", 0x07: "#6c2900"}
    image = Image.new("RGB", (32 + margin, 36))
    data = tiles(rows)
    ground = (SOURCE.parent / "ball.bin").read_bytes()[5*16:6*16]
    for i, p in enumerate((*LAYOUT, *([3] * (image.width // 8)))):
        if i < 6:
            tile = data[i*16:i*16+16]
            colors = [None] + [COLORS[c] for c in PALETTES[p][1:]]
            left, top = margin + 8 + i % 2 * 8, 4 + i // 2 * 8
        else:
            tile, colors = ground, [None, 0x1B, 0x07, 0x27]
            left, top = (i-6)*8, 28
        for y in range(8):
            for x in range(8):
                index = ((tile[y] >> x) & 1) + 2*((tile[y+8] >> x) & 1)
                if index:
                    image.paste(rgb[colors[index]], (left+7-x, top+y, left+8-x, top+y+1))
    if streak is not None:
        for y, row in enumerate(streak):
            for x, pixel in enumerate(row):
                if pixel != ".":
                    image.paste(rgb[COLORS[pixel]], (x, 12+y, x+1, 13+y))
    return image.resize((image.width * 16, 576), Image.Resampling.NEAREST)


def dash_preview(path):
    poses_dash = sheet("dash.txt", 3)
    trail = streaks()
    rest = render(next(poses()), margin=8)
    sequence = [rest]
    for timer, pose in zip(range(7, -1, -1), (0, 0, 1, 1, 1, 1, 2, 2)):
        sequence.append(render(poses_dash[pose], trail[timer & 1], margin=8))
    rest.save(path, save_all=True, append_images=sequence[1:], loop=0,
              duration=[650] + [100] * 8)


def run_preview(path):
    from PIL import ImageChops

    frames = [render(rows) for rows in sheet("run.txt", len(RUN_TICKS))]
    sequence = []
    delays = []
    elapsed = 0
    # Scroll the repeating 8-pixel ground tile at the default 2 px/tick.
    # Two strides bring the ground back into phase with the feet.
    for _ in range(2):
        for frame, ticks in zip(frames, RUN_TICKS):
            ground = frame.crop((0, 28*16, frame.width, frame.height))
            image = frame.copy()
            image.paste(ImageChops.offset(ground, -32 * elapsed, 0), (0, 28*16))
            sequence.append(image)
            # Round cumulative time to GIF centiseconds to avoid drift.
            elapsed += ticks
            delays.append(10 * round(elapsed * 100 / 60) - sum(delays))
    sequence[0].save(path, save_all=True, append_images=sequence[1:], loop=0, duration=delays)


def preview(path, source=SOURCE):
    if Path(path).suffix != ".gif":
        render(next(poses(source))).save(path)
        return
    frames = [render(rows) for rows in poses(source)]
    sequence = [frames[p] for p, _ in IDLE]
    sequence[0].save(path, save_all=True, append_images=sequence[1:], loop=0,
                     duration=[round(t * 1000 / 60) for _, t in IDLE])


if __name__ == "__main__":
    if len(sys.argv) == 1:
        assembly()
    elif sys.argv[1] == "--run":
        run_preview(sys.argv[2])
    elif sys.argv[1] == "--dash-motion":
        dash_preview(sys.argv[2])
    elif sys.argv[1] in ("--jump", "--dash"):
        from PIL import Image
        strip = Image.new("RGB", (720, 288))
        for i, rows in enumerate(sheet(sys.argv[1][2:] + ".txt", 3)):
            pose = render(rows).crop((64, 0, 448, 448))
            strip.paste(pose.resize((240, 280), Image.Resampling.NEAREST), (240*i, 0))
        strip.save(sys.argv[2])
    else:
        preview(sys.argv[1], Path(sys.argv[2]) if len(sys.argv) > 2 else SOURCE)
