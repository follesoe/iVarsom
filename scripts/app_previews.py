#!/usr/bin/env python3
"""Cut the recorded clips into the App Store preview movies, with captions.

The scenes, their times and their captions are in app_previews.json. Times are in seconds:

  clip      a recording in the clips folder, without .mp4
  start     where in the clip the scene starts
  length    how long the scene lasts in the movie
  still     how long the first picture stands still, as part of the length
  caption   the text; \\n is a new line
  bottom    where the lower edge of the caption is, from the top of the movie
  center    the middle of the caption, from the left; the middle of the movie if left out

Scenes fade into each other for 0.3 seconds. Two scenes that follow each other in the same
clip overlap by that time, so that the fade is not seen.

Usage: scripts/app_previews.py <clips folder> [--kind iphone|ipad] [--locale en-US|no|sv]
Writes <clips folder>/movies/<locale>/, with the names that fastlane needs. Nothing moves to
fastlane/ before review. Needs ffmpeg, ImageMagick and Apple's SF Pro font.
"""
import argparse
import json
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SCENES = Path(__file__).with_suffix(".json")
FONTS = [Path("/Library/Fonts/SF-Pro-Display-Semibold.otf"), Path("/Library/Fonts/SF-Pro-Text-Semibold.otf")]
SIZES = {"iphone": (886, 1920), "ipad": (1600, 1200)}
NAMES = {"iphone": "01_iphone_67_preview.mp4", "ipad": "01_ipad_pro_3gen_129_preview.mp4"}
# The space around the text of a caption, in all.
PADDING = {"iphone": (96, 64), "ipad": (104, 64)}
FADE = 0.3
ENCODING = (
    "-r 30 -c:v libx264 -threads 4 -profile:v high -level 4.0 -pix_fmt yuv420p"
    " -b:v 11M -maxrate 12M -bufsize 24M -preset medium"
    " -color_primaries bt709 -color_trc bt709 -colorspace bt709"
    " -c:a aac -b:a 256k -ar 48000 -movflags +faststart"
).split()


def caption(text, padding, font, output):
    """A transparent picture of white text on a dark, rounded box."""
    label = output.with_name(f"text-{output.name}")
    subprocess.run(
        ["magick", "-background", "none", "-fill", "white", "-font", font, "-pointsize", "62",
         "-interline-spacing", "2", "-gravity", "center", f"label:{text}", "-trim", "+repage", label],
        check=True,
    )
    size = subprocess.run(["magick", "identify", "-format", "%w %h", label], check=True, capture_output=True, text=True)
    width, height = (int(value) + extra for value, extra in zip(size.stdout.split(), padding))
    subprocess.run(
        ["magick", "-size", f"{width}x{height}", "xc:none", "-fill", "rgba(20,20,22,1)",
         "-draw", f"roundrectangle 0,0 {width - 1},{height - 1} 46,46",
         label, "-gravity", "center", "-composite", output],
        check=True,
    )


def cut(kind, locale, scenes, clips, font):
    width, height = SIZES[kind]
    output = clips / "movies" / locale / NAMES[kind]
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        command, graph, count = ["ffmpeg", "-y", "-loglevel", "error"], [], len(scenes)
        # The whole clip, without seeking: recordings of a simulator have uneven frame times.
        for scene in scenes:
            command += ["-i", clips / f"{scene['clip']}.mp4"]
        for index, scene in enumerate(scenes):
            picture = Path(folder) / f"{index}.png"
            caption(scene["caption"], PADDING[kind], font, picture)
            command += ["-loop", "1", "-t", f"{scene['length']:.3f}", "-i", picture]
        # Apple wants a sound track, also when it is silent.
        command += ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"]

        for index, scene in enumerate(scenes):
            length, still, end = scene["length"], scene.get("still", 0), scene["length"] - FADE
            graph += [
                f"[{index}:v]fps=30:start_time=0,tpad=stop_mode=clone:stop_duration=5,"
                f"trim=start={scene['start']:.3f}:duration={length - still:.3f},setpts=PTS-STARTPTS,"
                f"tpad=start_mode=clone:start_duration={still:.3f},"
                f"scale={width}:{height}:force_original_aspect_ratio=increase:flags=lanczos,"
                f"crop={width}:{height},setsar=1[clip{index}]",
                f"[{count + index}:v]format=rgba,fps=30,fade=in:st=0.15:d=0.25:alpha=1,"
                f"fade=out:st={end - 0.25:.3f}:d=0.25:alpha=1[text{index}]",
                f"[clip{index}][text{index}]overlay={scene.get('center', width // 2)}-w/2:{scene['bottom']}-h:"
                f"enable='lt(t,{end:.3f})':shortest=0,format=yuv420p[scene{index}]",
            ]
        last, total = "scene0", scenes[0]["length"]
        for index in range(1, count):
            graph.append(f"[{last}][scene{index}]xfade=transition=fade:duration={FADE}:offset={total - FADE:.3f}[fade{index}]")
            last, total = f"fade{index}", total + scenes[index]["length"] - FADE

        command += ["-filter_complex", ";".join(graph), "-map", f"[{last}]", "-map", f"{2 * count}:a", "-t", f"{total:.3f}"]
        subprocess.run(command + ENCODING + [output], check=True)
    return f"{output}: {total:.1f} seconds"


def main():
    parser = argparse.ArgumentParser(description="Cut the recorded clips into the App Store preview movies.")
    parser.add_argument("clips", type=Path, help="for example build/app-previews/6.1")
    parser.add_argument("--kind", choices=SIZES)
    parser.add_argument("--locale", help="for example en-US")
    options = parser.parse_args()

    font = next((font for font in FONTS if font.exists()), None)
    if font is None:
        sys.exit("The SF Pro font is missing. Install it from https://developer.apple.com/fonts/")
    movies = [
        (kind, locale, scenes)
        for kind, locales in json.loads(SCENES.read_text()).items() if options.kind in (None, kind)
        for locale, scenes in locales.items() if options.locale in (None, locale)
    ]
    if not movies:
        sys.exit(f"{SCENES.name} has no movie for {options.locale}")
    needed = sorted({scene["clip"] for _, _, scenes in movies for scene in scenes})
    missing = [clip for clip in needed if not (options.clips / f"{clip}.mp4").exists()]
    if missing:
        sys.exit(f"Missing in {options.clips}: {', '.join(missing)}")
    with ThreadPoolExecutor(3) as pool:
        for line in pool.map(lambda movie: cut(*movie, options.clips, font), movies):
            print(line)


if __name__ == "__main__":
    main()
