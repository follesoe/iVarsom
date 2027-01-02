"""Render the devices of the promo video, without a background.

Run with Blender's Python module (bpy 4.5). The frames go to build/promo/render/<locale>-<format>/.

Usage: python scripts/promo/render.py story|post [--frames 0-1769] [--every 1] [--scale 100] [--locale no|sv|en-US]
       [--check]
"""
import argparse
import math
import sys
import time
from pathlib import Path

import bpy
import mathutils

sys.path.insert(0, str(Path(__file__).parent))
import devices  # noqa: E402
from timing import FPS, FRAMES  # noqa: E402

REPOSITORY = Path(__file__).resolve().parents[2]
ROOT = REPOSITORY / "build" / "promo"
SIZES = {"story": (1080, 1920), "post": (1080, 1350)}
VIEW = math.radians(24)
# What differs between the languages. Times are in the recording, as Clip.at() takes them.
# The own country comes first of the three, and the neighbor second. The Swedish map has one day, so that video opens
# a region there, and the others change the day. The Norwegian assessment would show on the Mac in English.
LANGUAGES = {
    "no": {"neighbor": "sweden", "map": [(1.0, 0.3)], "watch": (7.8, (9.4, 0.9)), "mac": "02_forecast"},
    "sv": {"neighbor": "norway", "map": [(1.0, 0.3), (2.9, -1.45)], "watch": (9.9, (11.8, 0.5)), "mac": "02_forecast"},
    "en-US": {"neighbor": "sweden", "map": [(1.0, 0.3)], "watch": (8.7, (10.5, 0.2)), "mac": "05_iceland_forecast"},
}

parser = argparse.ArgumentParser()
parser.add_argument("format", choices=SIZES)
parser.add_argument("--frames", default=f"0-{FRAMES - 1}")
parser.add_argument("--check", action="store_true", help="look for jumps in the movement, and render nothing")
parser.add_argument("--every", type=int, default=1)
parser.add_argument("--scale", type=int, default=100)
parser.add_argument("--locale", choices=LANGUAGES, default="no")
parser.add_argument("--output", type=Path)
options = parser.parse_args()
STORY = options.format == "story"


def pick(story, post):
    return story if STORY else post


def ease(x):
    x = min(max(x, 0), 1)
    return x * x * x * (x * (x * 6 - 15) + 10)


def out(x):
    """Fast at first, then slow: for something that arrives."""
    return 1 - (1 - min(max(x, 0), 1)) ** 4


def track(t, *keys, curve=ease):
    """The value at a time, between keys of (time, value or values)."""
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, a), (t1, b) in zip(keys, keys[1:]):
        if t < t1:
            k = curve((t - t0) / (t1 - t0))
            return tuple(x + (y - x) * k for x, y in zip(a, b)) if isinstance(a, tuple) else a + (b - a) * k
    return keys[-1][1]


def still(name, system="ios"):
    """A picture of its own for this video, or one from the store set."""
    own = ROOT / "stills" / options.locale / f"{name}.png"
    return own if own.exists() else REPOSITORY / "fastlane" / f"screenshots_{system}" / options.locale / f"{name}.png"


class Clip:
    def __init__(self, name):
        self.files = sorted((ROOT / "frames" / name).glob("*.jpg"))

    def at(self, seconds, *waits):
        """The frame at a time. `waits` are (time in the recording, seconds), in order: moments where nothing moves, to
        stay longer, or to skip with a negative number."""
        for when, extra in waits:
            seconds -= min(max(seconds - when, 0), extra) if extra > 0 else extra * (seconds > when)
        return self.files[min(max(int(seconds * FPS), 0), len(self.files) - 1)]


def playlist(screens, t, *entries, fade=0.35):
    """Shows what comes last in the list of (time, function of the time since then), fading between them."""
    current = [e for e in entries if e[0] <= t] or [entries[0]]
    start, source = current[-1]
    picture, amount, previous = source(t - start), 1, None
    if len(current) > 1 and t - start < fade:
        before, old = current[-2]
        previous, amount = old(t - before), ease((t - start) / fade)
    for screen in screens.values():
        screen.show(previous or picture, picture if previous else None, amount if previous else 0)


def place(item, position, turn, scale=1.0):
    item.location = position
    item.rotation_euler = tuple(math.radians(a) for a in turn)
    item.scale = (scale,) * 3


def visible(item, on):
    item.hide_render = not on
    for child in item.children_recursive:
        child.hide_render = not on


# --- the scene ---------------------------------------------------------------------------------

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.eevee.taa_render_samples = 32
scene.eevee.use_raytracing = True
scene.render.film_transparent = True
# The danger colors must look the same as in the app.
scene.view_settings.view_transform = "Standard"
scene.render.resolution_x, scene.render.resolution_y = SIZES[options.format]
scene.render.resolution_percentage = options.scale
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.render.image_settings.compression = 15
devices.studio()
lens = bpy.data.cameras.new("camera")
lens.sensor_fit, lens.angle_y, lens.clip_start, lens.clip_end = "VERTICAL", VIEW, 15, 600
camera = bpy.data.objects.new("camera", lens)
scene.collection.objects.link(camera)
scene.camera = camera

phone, phone_screen = devices.iphone("phone")
neighbor, neighbor_screen = devices.iphone("neighbor")
iceland, iceland_screen = devices.iphone("iceland")
watch, watch_screen = devices.watch("watch")
duo, duo_screen = devices.duo("duo")
duo_cover = {"outer": duo_screen.pop("outer")}
ipad, ipad_screen = devices.ipad("ipad")
mac, mac_screen = devices.mac("mac")
L, local = options.locale, LANGUAGES[options.locale]
widgets, forecast, chart = Clip(f"iphone-{L}-widgets"), Clip(f"iphone-{L}-forecast"), Clip(f"iphone-{L}-map")
watch_app, ipad_map = Clip(f"watch-{L}-app"), Clip(f"ipad-{L}-map")


def under_text(height):
    """Where the top of a device is: just below the text, whatever the camera shows."""
    return height * pick(0.215, 0.225)


def pose(t):
    # How many centimeters the camera shows from top to bottom.
    height = track(t, (0, pick(23, 18.5)), (7.0, pick(22, 18)), (8.5, pick(17.2, 14)), (12.9, pick(16.6, 13.6)),
                   (14.4, pick(26, 23.5)), (17.1, pick(26, 23.5)), (18.6, pick(21.5, 20.5)), (27.3, pick(21, 20.3)), (28.7, pick(39.5, 30)), (30.4, pick(39, 29.6)),
                   (31.3, pick(21, 17.5)), (38.4, pick(20, 16.6)), (39.3, pick(25.5, 19)), (40.5, pick(25, 18.7)),
                   (42.4, pick(35, 25)), (45.1, pick(33.5, 24)), (45.9, pick(55, 39)), (49.4, pick(54, 38)),
                   (50.9, pick(76, 57)), (54.4, pick(74, 55.5)))
    distance = height / (2 * math.tan(VIEW / 2))
    camera.location = (0, 0, distance)
    lens.clip_start, lens.clip_end = distance * 0.4, distance * 2.2
    top = under_text(height)

    # One phone carries the first scenes: widgets, the forecast, the map, and then the first country.
    on = t < 31.1
    visible(phone, on)
    spread = ease((t - 27.4) / 1.3)          # the three countries side by side
    turn = track(t, (20.6, 0.0), (21.6, 1.0), (24.0, 1.0), (25.0, 2.0), (27.4, 2.0), (28.7, 1.0))
    leave = ease((t - 30.2) / 0.9)

    def country(index):
        u = index - turn
        x = u * (pick(8.5, 9.0) * (1 - spread) + pick(7.05, 7.4) * spread)
        z = -3.4 * abs(u) * (1 - spread) - 1.2 * abs(u) * spread
        y = top - 8.3 - spread * (pick(3.6, 0.4) + 0.5 * abs(u))
        angle = -u * (26 * (1 - spread) + 15 * spread) + 3.5 * math.sin(t * 0.7 + index)
        return (x * (1 + leave * 0.2), y - leave * 34, z), (2 + leave * 20, angle, 0)

    if on:
        # It comes up from below, already on its way in the first picture, and drifts a little all the time.
        rise = out((t + 0.5) / 2.5)
        angle = track(t, (2.0, -17.0), (4.9, -9.0), (7.4, 10.0), (9.7, 13.0), (12.9, 7.0), (14.9, -12.0), (18.6, 3.0)) - 55 * (1 - rise)
        alone = (0.9 * math.sin(t * 0.4), top - 8.3 - (1 - rise) * 26, 0), (4 + 14 * (1 - rise), angle, 0)
        settle = ease((t - 17.1) / 1.5)
        place(phone, *(tuple(a + (b - a) * settle for a, b in zip(one, other)) for one, other in zip(alone, country(0))))
        playlist(phone_screen, t, (0, lambda s: widgets.at(s, (1.5, 0.9))), (5.3, lambda s: forecast.at(s + 0.7, (3.2, 0.6))),
                 (13.2, lambda s: chart.at(s, *local["map"])), (18.8, lambda s: still("03_iphone_forecast")))
    for index, item, screen, chart_still, forecast_still, since in (
            (1, neighbor, neighbor_screen, f"{local['neighbor']}_map", f"{local['neighbor']}_forecast", 22.75),
            (2, iceland, iceland_screen, "07_iphone_iceland_map", "08_iphone_iceland_forecast", 26.15)):
        visible(item, 17.8 < t < 31.1)
        if 17.8 < t < 31.1:
            position, angles = country(index)
            arrive = 1 - out((t - 17.8) / 1.5)
            place(item, (position[0] + arrive * 9, *position[1:]), angles)
            playlist(screen, t, (0, lambda s, n=chart_still: still(n)), (since, lambda s, n=forecast_still: still(n)))

    on = 30.5 < t < 39.2
    visible(watch, on)
    if on:
        arrive, leave = out((t - 30.5) / 2.0), ease((t - 38.3) / 0.9)
        angle = -75 * (1 - arrive) + track(t, (30.5, -30.0), (33.6, -15.0), (38.5, 22.0)) + leave * 50
        place(watch, (-0.3 + leave * 24, top - pick(7.3, 6.5) - (1 - arrive) * 27, -2 * (1 - arrive)), (8 - 2 * arrive, angle, 0), pick(2.02, 1.78))
        playlist(watch_screen, t, (0, lambda s: still("02_watch_face")), (33.4, lambda s: watch_app.at(s + local["watch"][0], local["watch"][1])))

    # The Duo comes in closed, with the forecast on its outer display, and opens like a book.
    on = 38.5 < t < 46.1 or t > 49.4
    visible(duo, on)
    if on:
        arrive, leave = out((t - 38.6) / 1.6), ease((t - 45.1) / 0.8)
        opened = ease((t - 40.5) / 1.9)
        devices.fold("duo", 180 - 175 * opened, 5 * opened)
        place(duo, (-4.1 * (1 - opened) - leave * 34, top - track(t, (40.5, pick(7.4, 6.3)), (42.4, pick(9.4, 6.6))) - (1 - arrive) * 24, 0),
              (7, track(t, (38.6, -46.0), (40.9, -16.0), (42.7, -9.0), (45.3, 9.0)), 0))
        playlist(duo_cover, t, (0, lambda s: still("05_duo_outer_forecast")))
        playlist(duo_screen, t, (0, lambda s: still("04_duo_inner_list_forecast")), (43.6, lambda s: still("01_duo_inner_map_forecast")))

    on = t > 45.0
    visible(ipad, on)
    if on:
        arrive, back = out((t - 45.1) / 1.6), ease((t - 49.4) / 1.5)
        alone = ((1 - arrive) * 46, top - pick(15.5, 11.8), 0)
        family = pick((-5.4, -13.5, 6), (-7.0, -10.0, 6))
        place(ipad, tuple(a + (b - a) * back for a, b in zip(alone, family)),
              (6, track(t, (45.1, 48.0), (46.7, 13.0), (49.4, -4.0), (50.9, 12.0), (54.4, 9.0)), 0))
        playlist(ipad_screen, t, (45.0, lambda s: ipad_map.at(s, (1.5, 0.1), (4.0, 60))))

    # Everything together: the Mac behind, and the small ones in front.
    on = t > 49.4
    visible(mac, on)
    if on:
        arrive = out((t - 49.5) / 1.8)
        place(mac, (0, top - pick(11.9, 12.2) - (1 - arrive) * 9, -14 - (1 - arrive) * 30), (9, track(t, (49.5, -16.0), (54.4, -7.0)), 0))
        playlist(mac_screen, t, (0, lambda s: still(local["mac"], "osx")))
        small = out((t - 50.0) / 1.6)
        visible(phone, True)
        place(phone, (pick(13.4, 15.2) + (1 - small) * 30, pick(-14.5, -13.0), 11), (6, track(t, (50.0, -40.0), (52.2, -14.0), (54.4, -19.0)), 0))
        playlist(phone_screen, t, (0, lambda s: still("02_iphone_map")))
        late = out((t - 50.5) / 1.6)
        visible(watch, True)
        place(watch, (pick(5.0, 8.5), pick(-25.0, -19.2) - (1 - late) * 22, 15), (6, track(t, (50.5, -60.0), (52.4, 18.0), (54.4, 12.0)), 0), 1.05)
        playlist(watch_screen, t, (0, lambda s: still("01_watch_forecast")))
        devices.fold("duo", 6, 6)
        place(duo, (pick(-8.3, -11.0), pick(-24.0, -18.2) - (1 - late) * 26, 15), (8, track(t, (50.5, 40.0), (52.4, 15.0), (54.4, 19.0)), 0), 0.95)
        gone = ease((t - 54.1) / 1.0)
        for item, way in ((mac, 1.35), (ipad, -1.2), (phone, -1.4), (watch, -1.6), (duo, -1.5)):
            item.location[1] += gone * way * pick(70, 52)


def check():
    """Prints where something suddenly changes speed, in pixels per frame."""
    scale, before, found = SIZES[options.format][1] / 2 / math.tan(VIEW / 2), {}, []
    for frame in range(FRAMES):
        pose(frame / FPS)
        for item in (phone, neighbor, iceland, watch, duo, ipad, mac):
            if item.hide_render:
                before.pop(item.name, None)
                continue
            # Where a corner of the device is in the picture.
            turned = item.rotation_euler.to_matrix() @ mathutils.Vector((4, 6, 0)) * item.scale[0] + item.location
            away = camera.location[2] - turned[2]
            now = (turned[0] * scale / away, turned[1] * scale / away)
            old = before.setdefault(item.name, [])
            old.append(now)
            if len(old) > 2:
                a, b, c = old[-3:]
                change = math.hypot(c[0] - 2 * b[0] + a[0], c[1] - 2 * b[1] + a[1])
                inside = abs(c[0]) < SIZES[options.format][0] * 0.7 and abs(c[1]) < SIZES[options.format][1] * 0.6
                if inside:
                    found.append((change, frame / FPS, item.name))
    for change, when, name in sorted(found, reverse=True)[:12]:
        print(f"CHECK {change:5.1f} px  {when:5.2f} s  {name}")


if options.check:
    check()
    sys.exit()
first, last = (int(n) for n in options.frames.split("-"))
folder = options.output or ROOT / "render" / f"{options.locale}-{options.format}"
folder.mkdir(parents=True, exist_ok=True)
began, count = time.time(), 0
for frame in range(first, last + 1, options.every):
    pose(frame / FPS)
    scene.render.filepath = str(folder / f"{frame:04d}.png")
    bpy.ops.render.render(write_still=True)
    count += 1
print(f"DONE {count} frames in {time.time() - began:.0f} s")
