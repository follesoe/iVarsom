"""Put the rendered devices on a backdrop, add the text and the end card, and write the video.

Needs NumPy, Pillow and ffmpeg. The text and its times are in captions.json.

Usage: python scripts/promo/compose.py story|post [--locale no|sv|en-US] [--scale 100] [--frames 0-1769] [--picture out.png]
       [--backdrop photo.jpg]
"""
import argparse
import math
import json
import subprocess
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

from timing import FPS, FRAMES

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SIZES = {"story": (1080, 1920), "post": (1080, 1350)}
FONT = "/Library/Fonts/SF-Pro-Display-{}.otf"


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def ridge(rng, width, rough):
    """The outline of a mountain range between 0 and 1, by halving each stretch again and again."""
    line, swing = rng.uniform(0.2, 0.8, 7), 0.42
    while len(line) < width:
        middle = (line[1:] + line[:-1]) / 2 + rng.uniform(-swing, swing, len(line) - 1) * 0.5
        line = np.insert(line, np.arange(1, len(line)), middle)
        swing *= rough
    line = np.interp(np.linspace(0, len(line) - 1, width), np.arange(len(line)), line)
    return (line - line.min()) / (line.max() - line.min())


class Backdrop:
    """Cool blue air over three mountain ranges that pass by slowly, or a picture."""

    def __init__(self, width, height, picture=None):
        self.width, self.height = width, height
        rng = np.random.default_rng(11)
        y = np.linspace(0, 1, height)[:, None]
        stops = [0, 0.30, 0.62, 1.0]
        colors = np.array([(9, 23, 39), (22, 54, 82), (66, 117, 150), (112, 160, 186)], float)
        self.sky = np.stack([np.interp(y[:, 0], stops, colors[:, c]) for c in range(3)], 1)[:, None, :].repeat(width, 1)
        # A little light behind the devices.
        x = np.linspace(-1, 1, width)[None, :]
        glow = np.exp(-(x ** 2 / 0.55 + ((y - 0.52) / 0.30) ** 2))
        self.sky += glow[..., None] * np.array([16, 26, 32])
        self.noise = [rng.uniform(-1.3, 1.3, (height, width, 1)) for _ in range(5)]
        self.picture = None
        if picture:
            image = Image.open(picture).convert("RGB")
            factor = max(width / image.width, height / image.height) * 1.06
            image = image.resize((round(image.width * factor), round(image.height * factor)), Image.LANCZOS)
            left, top = (image.width - width) // 2, (image.height - height) // 2
            image = np.asarray(image.crop((left, top, left + width, top + height)), float)
            shade = 0.42 + 0.50 * np.clip((y - 0.08) / 0.5, 0, 1)
            self.picture = image * shade[..., None]
        self.ranges = []
        # As much wider than the picture as the fastest one moves in the whole video.
        extra = math.ceil(5.6 * width / 1080 * FRAMES / FPS) + 2
        for base, tall, color, foot, rough, speed in (
                (0.66, 0.20, (74, 120, 150), (108, 155, 181), 0.54, 1.6),
                (0.77, 0.17, (44, 86, 115), (74, 120, 147), 0.52, 3.2),
                (0.90, 0.15, (20, 47, 70), (30, 64, 90), 0.50, 5.6)):
            line = (base - tall * ridge(rng, width + extra, rough)) * height
            rows = np.arange(height)[:, None]
            alpha = np.clip(rows - line[None, :] + 0.5, 0, 1)
            fade = np.clip((rows / height - (base - tall)) / 0.30, 0, 1)
            tint = np.array(color) + fade[..., None] * (np.array(foot) - np.array(color))
            self.ranges.append((alpha, tint, speed * width / 1080))

    def at(self, frame):
        if self.picture is not None:
            return self.picture.copy()
        image = self.sky.copy()
        for alpha, tint, speed in self.ranges:
            shift = speed * frame / FPS
            left, part = int(shift), shift % 1
            band = alpha[:, left:left + self.width] * (1 - part) + alpha[:, left + 1:left + 1 + self.width] * part
            image += band[..., None] * (tint - image)
        return image + self.noise[frame % 5]


def words(text, font, color, spacing, width):
    """Centered text on a transparent picture as wide as the video."""
    probe = ImageDraw.Draw(Image.new("RGBA", (1, 1)))
    box = probe.multiline_textbbox((0, 0), text, font=font, spacing=spacing, align="center")
    image = Image.new("RGBA", (width, round(box[3] + font.size * 0.3)), (*color[:3], 0))
    ImageDraw.Draw(image).multiline_text((width / 2, 0), text, font=font, fill=color, spacing=spacing, align="center", anchor="ma")
    assert box[2] - box[0] < width * 0.93, f"Too wide: {text}"
    return image


def pill(text, font):
    """Dark text on a white button."""
    box = ImageDraw.Draw(Image.new("RGBA", (1, 1))).textbbox((0, 0), text, font=font)
    wide, tall, more = round(box[2] - box[0] + font.size * 2.2), round(font.size * 2.2), 4
    image = Image.new("RGBA", (wide * more, tall * more), (255, 255, 255, 0))
    ImageDraw.Draw(image).rounded_rectangle((0, 0, wide * more - 1, tall * more - 1), tall * more / 2, fill=(255, 255, 255, 255))
    image = image.resize((wide, tall), Image.LANCZOS)
    ImageDraw.Draw(image).text((wide / 2, tall / 2), text, font=font, fill=(12, 34, 54, 255), anchor="mm")
    return image


class Film:
    def __init__(self, kind, locale, scale, backdrop):
        self.kind = kind
        self.k = scale / 100
        self.size = tuple(round(n * self.k) for n in SIZES[kind])
        self.width, self.height = self.size
        self.frames = ROOT / "build/promo/render" / f"{locale}-{kind}"
        self.backdrop = Backdrop(*self.size, backdrop)
        text = json.loads((HERE / "captions.json").read_text())[locale]
        font = lambda weight, size: ImageFont.truetype(FONT.format(weight), round(size * self.k))
        story = kind == "story"
        big, small = font("Bold", 92 if story else 80), font("Medium", 44 if story else 39)
        gap = round(8 * self.k)
        self.captions = []
        for caption in text["captions"]:
            title = words(caption["title"], big, (255, 255, 255, 255), gap, self.width)
            line = words(caption["text"], small, (205, 226, 240, 255), gap, self.width)
            self.captions.append((caption["from"], caption["to"], title, line))
        # Both end at the same height, so that a title of one line stays near the device.
        self.foot = round((0.262 if story else 0.248) * self.height)
        end = text["end"]
        self.end = end["from"]
        side = round((300 if story else 250) * self.k)
        icon = Image.open(ROOT / "images/iVarsomIcon.png").convert("RGBA").resize((side, side), Image.LANCZOS)
        # The end card: when a part comes in, the part, and where its top is.
        self.card = [
            (0.0, icon, 0.185 if story else 0.110),
            (0.2, words(end["name"], font("Bold", 104 if story else 92), (255, 255, 255, 255), gap, self.width), 0.357 if story else 0.315),
        ]
        place, step = (0.457, 0.046) if story else (0.450, 0.062)
        for index, point in enumerate(end["points"]):
            self.card.append((0.6 + 0.35 * index, words(point, font("Semibold", 64 if story else 58), (255, 255, 255, 255), gap, self.width), place))
            place += step
        self.card.append((0.85 + 0.35 * len(end["points"]), pill(end["action"], font("Semibold", 46 if story else 42)), place + (0.044 if story else 0.062)))

    def stamp(self, image, picture, left, top, opacity):
        """Lay a picture on the frame, also between two pixels, so that slow moves are even."""
        if opacity <= 0.003:
            return
        whole = int(np.floor(top))
        part = top - whole
        data = np.asarray(picture, float)
        color, alpha = data[..., :3], data[..., 3:] / 255 * opacity
        padded = np.pad(alpha, ((0, 1), (0, 0), (0, 0))) * (1 - part) + np.pad(alpha, ((1, 0), (0, 0), (0, 0))) * part
        shade = np.pad(color, ((0, 1), (0, 0), (0, 0)), mode="edge")
        first, last = max(whole, 0), min(whole + padded.shape[0], self.height)
        area = image[first:last, left:left + picture.width]
        cut = slice(first - whole, last - whole)
        area += padded[cut] * (shade[cut] - area)

    def frame(self, number):
        t = number / FPS
        image = self.backdrop.at(number)
        file = self.frames / f"{number:04d}.png"
        if file.exists():
            device = Image.open(file).convert("RGBA")
            if device.size != self.size:
                device = device.resize(self.size, Image.LANCZOS)
            alpha = device.getchannel("A")
            if alpha.getbbox():
                tiny = alpha.resize((self.width // 8, self.height // 8), Image.BILINEAR).filter(ImageFilter.GaussianBlur(7 * self.k))
                shadow = np.asarray(tiny.resize(self.size, Image.BICUBIC), float) / 255
                drop = round(26 * self.k)
                shadow = np.pad(shadow, ((drop, 0), (0, 0)))[:self.height, :, None]
                image *= 1 - 0.42 * shadow
                data = np.asarray(device, float)
                cover = data[..., 3:] / 255
                image += cover * (data[..., :3] - image)
        for start, stop, title, line in self.captions:
            if start <= t < stop + 0.1:
                for late, picture, below in ((0, title, line.height + 14 * self.k), (0.12, line, 0)):
                    come, go = smooth((t - start - late) / 0.55), smooth((stop + 0.1 - t) / 0.35)
                    top = self.foot - below - picture.height + (1 - come) * 34 * self.k - (1 - go) * 18 * self.k
                    self.stamp(image, picture, 0, top, come * go)
        for late, picture, place in self.card:
            come = smooth((t - self.end - late) / 0.6)
            self.stamp(image, picture, (self.width - picture.width) // 2, place * self.height + (1 - come) * 40 * self.k, come)
        return Image.fromarray(np.clip(image + 0.5, 0, 255).astype(np.uint8))


def part(job):
    kind, locale, scale, backdrop, first, last, output = job
    film = Film(kind, locale, scale, backdrop)
    command = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{film.width}x{film.height}",
               "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "veryfast", "-qp", "8", "-pix_fmt", "yuv444p", output]
    with subprocess.Popen(command, stdin=subprocess.PIPE) as encoder:
        for number in range(first, last + 1):
            encoder.stdin.write(film.frame(number).tobytes())
        encoder.stdin.close()
    return output


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("format", choices=SIZES)
    parser.add_argument("--locale", default="no")
    parser.add_argument("--scale", type=int, default=100)
    parser.add_argument("--frames", default=f"0-{FRAMES - 1}")
    parser.add_argument("--picture", help="write one frame instead of the video")
    parser.add_argument("--backdrop", help="a photo in place of the drawn mountains")
    options = parser.parse_args()
    first, last = (int(n) for n in options.frames.split("-"))
    if options.picture:
        Film(options.format, options.locale, options.scale, options.backdrop).frame(first).save(options.picture)
        return
    folder = ROOT / "build/promo/parts" / f"{options.locale}-{options.format}"
    folder.mkdir(parents=True, exist_ok=True)
    cuts = np.linspace(first, last + 1, 7).astype(int)
    jobs = [(options.format, options.locale, options.scale, options.backdrop, a, b - 1, str(folder / f"{i}.mkv"))
            for i, (a, b) in enumerate(zip(cuts, cuts[1:]))]
    with ProcessPoolExecutor(6) as pool:
        parts = list(pool.map(part, jobs))
    (folder / "list.txt").write_text("".join(f"file '{name}'\n" for name in parts))
    output = ROOT / "build/promo" / f"skredvarsel-{options.locale}-{options.format}{'' if options.scale == 100 else '-draft'}.mp4"
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", str(folder / "list.txt"),
         "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-shortest", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
         "-c:v", "libx264", "-profile:v", "high", "-preset", "slow", "-crf", "16", "-maxrate", "20M", "-bufsize", "40M",
         "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
         "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", str(output)], check=True)
    print(output)


if __name__ == "__main__":
    main()
